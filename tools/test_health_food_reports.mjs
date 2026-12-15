import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { registerHooks } from 'node:module';

const hook = registerHooks({ resolve(specifier, context, next) {
  if (/\.(ets|ts)$/.test(context.parentURL ?? '') && specifier.startsWith('.') && !/\.[a-z]+$/.test(specifier)) return next(specifier + '.ts', context);
  return next(specifier, context);
} });
const load = name => import('../entry/src/main/ets/' + name);
const policies = await load('domain/health/MealPolicies.ts');
const { MealRecordStore } = await load('services/health/MealRecordStore.ts');
const { WeightRecordStore } = await load('services/health/WeightRecordStore.ts');
const report = await load('domain/health/HealthReport.ts');
const format = await load('domain/health/HealthFormat.ts');
const { nutrientValue, NUTRIENT_IDS } = await load('domain/health/NutritionModels.ts');
const { latestWeight } = await load('domain/health/WeightModels.ts');
hook.deregister();

const NOON_HOUR = 12;
const nutrient = (id, value, source = 'user') => nutrientValue(id, value, source);
const meal = (id, dateKey, foods, category = 'lunch') => {
  const [year, month, day] = dateKey.split('-').map(Number);
  const eatenAt = new Date(year, month - 1, day, NOON_HOUR).toISOString();
  return { id, category, eatenAt, foods: foods.map((food, index) => ({ name: food.name ?? 'food-' + index, portion: '', nutritionSource: 'unknown', nutrients: food.nutrients })),
    attachments: [], source: 'test', sourceKey: 'test:' + id, createdAt: eatenAt, updatedAt: eatenAt, version: 1 };
};
const weight = (id, dateKey, kg, hour = 7) => {
  const [year, month, day] = dateKey.split('-').map(Number);
  const measuredAt = new Date(year, month - 1, day, hour).toISOString();
  return { id, measuredAt, kg, createdAt: measuredAt, updatedAt: measuredAt, sourceKey: 'w:' + id, version: 1 };
};
const localDate = dateKey => { const [year, month, day] = dateKey.split('-').map(Number); return new Date(year, month - 1, day, NOON_HOUR); };

const draftOf = foods => ({ category: 'lunch', eatenAt: new Date().toISOString(), foods, attachments: [], source: 'test', sourceKey: 'test' });

test('nutrition covers energy and the three macros only; user and label values are kept per nutrient', async () => {
  let document = { records: [], deletedSourceKeys: [] };
  const store = new MealRecordStore({ load: () => document, save: next => { document = next; } }, () => new Date('2026-12-14T08:00:00Z'), () => 'id');
  await store.save(draftOf([{ name: '包子', portion: '两个', nutritionSource: 'estimate', calories: 300, protein: 12, fat: 8, carbs: 50 }]), async () => false);
  const estimated = store.list()[0].foods[0];
  assert.deepEqual(estimated.nutrients.map(item => [item.id, item.source]), [['calories', 'estimate'], ['protein', 'estimate'], ['fat', 'estimate'], ['carbs', 'estimate']]);
  assert.equal(estimated.nutritionSource, 'estimate');
  const mixed = policies.validateMealDraft(draftOf([{ name: '牛奶', portion: '', nutritionSource: 'unknown', nutrients: [nutrient('calories', 120, 'estimate'), nutrient('protein', 8, 'label')] }]));
  assert.equal(mixed.foods[0].calories, 120); assert.equal(mixed.foods[0].nutritionSource, 'label', 'compat fields follow the per-nutrient data and the label wins over the estimate');
  assert.equal(mixed.foods[0].nutrients.find(item => item.id === 'protein').source, 'label');
  const zero = policies.validateMealDraft(draftOf([{ name: '水', portion: '', nutritionSource: 'user', calories: 0 }]));
  assert.equal(zero.foods[0].calories, 0, 'an explicit zero is kept');
  assert.deepEqual(NUTRIENT_IDS, ['calories', 'protein', 'fat', 'carbs'], 'only energy and the three macros exist');
  assert.throws(() => policies.validateMealDraft(draftOf([{ name: 'x', portion: '', nutritionSource: 'unknown', nutrients: [nutrient('calcium', 1, 'user')] }])), /营养项标识无效/, 'micro nutrients are no longer accepted');
  assert.throws(() => policies.validateMealDraft(draftOf([{ name: 'x', portion: '', nutritionSource: 'unknown', calories: 100 }])), /标明来源/);
});

