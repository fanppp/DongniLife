import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { registerHooks } from 'node:module';
const hook = registerHooks({ resolve(specifier, context, next) {
  if (context.parentURL?.endsWith('.ts') && specifier.startsWith('.') && !/\.[a-z]+$/.test(specifier)) return next(specifier + '.ts', context);
  return next(specifier, context);
} });
const { canonicalMealTime } = await import('../entry/src/main/ets/domain/health/MealPolicies.ts');
const { recordOwnerKey } = await import('../entry/src/main/ets/domain/records/RecordOwnerKey.ts');
hook.deregister();
const read = async file => (await readFile(new URL('../entry/src/main/ets/' + file, import.meta.url), 'utf8')).replace(/^import[\s\S]*?from ['"][^'"]+['"];\s*/gm, '');
const source = await read('utils/ShareIntentRouter.ets');
let savedMeal, savedExpress;
const fixture = {
  DataManagerStorage: class {}, parseJsonCompat: JSON.parse, canonicalMealTime, recordOwnerKey,
  SHARE_INTENT_FOOD: 'food', SHARE_INTENT_EXPRESS: 'express', SHARE_INTENT_TRIP: 'trip',
  recTimeSlotOf: () => 'dinner', saveTripSignal: async () => {}, isValidLocalDate: () => true,
  personalIntelligenceSession: { capture: () => 1, require: () => ({ subjectGroupId: 'group-a', subjectId: 'user-a' }), assert() {} },
  HealthMealService: { forDirectory: () => ({ async save(...args) { savedMeal = args; return { id: 'meal-1' }; } }) },
  ExpressRecordService: class { async save(...args) { savedExpress = args; return { status: 'saved', id: args[0].sourceKey }; } },
  RecordSaveCancelledError: class extends Error {}
};
globalThis.__healthRoutingFixture = fixture;
const compile = text => 'data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(text, { mode: 'transform' })).toString('base64');
const { ShareIntentRouter } = await import(compile('const {' + Object.keys(fixture).join(',') + '}=globalThis.__healthRoutingFixture;\n' + source + '\n//# sourceURL=ShareIntentRouter-under-test.mjs'));
const image = { id: 'share-image-id', uri: 'file://media/original-photo', title: '快递', summary: '', category: 'food', date: '2026-11-26' };

test('food shares save structured item calories and the actual image through the common service', async () => {
  const insight = { intents: [{ type: 'food', fields: { meal: '晚餐', foods: '米饭', time: '2026-11-26 17:00',
    foods_json: JSON.stringify([{ name: '米饭', portion: '一碗', calories: 200, nutritionSource: 'estimate' }]) } }] };
  const proposal = ShareIntentRouter.buildProposals(image, insight)[0];
  const token = { isCancelled: false };
  await ShareIntentRouter.execute('/app', proposal, token);
  assert.equal(savedMeal[0].category, 'dinner'); assert.equal(savedMeal[0].foods[0].calories, 200);
  assert.equal(savedMeal[0].eatenAt, canonicalMealTime('2026-11-26T17:00'));
  assert.deepEqual(savedMeal[1], [image.uri]); assert.equal(savedMeal[4], token);
});

test('record ownership includes both account group and subject without delimiter collisions', () => {
  assert.notEqual(recordOwnerKey({ subjectGroupId: 'group-a', subjectId: 'same' }), recordOwnerKey({ subjectGroupId: 'group-b', subjectId: 'same' }));
  assert.notEqual(recordOwnerKey({ subjectGroupId: 'a:b', subjectId: 'c' }), recordOwnerKey({ subjectGroupId: 'a', subjectId: 'b:c' }));
});

test('tracking-only express shares retain tracking number and original image for comparison', async () => {
  const insight = { intents: [{ type: 'express', fields: { tracking_number: 'SF12345', picked_up: 'false' } }] };
  const proposal = ShareIntentRouter.buildProposals(image, insight)[0];
  assert.ok(proposal);
  await ShareIntentRouter.execute('/app', proposal);
  assert.equal(savedExpress[0].trackingNumber, 'SF12345'); assert.equal(savedExpress[0].imagePath, image.uri);
});

test('pickup todos with missing express intent still use the duplicate gate and create no independent raw task', async () => {
  const writerSource = await read('utils/ShareMemoryWriter.ets');
  const dependencies = { DataManagerStorage: class {}, ShareIntentRouter, parseNumberedEntries: () => [] };
  globalThis.__healthWriterFixture = dependencies;
  const { ShareMemoryWriter } = await import(compile('const {' + Object.keys(dependencies).join(',') + '}=globalThis.__healthWriterFixture;\n' + writerSource));
  ShareMemoryWriter.save = () => assert.fail('Express pickup must not bypass the shared duplicate gate');
  const insight = { intents: [], todo: { type: 'pickup', text: '去驿站取快递', deadline: '' }, structured: { place: '', order: 'SF6789' } };
  const saved = await ShareMemoryWriter.saveChecked('/app', image, insight, true, undefined, false);
  assert.match(saved, /^express:/); assert.equal(savedExpress[0].trackingNumber, 'SF6789'); assert.equal(savedExpress[0].imagePath, image.uri);
  await assert.rejects(ShareMemoryWriter.saveChecked('/app', image, { ...insight, todo: null }, false, undefined, false), /另一个账号/);
});

test('a new account can prepare its isolated health records without importing the original account legacy data', async () => {
  const root = await read('composition/MainCompositionRoot.ets');
  const start = root.indexOf('  async prepareHealthRecords(');
  const end = root.indexOf('  readonly model:', start);
  assert.ok(start > 0 && end > start);
  let opened = 0;
  const bindings = { HarmonyIntelligenceRuntime: { async open() { opened++; }, mayImportLocalData: () => false,
      foreignMealPartitions: () => { assert.equal(opened, 1); return []; } },
    HealthMealService: { authorizeLegacyMigration: () => assert.fail('Foreign legacy data cannot be claimed'),
      forDirectory: () => ({ mergeOtherPartitions: () => assert.fail('Unlisted partitions cannot be merged') }) },
    ExpressRecordService: { importLegacy: () => assert.fail('Foreign pickups cannot be imported') }, DataManagerStorage: class {}, personalIntelligenceSession: {} };
  globalThis.__prepareHealthFixture = bindings;
  const { PrepareFixture } = await import(compile('const {' + Object.keys(bindings).join(',') + '}=globalThis.__prepareHealthFixture;\nexport class PrepareFixture { recommendationContext=()=>({}); aiAccess={ensure(){return true;}};\n' + root.slice(start, end) + '}'));
  await new PrepareFixture().prepareHealthRecords('/app'); assert.equal(opened, 1);
});

test('closing health chat during asynchronous preparation cannot launch a late model run', async () => {
  const index = await read('pages/Index.ets');
  const callback = /sendChat: async \(agentId:[\s\S]+?return this\.agentPageActions\.sendChat\(agentId, text, imageUris, onText\);\s*\}/.exec(index);
  assert.ok(callback);
  const { make } = await import(compile('class AgentOperationCancelledError extends Error {}\nexport function make() { return {' + callback[0] + '}; }'));
  let finish, calls = 0, active = true;
  const prepared = new Promise(resolve => { finish = resolve; });
  const bindings = { prepareHealthRecords: () => prepared, agentPageActions: { sendChat() { calls++; return Promise.resolve('late'); } } };
  const pending = make.call(bindings).sendChat('health', '记录', [], undefined, () => active);
  active = false; finish();
  await assert.rejects(pending); assert.equal(calls, 0);
});
