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
  if (url.endsWith('/utils/AppLogger.ets')) {
    return { format: 'module', shortCircuit: true, source: 'export const AppLogger = { warnCause() {} };' };
  }
  if (url.endsWith('.ets')) {
    return { format: 'module', shortCircuit: true, source: stripTypeScriptTypes(readFileSync(new URL(url), 'utf8'), { mode: 'transform' }) };
  }
  return next(url, context);
} });
const domain = await import('../entry/src/main/ets/domain/health/DailyNutritionAnalysis.ts');
const { DailyNutritionAnalysisService } = await import('../entry/src/main/ets/services/health/DailyNutritionAnalysisService.ets');
hook.deregister();

const DAY = '2026-12-15';
const NOON_HOUR = 12;
const DINNER_HOUR = 19;
const FOOD_RICE = { name: '米饭', portion: '一碗', calories: 200, protein: 4, fat: 0.5, carbs: 45, nutritionSource: 'estimate', amount: { amount: 150, unit: 'g' } };
const FOOD_FISH = { name: '清蒸鱼', portion: '一份', calories: 180, protein: 20, fat: 10, carbs: 5, nutritionSource: 'estimate' };
const FOOD_SOUP = { name: '紫菜汤', portion: '一碗', calories: 10, protein: 1, fat: 0.5, carbs: 1, nutritionSource: 'estimate' };
const FOOD_UNKNOWN = { name: '蛋糕', portion: '一块', nutritionSource: 'unknown' };
const meal = (id, category, hour, foods, updatedAt = 'u1') => ({ id, category, eatenAt: new Date(2026, 11, 15, hour, 0).toISOString(), foods,
  attachments: [], source: 'chat', sourceKey: id, createdAt: 'c', updatedAt, version: 1 });
const DAY_RECORDS = [meal('dinner', 'dinner', DINNER_HOUR, [FOOD_SOUP]), meal('lunch', 'lunch', NOON_HOUR, [FOOD_RICE, FOOD_FISH])];
const MODEL_ANSWER = JSON.stringify({ summary: '午餐有鱼有饭，蛋白质充足；晚餐偏少。', suggestions: ['早餐加一个鸡蛋', '晚餐补一些蔬菜'] });
const config = { plannerBaseUrl: 'https://planner.invalid', plannerModel: 'm', plannerApiKey: '' };

function gateway(answer) {
  const prompts = [];
  return { prompts, async chatPlanner(prompt) { prompts.push(prompt); if (answer instanceof Error) throw answer; return typeof answer === 'function' ? answer(prompt) : answer; } };
}

test('daily facts list every meal of the day with its foods, portions and nutrient values, plus whole-day totals', () => {
  const records = [...DAY_RECORDS, meal('other-day', 'breakfast', 8, [FOOD_RICE])];
  records[records.length - 1].eatenAt = new Date(2026, 11, 14, 8, 0).toISOString();
  const facts = domain.dailyNutritionFacts(records, DAY);
  assert.deepEqual(facts.meals.map(item => [item.category, item.time]), [['午餐', '12:00'], ['晚餐', '19:00']], 'meals of the day in time order; other days are ignored');
  assert.deepEqual(facts.meals[0].foods[0], { name: '米饭', portion: '一碗', grams: 150, calories: 200, protein: 4, fat: 0.5, carbs: 45 });
  assert.equal(facts.meals[0].foods[1].grams, undefined, 'a portion without a gram weight stays unknown');
  assert.deepEqual(facts.totals, { calories: 390, protein: 25, fat: 11, carbs: 51 });
  assert.equal(facts.foodsLackingNutrition, 0);
  assert.equal(domain.dailyNutritionFacts([...DAY_RECORDS, meal('cake', 'snack', 16, [FOOD_UNKNOWN])], DAY).foodsLackingNutrition, 1,
    'a food without nutrient values is counted');
  assert.equal(domain.dailyNutritionFacts(DAY_RECORDS, '2026-12-14'), null, 'a day without meals has nothing to analyse');
});

test('the fingerprint of a day follows its own records only and changes when one of them is edited', () => {
  const other = meal('other', 'breakfast', 8, [FOOD_SOUP]);
  other.eatenAt = new Date(2026, 11, 14, 8, 0).toISOString();
  const fingerprint = domain.dailyAnalysisFingerprint(DAY_RECORDS, DAY);
  assert.equal(domain.dailyAnalysisFingerprint([...DAY_RECORDS].reverse(), DAY), fingerprint, 'order does not matter');
  assert.equal(domain.dailyAnalysisFingerprint([...DAY_RECORDS, other], DAY), fingerprint, 'other days do not matter');
  assert.notEqual(domain.dailyAnalysisFingerprint([DAY_RECORDS[0], meal('lunch', 'lunch', NOON_HOUR, [FOOD_RICE], 'u2')], DAY), fingerprint);
  assert.equal(fingerprint, 'dinner:u1|lunch:u1');
});