test('records written with a source or basis this build does not know keep their values and can still be edited', async () => {
  const stored = { id: 'old', category: 'lunch', eatenAt: new Date().toISOString(), attachments: [], source: 'chat', sourceKey: 'old', createdAt: 'c', updatedAt: 'u', version: 1,
    foods: [{ name: '米饭', portion: '一碗', calories: 200, nutritionSource: 'retired', amount: { amount: 1, unit: '碗', basisAmount: 200, basisUnit: 'g' },
      nutrients: [{ id: 'calories', unit: 'kcal', value: 200, source: 'retired', basis: { sourceName: 'x', entryId: '1', foodName: '米饭', dataVersion: '1', basisType: 'per100g', basisAmount: 100, value: 200 } }] }] };
  let document = { records: [stored], deletedSourceKeys: [] };
  const store = new MealRecordStore({ load: () => document, save: next => { document = next; } }, () => new Date('2026-12-14T08:00:00Z'), () => 'id');
  const food = store.list()[0].foods[0];
  assert.equal(food.nutrients[0].value, 200); assert.equal(food.nutrients[0].source, 'user');
  assert.equal(food.nutrients[0].basis, undefined); assert.equal(food.nutritionSource, 'user');
  assert.deepEqual(food.amount, { amount: 1, unit: '碗' }, 'the portion is kept without its former conversion basis');
  const edited = await store.updateNutrition('old', 1, [{ index: 0, values: [nutrient('protein', 5, 'estimate')], clear: [] }]);
  assert.equal(edited.version, 2); assert.equal(edited.foods[0].calories, 200); assert.equal(edited.foods[0].protein, 5);
});

test('legacy records are projected per nutrient on read and compat fields are regenerated from per-nutrient data', async () => {
  let document = { records: [], deletedSourceKeys: [] };
  const store = new MealRecordStore({ load: () => document, save: next => { document = next; } }, () => new Date('2026-12-14T08:00:00Z'), () => 'id');
  const saved = await store.save({ category: 'dinner', eatenAt: '2026-12-14T10:00:00Z', foods: [{ name: '鸡蛋', portion: '', calories: 80, protein: 7, nutritionSource: 'user' }], attachments: [], source: 'chat', sourceKey: 'legacy' }, async () => false);
  assert.deepEqual(saved.foods[0].nutrients.map(item => [item.id, item.value, item.source]), [['calories', 80, 'user'], ['protein', 7, 'user']]);
  assert.equal(saved.version, 1);
  const rich = policies.validateMealDraft({ category: 'dinner', eatenAt: '2026-12-14T10:00:00Z', foods: [{ name: 'x', portion: '', nutritionSource: 'unknown', nutrients: [nutrient('calories', 100, 'estimate'), nutrient('fat', 5, 'label')] }], attachments: [], source: 't', sourceKey: 'k' });
  assert.equal(rich.foods[0].calories, 100); assert.equal(rich.foods[0].nutritionSource, 'label', 'compat fields follow the per-nutrient data');
  const updated = await store.updateNutrition(saved.id, 1, [{ index: 0, values: [nutrient('fat', 25, 'label')], clear: ['protein'] }]);
  assert.equal(updated.version, 2); assert.equal(updated.foods[0].protein, undefined); assert.equal(updated.foods[0].calories, 80);
  await assert.rejects(store.updateNutrition(saved.id, 1, [{ index: 0, values: [] }]), /已变化/, 'a stale version cannot overwrite');
  await assert.rejects(store.updateNutrition(saved.id, 2, [{ index: 0, name: '米饭', values: [] }]), /不是/, 'index and target food must agree');
  await assert.rejects(store.updateNutrition('missing', 1, []), /已删除/);
  const cleared = await store.updateNutrition(saved.id, 2, [{ index: 0, values: [], clear: ['calories', 'fat'] }]);
  assert.equal(cleared.foods[0].calories, undefined); assert.equal(cleared.foods[0].nutritionSource, 'unknown');
});

