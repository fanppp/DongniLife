import assert from 'node:assert/strict';
import test from 'node:test';
import { registerHooks, stripTypeScriptTypes } from 'node:module';
import { readFileSync, existsSync } from 'node:fs';
const hook = registerHooks({ resolve(specifier, context, next) {
  if (/\.(ets|ts)$/.test(context.parentURL ?? '') && specifier.startsWith('.') && !/\.[a-z]+$/.test(specifier)) {
    return next(existsSync(new URL(specifier + '.ts', context.parentURL)) ? specifier + '.ts' : specifier + '.ets', context);
  }
  return next(specifier, context);
}, load(url, context, next) {
  if (url.endsWith('.ets')) return { format: 'module', shortCircuit: true, source: stripTypeScriptTypes(readFileSync(new URL(url), 'utf8'), { mode: 'transform' }) };
  return next(url, context);
} });
const { createHealthMealTools } = await import('../entry/src/main/ets/agents/health/HealthMealTools.ets');
const { MealRecordStore } = await import('../entry/src/main/ets/services/health/MealRecordStore.ts');
hook.deregister();
test('health tool saves structured foods, preserves unknown nutrition, and uses only real user attachments', async () => {
  let document = { records: [], deletedSourceKeys: [] }; let forwarded;
  const store = new MealRecordStore({ load: () => document, save: next => { document = next; } }, () => new Date('2026-11-26T09:00:00Z'), () => 'meal-1');
  const tools = createHealthMealTools(() => ({
    list: async () => store.list(),
    save: async (draft, uris, dataUrls) => { forwarded = { uris, dataUrls }; return store.save(draft, async () => false); }
  }));
  const save = tools.find(tool => tool.name === 'save_meal');
  const context = { filesDir: '/files', sessionId: 'health', userMessage: '晚餐吃了鸡蛋', runId: 'r1', imagePaths: ['/real.jpg'], imageDataUrls: ['data:image/jpeg;base64,AA=='] };
  const args = { category: 'dinner', eaten_at: '2026-11-26T17:00:00+08:00', time_confirmed: true, foods: [{ name: '鸡蛋', portion: '一个', calories: 80, protein: 7, nutrition_source: 'estimate' }, { name: '汤', portion: '一碗' }], attachments: ['/forged.jpg'], force: true };
  assert.equal(JSON.parse(await save.execute(JSON.stringify(args), context)).ok, true);
  const saved = store.list()[0];
  assert.equal(saved.foods[0].calories, 80); assert.equal(saved.foods[1].calories, undefined);
  assert.equal(saved.foods[0].nutrients.find(v => v.id === 'protein').source, 'estimate');
  assert.deepEqual(forwarded.uris, ['/real.jpg']); assert.equal(saved.attachments.length, 0);
  await save.execute(JSON.stringify(args), context); assert.equal(store.list().length, 1);
  const query = tools.find(tool => tool.name === 'query_meals');
  const result = JSON.parse(await query.execute('{"date":"2026-11-26"}', context));
  assert.equal(result.ok, true); assert.equal(result.summary.calories, 80); assert.equal(result.summary.missingCalories, 1);
  assert.equal(result.records[0].foods[0].nutrients.calories, 80); assert.equal(result.records[0].foods[1].nutrients.calories, undefined);
  assert.deepEqual(result.gaps, [{ id: saved.id, eatenAt: saved.eatenAt, category: 'dinner', foods: ['鸡蛋', '汤'] }]);
  const invalid = JSON.parse(await query.execute('{"date":"2026-02-30"}', context));
  assert.equal(invalid.ok, false); assert.match(invalid.message, /有效/);
});
test('cancelled duplicate is terminal and is never described as successfully recorded', async () => {
  const tool = createHealthMealTools(() => ({ list: async () => [], save: async () => null })).find(tool => tool.name === 'save_meal');
  const result = await tool.execute(JSON.stringify({ category: 'dinner', eaten_at: '今天 12:00', time_confirmed: true, foods: [{ name: '饭', portion: '', nutritionSource: 'unknown' }] }), { filesDir: '', sessionId: '', userMessage: '', runId: 'r' });
  assert.equal(JSON.parse(result).ok, false); assert.match(tool.terminalResultMessage(result), /取消/);
});

