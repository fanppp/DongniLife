import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
const read = async relative => (await readFile(new URL('../entry/src/main/ets/' + relative, import.meta.url), 'utf8')).replace(/^import[\s\S]*?from ['"][^'"]+['"];\s*/gm, '');
const time = await read('recommend/RecTime.ets');
const scenario = await read('recommend/meal/MealScenario.ets');
const source = `const REC_TRIGGER_TIME_WINDOW='time_window', REC_TRIGGER_MEAL_LOGGED='meal_logged', REC_EVIDENCE_MEAL_PREFIX='meal-', REC_EVIDENCE_PROFILE_PREFIX='profile-';
const summarizeText=(text,limit)=>text.slice(0,limit); const recExtractNutritionTags=()=>[];\n` + time + '\n' + scenario;
const { MealScenario } = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source, { mode: 'transform' })).toString('base64'));
const instance = new MealScenario({ sha256Text: value => value });
function deps(now, entries) { return { now: () => now, readHealthMemory: () => entries, queryEatEvents: () => [], profileLines: () => ['饮食偏好：普通'], locationLabel: () => '', filesDir: '' }; }
async function candidates(now, entries) {
  const context = await instance.assemble(deps(now, entries), { kind: 'time_window', scenarioId: 'meal', firedAt: now.toISOString(), payload: '' });
  return instance.ruleCandidates(context);
}
test('yesterday dinner does not hide today dinner and an explicitly categorized current meal does', async () => {
  const now = new Date(2026, 10, 26, 17, 0);
  const yesterday = { id: 'old', text: '吃了米饭', source: 'structured-meal:dinner', createdAt: new Date(2026, 10, 25, 17, 0).toISOString() };
  assert.equal((await candidates(now, [yesterday])).length, 1);
  const current = { ...yesterday, id: 'today', createdAt: new Date(2026, 10, 26, 15, 0).toISOString() };
  assert.equal((await candidates(now, [current])).length, 0);
});
test('record-meal candidates have independent delivery identities across days and meal slots', async () => {
  const lunch = (await candidates(new Date(2026, 10, 26, 12), []))[0];
  const dinner = (await candidates(new Date(2026, 10, 26, 17), []))[0];
  const tomorrow = (await candidates(new Date(2026, 10, 27, 17), []))[0];
  assert.notEqual(lunch.id, dinner.id); assert.notEqual(dinner.id, tomorrow.id);
});