test('weight ledger is idempotent per operation, keeps tombstones, checks versions and allows several weigh-ins a day', async () => {
  let document = { records: [], deletedSourceKeys: [] };
  const store = new WeightRecordStore({ load: () => document, save: next => { document = next; } }, () => new Date('2026-12-14T08:00:00Z'), () => 'w' + document.records.length + document.deletedSourceKeys.length);
  const input = (kg, measuredAt, key) => ({ kg, measuredAt, sourceKey: key });
  const first = await store.save(input(70, '2026-12-14 07:00', 'a'));
  assert.equal((await store.save(input(70, '2026-12-14 07:00', 'a'))).id, first.id, 'a replayed operation returns the same record');
  await store.save(input(71.5, '2026-12-14 21:00', 'b'));
  assert.equal(store.list().length, 2);
  await store.save(input(72, '2026-12-14 07:30', 'c'));
  await assert.rejects(store.save(input(0, '2026-12-14 07:30', 'd')), /正数/);
  await assert.rejects(store.save(input(70, '不是时间', 'e')), /时间/);
  await assert.rejects(store.update(first.id, 99, { kg: 69, measuredAt: first.measuredAt }), /已变化/);
  const edited = await store.update(first.id, 1, { kg: 69.5, measuredAt: '2026-12-14 07:10', note: ' 晨起 ' });
  assert.equal(edited.kg, 69.5); assert.equal(edited.note, '晨起'); assert.equal(edited.version, 2);
  assert.equal(await store.remove(first.id), true); assert.equal(await store.remove(first.id), false);
  assert.equal(await store.save(input(70, '2026-12-14 07:00', 'a')), null, 'a deleted operation does not come back on replay');
});

test('report periods use the local calendar and the nutrition example adds up as specified', () => {
  const records = [
    meal('a', '2016-02-29', [{ nutrients: [nutrient('protein', 100)] }, { nutrients: [] }]),
    meal('b', '2016-03-01', [{ nutrients: [nutrient('protein', 0)] }]),
    meal('c', '2016-03-02', [{ nutrients: [] }])
  ];
  const week = report.reportRange('week', localDate('2016-02-29'), localDate('2016-03-02'));
  assert.deepEqual([week.startDate, week.endDate, week.throughDate, week.ongoing, week.periodDays, week.validDays], ['2016-02-29', '2016-03-06', '2016-03-02', true, 7, 3]);
  const result = report.buildHealthReport(records, [], week);
  const protein = result.nutrients.find(item => item.id === 'protein');
  assert.equal(protein.total, 100); assert.equal(protein.dailyAverage, 50); assert.deepEqual([protein.knownItems, result.recordedItems], [2, 4]);
  assert.deepEqual([protein.knownDays, result.mealDays], [2, 3]);
  assert.equal(result.nutrients.find(item => item.id === 'fat').total, undefined, 'a nutrient nobody recorded has no total');
  const lastDay = report.buildHealthReport(records, [], report.reportRange('week', localDate('2016-03-06'), localDate('2016-03-06')));
  assert.deepEqual([lastDay.validDays, lastDay.ongoing, lastDay.mealDays], [7, true, 3]);
  assert.equal(report.reportRange('week', localDate('2016-03-06'), localDate('2016-03-07')).ongoing, false);
  const month = report.reportRange('month', localDate('2016-01-31'), localDate('2016-01-10'));
  assert.deepEqual([month.startDate, month.endDate, month.periodDays], ['2016-01-01', '2016-01-31', 31]);
  assert.equal(report.reportRange('month', localDate('2016-02-10'), localDate('2016-02-10')).periodDays, 29);
  const tomorrow = report.dateFromLocalKey(format.shiftDateKey(format.localDateKey(new Date()), 1));
  const future = report.reportRange('day', tomorrow, new Date());
  assert.deepEqual([future.future, future.validDays, future.throughDate], [true, 0, '']);
  assert.equal(report.nextReportAnchor('month', '2016-01-31'), '2016-02-29'); assert.equal(report.previousReportAnchor('week', '2016-03-06'), '2016-02-28');
  const contributors = report.buildHealthReport([meal('d', '2016-03-02', [{ name: '米饭', nutrients: [nutrient('calories', 200, 'estimate')] }, { name: '鸡蛋', nutrients: [nutrient('calories', 80)] }, { name: '番茄炒蛋', nutrients: [] }, { name: '鸡蛋', dish: '番茄炒蛋', nutrients: [nutrient('calories', 10)] }])], [], week);
  assert.deepEqual(contributors.contributors.calories.map(item => [item.name, item.amount]), [['米饭', 200], ['鸡蛋', 90]]);
  assert.equal(contributors.recordedItems, 4, 'a dish header is counted once through its ingredients');
});

