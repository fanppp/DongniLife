import assert from 'node:assert/strict';
import test from 'node:test';
import { registerHooks, stripTypeScriptTypes } from 'node:module';
import { readFileSync } from 'node:fs';
const hook = registerHooks({ resolve(specifier, context, next) {
  if (/\.(ets|ts)$/.test(context.parentURL ?? '') && specifier.startsWith('.') && !/\.[a-z]+$/.test(specifier)) return next(specifier + '.ts', context);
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
  const args = { category: 'dinner', eaten_at: '2026-11-26T17:00:00+08:00', foods: [{ name: '鸡蛋', portion: '一个', calories: 80, protein: 7, nutritionSource: 'estimate' }, { name: '汤', portion: '一碗', nutritionSource: 'unknown' }], attachments: ['/forged.jpg'], force: true };
  assert.equal(JSON.parse(await save.execute(JSON.stringify(args), context)).ok, true);
  const saved = store.list()[0];
  assert.equal(saved.foods[0].calories, 80); assert.equal(saved.foods[1].calories, undefined);
  assert.deepEqual(forwarded.uris, ['/real.jpg']); assert.equal(saved.attachments.length, 0);
  await save.execute(JSON.stringify(args), context); assert.equal(store.list().length, 1);
  const query = tools.find(tool => tool.name === 'query_meals');
  const result = JSON.parse(await query.execute('{"date":"2026-11-26"}', context));
  assert.equal(result.summary.calories, 80); assert.equal(result.summary.missingCalories, 1);
  await assert.rejects(query.execute('{"date":"2026-02-30"}', context), /有效/);
});
test('cancelled duplicate is terminal and is never described as successfully recorded', async () => {
  const tool = createHealthMealTools(() => ({ list: async () => [], save: async () => null })).find(tool => tool.name === 'save_meal');
  const result = await tool.execute(JSON.stringify({ category: 'dinner', foods: [{ name: '饭', portion: '', nutritionSource: 'unknown' }] }), { filesDir: '', sessionId: '', userMessage: '', runId: 'r' });
  assert.equal(JSON.parse(result).ok, false); assert.match(tool.terminalResultMessage(result), /取消/);
});

test('two distinct calls in one run save two meals, while replaying one call stays idempotent', async () => {
  let document = { records: [], deletedSourceKeys: [] }; let sequence = 0;
  const store = new MealRecordStore({ load: () => document, save: value => { document = value; } }, () => new Date(), () => 'meal-' + ++sequence);
  const tool = createHealthMealTools(() => ({ list: async () => store.list(), save: draft => store.save(draft, async () => true) })).find(tool => tool.name === 'save_meal');
  const context = { runId: 'same-run', toolCallId: 'call-1', sessionId: 's', filesDir: '', userMessage: '' };
  const apple = JSON.stringify({ category: 'snack', foods: [{ name: '苹果', portion: '一个', nutritionSource: 'unknown' }] });
  const egg = JSON.stringify({ category: 'snack', foods: [{ name: '鸡蛋', portion: '一个', nutritionSource: 'unknown' }] });
  await tool.execute(apple, context);
  const second = JSON.parse(await tool.execute(egg, { ...context, toolCallId: 'call-2' }));
  assert.equal(second.record.foods[0].name, '鸡蛋'); assert.equal(store.list().length, 2);
  await tool.execute(egg, { ...context, toolCallId: 'call-2' }); assert.equal(store.list().length, 2);
});