test('two distinct calls in one run save two meals, while replaying one call stays idempotent', async () => {
  let document = { records: [], deletedSourceKeys: [] }; let sequence = 0;
  const store = new MealRecordStore({ load: () => document, save: value => { document = value; } }, () => new Date(), () => 'meal-' + ++sequence);
  const tool = createHealthMealTools(() => ({ list: async () => store.list(), save: draft => store.save(draft, async () => true) })).find(tool => tool.name === 'save_meal');
  const context = { runId: 'same-run', toolCallId: 'call-1', sessionId: 's', filesDir: '', userMessage: '' };
  const apple = JSON.stringify({ category: 'snack', eaten_at: '今天 15:00', time_confirmed: true, foods: [{ name: '苹果', portion: '一个', nutritionSource: 'unknown' }] });
  const egg = JSON.stringify({ category: 'snack', eaten_at: '今天 15:00', time_confirmed: true, foods: [{ name: '鸡蛋', portion: '一个', nutritionSource: 'unknown' }] });
  await tool.execute(apple, context);
  const second = JSON.parse(await tool.execute(egg, { ...context, toolCallId: 'call-2' }));
  assert.equal(second.record.foods[0].name, '鸡蛋'); assert.equal(store.list().length, 2);
  await tool.execute(egg, { ...context, toolCallId: 'call-2' }); assert.equal(store.list().length, 2);
});test('a photo from an earlier message backs the confirmation; re-using a photo for a new meal is left to the duplicate confirmation', async () => {
  let forwarded, listed = [];
  const tool = createHealthMealTools(() => ({
    list: async () => listed, save: async (draft, uris) => { forwarded = uris; return { id: 'meal' }; }
  }), async () => [{ role: 'assistant', imagePaths: [] }, { role: 'user', imagePaths: ['/new.jpg', '/again.jpg'] }]).find(t => t.name === 'save_meal');
  const food = JSON.stringify({ category: 'dinner', eaten_at: '今天 12:00', time_confirmed: true, foods: [{ name: '米饭' }] });
  await tool.execute(food, { filesDir: '', sessionId: 's', userMessage: '', runId: 'r', toolCallId: 'c1' });
  assert.deepEqual(forwarded, ['/new.jpg', '/again.jpg'], 'the photos of the message being confirmed back the confirmation');
  listed = [{ id: 'earlier', category: 'lunch', eatenAt: '2026-11-26T04:00:00.000Z', foods: [], attachments: [{ path: '/x', hash: 'same-content' }],
    source: 'chat', sourceKey: 'k', createdAt: 'c', updatedAt: 'u', version: 1 }];
  await tool.execute(food, { filesDir: '', sessionId: 's', userMessage: '', runId: 'r', toolCallId: 'c2' });
  assert.deepEqual(forwarded, ['/new.jpg', '/again.jpg'], 'a photo whose content was recorded with another meal is still attached; the duplicate confirmation decides');
});
function withClock(now, work) {  const RealDate = globalThis.Date;  globalThis.Date = class extends RealDate { constructor(...args) { if (args.length === 0) super(now.getTime()); else super(...args); } static now() { return now.getTime(); } };  return work().finally(() => { globalThis.Date = RealDate; });}const recordAt = (id, date, hour, minute, category = 'lunch') => ({ id, category, eatenAt: new Date(date.getFullYear(), date.getMonth(), date.getDate(), hour, minute).toISOString(),  foods: [], attachments: [], source: 'chat', sourceKey: 'k' + id, createdAt: 'c', updatedAt: 'u', version: 1 });test('the meal time comes only from what the user said or from the photo; anything else is asked about and never guessed', async () => {  const now = new Date(2026, 11, 14, 14, 29, 0, 0);  await withClock(now, async () => {    const drafts = []; let listed = [];    const tool = createHealthMealTools(() => ({ list: async () => listed, save: async draft => { drafts.push(draft); return { id: 'm' }; } }),      undefined, undefined, { photoTakenAt: async uri => uri === '/lunch.jpg' ? new Date(2026, 11, 14, 12, 5).toISOString() : null })      .find(t => t.name === 'save_meal');    const run = async (args, context = {}) => {      drafts.length = 0;      const result = JSON.parse(await tool.execute(JSON.stringify({ foods: [{ name: '米饭' }], ...args }), { filesDir: '', sessionId: 's', userMessage: '', runId: 'r', toolCallId: 'c', ...context }));      return { eatenAt: drafts[0]?.eatenAt, ok: result.ok, need: result.need, message: result.message ?? '' };    };    const local = (hour, minute, day = 14) => new Date(2026, 11, day, hour, minute).toISOString();    const guessed = await run({ eaten_at: '2026-12-11T18:00' });    assert.equal(guessed.ok, false); assert.equal(guessed.need, 'meal_time'); assert.equal(guessed.eatenAt, undefined, 'a past date the user never mentioned is not saved');    assert.match(guessed.message, /询问用户/);    const stated = await run({ eaten_at: '昨天 19:00', time_confirmed: true });    assert.equal(stated.ok, true); assert.equal(stated.eatenAt, local(19, 0, 13), 'a time the user stated for yesterday is kept');    const confirmed = await run({ eaten_at: '2026-12-11T18:00', time_confirmed: true });    assert.equal(confirmed.ok, true); assert.equal(confirmed.eatenAt, new Date(2026, 11, 11, 18, 0).toISOString());    const fromPhoto = await run({}, { imagePaths: ['/lunch.jpg'] });    assert.equal(fromPhoto.ok, true); assert.equal(fromPhoto.eatenAt, local(12, 5), 'the shooting time of the photo wins when the user said nothing');    const guessedWithPhoto = await run({ eaten_at: '2026-12-14T07:00' }, { imagePaths: ['/lunch.jpg'] });    assert.equal(guessedWithPhoto.eatenAt, local(12, 5), 'a time the model made up never overrides the shooting time of the photo');    listed = [recordAt('a', now, 12, 0), recordAt('b', now, 12, 20), recordAt('c', now, 18, 30, 'dinner')];    listed = [recordAt('a', now, 12, 0), recordAt('b', now, 12, 20), recordAt('c', now, 18, 30, 'dinner')];    for (const args of [{ category: 'lunch' }, { category: 'dinner' }, {}]) {      const unknown = await run(args);      assert.equal(unknown.ok, false); assert.equal(unknown.need, 'meal_time', 'without a stated time or a photo the user is asked, even when earlier meals exist');      assert.equal(unknown.eatenAt, undefined);    }    assert.notEqual((await run({}, { imagePaths: ['/lunch.jpg'] })).eatenAt, now.toISOString(), 'the recording time is never used as the meal time');  });});test('a photo only backs the meal being confirmed now: a save receipt ends the look-back', async () => {  const now = new Date(2026, 11, 14, 14, 29, 0, 0);  await withClock(now, async () => {    const drafts = []; const seen = [];    const taken = { '/old.jpg': new Date(2026, 11, 11, 11, 13).toISOString() };    const tool = createHealthMealTools(() => ({ list: async () => [], save: async draft => { drafts.push(draft); return { id: 'm' }; } }),      async () => seen, undefined, { photoTakenAt: async uri => taken[uri] ?? null }).find(t => t.name === 'save_meal');    const run = async () => JSON.parse(await tool.execute(JSON.stringify({ foods: [{ name: '米饭' }] }), { filesDir: '', sessionId: 's', userMessage: '', runId: 'r', toolCallId: 'c' }));    seen.push({ role: 'user', imagePaths: ['/old.jpg'] });    assert.equal((await run()).ok, true); assert.equal(drafts[0].eatenAt, taken['/old.jpg'], 'the latest photo message supplies the shooting time');    seen.push({ role: 'assistant', mealReceipt: true }, { role: 'user', imagePaths: [] });    const later = await run();    assert.equal(later.ok, false); assert.equal(later.need, 'meal_time', 'a later text-only meal does not reuse the photo from before the last save');  });});test('nutrition comes from the model estimates and energy is derived from the estimated macros', async () => {  let document = { records: [], deletedSourceKeys: [] };  const store = new MealRecordStore({ load: () => document, save: next => { document = next; } }, () => new Date('2026-12-15T02:00:00Z'), () => 'meal-1');  const tool = createHealthMealTools(() => ({ list: async () => store.list(), save: draft => store.save(draft, async () => false) }), undefined, undefined,    { photoTakenAt: async () => null }).find(t => t.name === 'save_meal');  const result = JSON.parse(await tool.execute(JSON.stringify({ category: 'lunch', eaten_at: '今天 12:00', time_confirmed: true,    foods: [{ name: '包子', amount: { amount: 2, unit: '个' }, protein: 16, fat: 6, carbs: 80 }] }),    { filesDir: '', sessionId: 's', userMessage: '', runId: 'r', toolCallId: 'c', imagePaths: [] }));  assert.equal(result.ok, true);    const food = result.record.foods[0];
  assert.equal(food.calories, 16 * 4 + 6 * 9 + 80 * 4, 'energy is derived from the estimated macros (4 / 9 / 4)');  assert.equal(food.protein, 16); assert.equal(food.nutritionSource, 'estimate');  assert.equal(food.nutrients.find(item => item.id === 'calcium'), undefined, 'micro nutrients stay unknown');});