test('weight trend averages each day, moves over seven calendar days and reports period change', () => {
  const records = [weight('mon1', '2016-02-29', 70), weight('mon2', '2016-02-29', 72), weight('fri', '2016-03-04', 69)];
  const daily = report.weightDailyAverages(records);
  assert.deepEqual(daily.map(point => [point.date, point.kg]), [['2016-02-29', 71], ['2016-03-04', 69]]);
  const moving = report.weightMovingAverage(daily, '2016-03-04');
  assert.deepEqual([moving.value, moving.days], [70, 2]);
  assert.equal(report.weightMovingAverage(daily, '2016-03-12'), undefined, 'a day with no measurement in its window has no average');
  const week = report.reportRange('week', localDate('2016-02-29'), localDate('2016-03-06'));
  assert.deepEqual(report.weightPeriodSummary(records, week), { measuredDays: 2, change: -2, firstDate: '2016-02-29', lastDate: '2016-03-04' });
  assert.equal(report.weightPeriodSummary([records[0], records[1]], week).change, undefined, 'one measurement day has no change');
  const edge = [...records, weight('early', '2016-02-03', 80)];
  assert.equal(report.weightTrend(edge, new Date(2016, 2, 4))[0].moving, undefined);
  const trend = report.weightTrend([...edge, weight('edge', '2016-02-05', 70)], new Date(2016, 2, 4));
  assert.equal(trend.length, 30); assert.equal(trend[0].date, '2016-02-04', 'thirty calendar days ending today');
  assert.equal(trend[1].moving, 75, 'the first measured point reaches records from before the chart window');
  assert.equal(trend[1].average, 70);
  assert.equal(trend[29].average, 69); assert.equal(trend[29].moving, 70, 'the moving average gives each measured day equal weight');
  assert.equal(trend[10].average, undefined, 'days without a measurement stay empty');
  assert.equal(latestWeight(records).id, 'fri');
});

test('local date-time helpers round-trip and reject impossible dates', () => {
  const text = '2026-12-14 07:05';
  assert.equal(format.localDateTimeLabel(format.parseLocalDateTime(text)), text);
  assert.equal(format.parseLocalDateTime('2026-02-30 07:05'), undefined);
  assert.equal(format.parseLocalDateTime('2026-12-14 25:00'), undefined);
  assert.equal(format.shiftDateKey('2016-02-28', 1), '2016-02-29'); assert.equal(format.formatSigned(-2), '−2'); assert.equal(format.formatAmount(undefined), '未知');
});

test('the meal type follows the time of day of the meal', async () => {
  const { inferMealCategory } = await load('domain/health/MealTime.ts');
  assert.equal(inferMealCategory(new Date(2016, 2, 1, 14, 29).toISOString()), 'snack');
  assert.equal(inferMealCategory(new Date(2016, 2, 1, 12, 5).toISOString()), 'lunch');
  assert.equal(inferMealCategory(new Date(2016, 2, 1, 7, 40).toISOString()), 'breakfast');
});