test('the prompt carries the recorded foods and values and asks for a short summary with a few concrete suggestions', () => {
  const prompt = domain.buildDailyAnalysisPrompt(domain.dailyNutritionFacts(DAY_RECORDS, DAY));
  assert.ok(prompt.includes('"name":"清蒸鱼"') && prompt.includes('"calories":390'), 'the model sees what was eaten and the day totals');
  assert.match(prompt, /"summary"/); assert.match(prompt, /"suggestions"/);
  assert.match(prompt, /不做医疗诊断/);
});

test('model output is read from JSON or plain text, incomplete output is rejected, and suggestions are deduplicated and capped', () => {
  assert.deepEqual(domain.parseDailyAnalysis(MODEL_ANSWER), { summary: '午餐有鱼有饭，蛋白质充足；晚餐偏少。', suggestions: ['早餐加一个鸡蛋', '晚餐补一些蔬菜'] });
  assert.deepEqual(domain.parseDailyAnalysis('```json\n' + MODEL_ANSWER + '\n```'), domain.parseDailyAnalysis(MODEL_ANSWER), 'fenced JSON is accepted');
  assert.deepEqual(domain.parseDailyAnalysis('今天午餐搭配均衡，晚餐偏清淡。'), { summary: '今天午餐搭配均衡，晚餐偏清淡。', suggestions: [] },
    'a plain answer is kept as the summary');
  const repeated = ['多喝水', '多喝水', '加一份蔬菜', '加一个鸡蛋', '再加一份水果'];
  assert.deepEqual(domain.parseDailyAnalysis(JSON.stringify({ summary: 's', suggestions: repeated })).suggestions, ['多喝水', '加一份蔬菜', '加一个鸡蛋']);
  assert.equal(domain.parseDailyAnalysis('{"suggestions":["x"]}'), null, 'output without a summary is not used');
  assert.equal(domain.parseDailyAnalysis('   '), null);
});

test('the analysis prefers the model, falls back to the rule-based text when the model fails or is unavailable, and needs no model for an empty day', async () => {
  const failures = [];
  const model = answer => async () => answer;
  const fromModel = await domain.analyseDailyNutrition(DAY_RECORDS, DAY, model(MODEL_ANSWER), error => failures.push(error));
  assert.equal(fromModel.generatedBy, 'model'); assert.deepEqual(fromModel.suggestions, ['早餐加一个鸡蛋', '晚餐补一些蔬菜']);
  const template = domain.templateDailyAnalysis(DAY_RECORDS, DAY);
  const prose = await domain.analyseDailyNutrition(DAY_RECORDS, DAY, model('今天整体清淡。'));
  assert.equal(prose.generatedBy, 'model'); assert.equal(prose.summary, '今天整体清淡。');
  assert.deepEqual(prose.suggestions, template.suggestions, 'suggestions the model left out come from the rules');
  const failed = await domain.analyseDailyNutrition(DAY_RECORDS, DAY, model(new Error('timeout')), error => failures.push(error));
  assert.deepEqual([failed.generatedBy, failed.summary, failed.suggestions], ['template', template.summary, template.suggestions]);
  assert.deepEqual((await domain.analyseDailyNutrition(DAY_RECORDS, DAY, undefined)).generatedBy, 'template');
  assert.equal(failures.length, 1);
  let called = false;
  assert.equal(await domain.analyseDailyNutrition([], DAY, async () => { called = true; return MODEL_ANSWER; }), null);
  assert.equal(called, false, 'a day without meals never calls the model');
});

test('the service calls the model once per record state of a day and keeps working without a model', async () => {
  const planner = gateway(MODEL_ANSWER);
  const service = new DailyNutritionAnalysisService(planner, () => config);
  const first = await service.analyse(DAY_RECORDS, DAY);
  assert.equal(first.generatedBy, 'model');
  assert.equal((await service.analyse([...DAY_RECORDS].reverse(), DAY)).summary, first.summary);
  assert.equal(planner.prompts.length, 1, 'unchanged records reuse the cached analysis');
  const changed = [DAY_RECORDS[0], meal('lunch', 'lunch', NOON_HOUR, [FOOD_RICE, FOOD_FISH, FOOD_SOUP], 'u2')];
  await service.analyse(changed, DAY);
  assert.equal(planner.prompts.length, 2, 'an edited meal is analysed again');
  assert.equal(await service.analyse([], DAY), null);
  assert.equal((await new DailyNutritionAnalysisService(undefined, () => config).analyse(DAY_RECORDS, DAY)).generatedBy, 'template',
    'no model gateway means the rule-based analysis');
  assert.equal((await new DailyNutritionAnalysisService(planner, () => ({ ...config, plannerBaseUrl: '' })).analyse(DAY_RECORDS, DAY)).generatedBy, 'template',
    'an unconfigured model endpoint is not called');
  const broken = gateway(new Error('offline'));
  assert.equal((await new DailyNutritionAnalysisService(broken, () => config).analyse(DAY_RECORDS, DAY)).generatedBy, 'template');
});