test('an unknown meal time leaves a pending note in the session, and that note does not end the photo look-back', async () => {
  const notes = [], seen = [], forwarded = [];
  const tool = createHealthMealTools(() => ({ list: async () => [], save: async (draft, uris) => { forwarded.push(uris); return { id: 'm', foods: draft.foods, eatenAt: draft.eatenAt, category: draft.category }; } }),
    async () => seen, async text => { notes.push(text); }, { photoTakenAt: async uri => uri === '/old.jpg' ? '2026-12-15T04:00:00.000Z' : null })
    .find(t => t.name === 'save_meal');
  const context = { filesDir: '', sessionId: 's', userMessage: '', runId: 'r', toolCallId: 'c' };
  const asked = JSON.parse(await tool.execute(JSON.stringify({ foods: [{ name: '米饭' }] }), context));
  assert.equal(asked.need, 'meal_time');
  assert.equal(notes.length, 1); assert.ok(notes[0].startsWith('[系统待办] '), 'the unsaved request is written down for the next turn');
  seen.push({ role: 'user', imagePaths: ['/old.jpg'] }, { role: 'assistant', content: notes[0] });
  const saved = JSON.parse(await tool.execute(JSON.stringify({ foods: [{ name: '米饭' }] }), { ...context, toolCallId: 'c2' }));
  assert.equal(saved.ok, true, 'the shooting time of the earlier photo completes the pending meal');
  assert.deepEqual(forwarded, [['/old.jpg']], 'the photo before the pending note still belongs to the meal being recorded');
});