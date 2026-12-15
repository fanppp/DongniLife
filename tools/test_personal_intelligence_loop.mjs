import test from 'node:test';
import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { createHmac, createHash, randomUUID } from 'node:crypto';
import { IntelligenceSession, GuardedIntelligenceDatabase } from '../entry/src/main/ets/intelligence/IntelligenceSession.ets';
import { IntelligenceMemory } from '../entry/src/main/ets/intelligence/IntelligenceMemory.ets';
import { PiDomainRegistry } from '../entry/src/main/ets/intelligence/domains/PiDomainAdapter.ets';
import { piCreateDomainRegistry } from '../entry/src/main/ets/intelligence/domains/PiDomainCatalog.ets';
import { PiTravelDomain, piTripCancelledKey, piTripCancelledRecord, piTripConfirmedRecord, piTripContextKey, piTripOfGoal,
  piTravelPreferenceRecord, PI_TRAVEL_PLACE_SAVED, PI_TRAVEL_PLACE_SEARCHED, PI_TRAVEL_STRATEGY_OPPORTUNITY, PI_TRAVEL_STRATEGY_STATE,
  PI_TRAVEL_PREFERENCE_EXPRESSED } from '../entry/src/main/ets/intelligence/domains/travel/PiTravelDomain.ets';
import { piMealContextKey, piMealRecord } from '../entry/src/main/ets/intelligence/domains/health/PiHealthDomain.ets';
import { PiSourceEnvelope } from '../entry/src/main/ets/intelligence/datacore/PiSourceEnvelope.ets';
import { DataCoreEventJournal } from '../entry/src/main/ets/intelligence/datacore/PiEventJournal.ets';
import { PiDataCoreService } from '../entry/src/main/ets/intelligence/datacore/PiDataCoreService.ets';
import { PiMemoryFormation } from '../entry/src/main/ets/intelligence/memorycore/PiMemoryFormation.ets';
import { PiMemoryService } from '../entry/src/main/ets/intelligence/memorycore/PiMemoryService.ets';
import { PiGoalTracker, piCanTransition, piPlanStatusOf } from '../entry/src/main/ets/intelligence/memorycore/PiGoalTracker.ets';
import { piProjectProfile } from '../entry/src/main/ets/intelligence/memorycore/PiProfileProjector.ets';
import { piMemoryTypeOf, piResolveConflict } from '../entry/src/main/ets/intelligence/memorycore/PiMemoryLifecycle.ets';
import { ProactiveEngine } from '../entry/src/main/ets/intelligence/proactive/ProactiveEngine.ets';
import { piScenarioSignals } from '../entry/src/main/ets/intelligence/proactive/PiScenarioSignals.ets';
import { PiScenarioStrategy } from '../entry/src/main/ets/intelligence/proactive/PiScenarioStrategy.ets';
import { piProposalOf } from '../entry/src/main/ets/intelligence/PiProposalMapping.ets';
import { IntelligenceRecommendations } from '../entry/src/main/ets/intelligence/IntelligenceRecommendations.ets';
import { PiDecisionLog } from '../entry/src/main/ets/intelligence/PiDecisionLog.ets';
import { piDefaultEvaluationPolicy, piDetectIntent, piEvaluateCandidate } from '../entry/src/main/ets/intelligence/proactive/PiScoring.ets';
import { piBaseCandidate } from '../entry/src/main/ets/intelligence/contracts/PiContractTypes.ets';
import { PI_NAMESPACE_HEALTH_AGENT, PI_NAMESPACE_TRAVEL_AGENT, PI_REASON_DUPLICATE, PI_REASON_SHADOW,
  PI_STRATEGY_MODE_SHADOW, PI_STRATEGY_MODE_LIVE } from '../entry/src/main/ets/intelligence/contracts/PiContractValues.ets';

// 个人智能闭环集成测试：用真实 SQLite 执行 PersonalIntelligence HAR 源码，覆盖
// docs/PersonalIntelligenceLoopArchitecture.md §14.1 / §14.2 / §14.3 的首期验收样例。
const NOW = '2026-11-26T04:00:00.000Z';
const identity = { subjectId: 'loop-subject-a', subjectGroupId: 'dongni-subject-group', keyVersion: 1,
  sessionRevision: 'login-revision', expiresAt: '2026-12-26T04:00:00.000Z' };
const crypto = { nextId: () => randomUUID(), hash: value => createHash('sha256').update(value).digest('hex'),
  fingerprint: { digest: async (user, value) => createHmac('sha256', 'test-key').update(JSON.stringify([user, value])).digest('hex') } };

function sqlite() {
  const connection = new DatabaseSync(':memory:');
  const db = { async execute(sql, params) { return Number(connection.prepare(sql).run(...params).changes); },
    async query(sql, params) { return connection.prepare(sql).all(...params); },
    async transaction(work) {
      connection.exec('BEGIN IMMEDIATE');
      try { const result = await work(db); connection.exec('COMMIT'); return result; }
      catch (error) { connection.exec('ROLLBACK'); throw error; }
    } };
  return { db, connection };
}

class MemoryJournalStore { constructor() { this.text = ''; } load() { return this.text; } save(content) { this.text = content; } }

/** 按运行时的装配方式组装 Data Core、Memory Core 与 HAR 网关；不依赖任何平台 API。 */
async function openLoop() {
  const { db, connection } = sqlite();
  const current = new IntelligenceSession(() => Date.parse(NOW));
  current.establish(identity);
  const generation = current.capture();
  const subjectId = current.require().subjectId;
  const guarded = new GuardedIntelligenceDatabase(db, current, generation);
  const registry = piCreateDomainRegistry();
  const warnings = [];
  const warn = message => warnings.push(message);
  const clock = () => NOW;
  const memory = await IntelligenceMemory.open(guarded, current, crypto, clock, new PiMemoryFormation(registry, warn));
  const authorize = user => current.assert(generation, user);
  const goals = new PiGoalTracker(guarded, await PiGoalTracker.openPlans(guarded, subjectId, authorize), subjectId, registry, clock, warn);
  const journalStore = new MemoryJournalStore();
  const data = new PiDataCoreService(memory, new DataCoreEventJournal(journalStore), registry, guarded, subjectId, goals, clock);
  const memoryService = await PiMemoryService.open({ gateway: memory, db: guarded, userId: subjectId, registry, authorize,
    nextId: crypto.nextId, clock, fingerprint: crypto.fingerprint });
  return { db, connection, current, guarded, registry, memory, data, memoryService, goals, journalStore, warnings };
}

const meal = (id, foods, recordedAt = NOW, corrected = false) =>
  piMealRecord(id, '2026-11-26T04:10:00.000Z', 'lunch', foods, foods.map(() => 'estimate'), recordedAt, corrected);
const trip = (id, destination, start, end, recordedAt = NOW) => piTripConfirmedRecord(id, destination, start, end, recordedAt, recordedAt);

function travelEvent(input) {
  return { namespace: PI_NAMESPACE_TRAVEL_AGENT, idempotencyKey: input.key, domain: 'travel', eventType: input.eventType,
    subjectRef: input.subjectRef ?? 'self', actorRef: 'self', content: input.content, occurredAt: NOW, recordedAt: NOW,
    confidence: 1, sensitivity: 'personal', purposes: ['store_evidence', 'create_event', 'derive_memory',
      'personalize_recommendation', 'share_with_agent'], payloadVersion: 1, payload: input.payload ?? '', objectRefs: [] };
}

async function travelContext(loop) {
  return { trigger: { kind: 'trip_planned', scenarioId: 'trip', firedAt: NOW, payload: '' }, now: NOW, domain: 'travel',
    events: (await loop.data.queryEvents({ domain: 'travel', limit: 50 })).items,
    memories: await loop.memoryService.memories('travel'), goals: await loop.goals.goals('travel'), profile: [] };
}

test('domain registry registers travel and health once and exposes four shadow trigger strategies', () => {
  const registry = piCreateDomainRegistry();
  assert.deepEqual(registry.domains(), ['travel', 'health']);
  assert.throws(() => registry.register(new PiTravelDomain()), /already registered/);
  assert.equal(registry.forDomain('shopping'), undefined);
  const strategies = registry.strategies();
  assert.deepEqual(strategies.map(strategy => strategy.kind).sort(), ['goal', 'opportunity', 'pattern', 'state']);
  assert.ok(strategies.every(strategy => strategy.mode === PI_STRATEGY_MODE_SHADOW && strategy.policy.domain === strategy.domain));
});

test('typed source envelope round-trips; unknown versions and illegal fields are rejected instead of entering Memory', () => {
  const input = loopRegistry().forDomain('travel').mapBusinessRecord(trip('trip-1', '成都', '2026-12-20', '2026-12-23'))[0];
  const envelope = PiSourceEnvelope.fromEvent(input);
  const decoded = PiSourceEnvelope.decode(PiSourceEnvelope.encode(envelope), input.namespace);
  assert.equal(decoded.ok, true);
  assert.equal(decoded.envelope.eventType, 'travel.trip_confirmed');
  assert.equal(decoded.envelope.subjectRef, 'self');
  assert.equal(PiSourceEnvelope.decode(PiSourceEnvelope.encode({ ...envelope, schemaVersion: 2 }), 'travel-agent').reason,
    'unsupported_schema_version');
  assert.equal(PiSourceEnvelope.decode(JSON.stringify({ ...envelope, confidence: 4 }), 'travel-agent').reason, 'invalid_typed_envelope');
  assert.equal(PiSourceEnvelope.decode(JSON.stringify({ ...envelope, purposes: ['unknown_purpose'] }), 'travel-agent').ok, false);
  assert.equal(PiSourceEnvelope.decode(PiSourceEnvelope.encode(envelope), 'health-agent').ok, false);
  const legacy = PiSourceEnvelope.decode(JSON.stringify({ key: 'event-1', content: '午餐吃了蔬菜', domain: 'eat',
    occurredAt: NOW, sensitive: false }), 'indexed-events');
  assert.equal(legacy.ok, true);
  assert.equal(legacy.envelope.schemaVersion, 0);
  assert.equal(legacy.envelope.subjectRef, 'self');
  assert.equal(PiDataCoreService.validate({ ...input, domain: 'shopping' }, piCreateDomainRegistry()), 'unknown_domain');
  assert.equal(PiDataCoreService.validate({ ...input, eventType: 'travel.trip_unknown' }, piCreateDomainRegistry()),
    'unknown_event_type_or_version');
  assert.equal(PiDataCoreService.validate({ ...input, subjectRef: 'someone' }, piCreateDomainRegistry()), 'invalid_subject');
});

function loopRegistry() { return piCreateDomainRegistry(); }

test('a confirmed meal forms one episodic memory with evidence; repeats are idempotent, edits replace and deletion retracts', async () => {
  const loop = await openLoop();
  try {
    assert.equal(await loop.data.publishRecord(meal('meal-1', ['米饭', '青菜'])), 1);
    await loop.data.publishRecord(meal('meal-1', ['米饭', '青菜']));
    let memories = await loop.memoryService.memories('health');
    assert.equal(memories.length, 1);
    assert.equal(memories[0].memoryType, 'episodic');
    assert.equal(memories[0].contextKey, 'meal:meal-1');
    assert.equal(memories[0].confirmation, 'user_confirmed');
    assert.equal(memories[0].formationMode, 'explicit');
    assert.match(memories[0].content, /米饭、青菜/);
    assert.equal((await loop.db.query('SELECT id FROM pi_sources', [])).length, 1);
    const evidence = await loop.memoryService.evidence(memories[0].memoryId);
    assert.equal(evidence.length, 1);
    assert.equal(evidence[0].available, true);
    assert.equal((await loop.data.getEvidence({ ids: evidence.map(item => item.sourceId) })).items[0].available, true);
    // 健康记忆只在登记的用途内开放：不进入主 Agent 上下文，也不用于个性化推荐。
    assert.equal((await loop.memoryService.query({ purpose: 'manage_memory', domains: ['health'], memoryTypes: [], limit: 20 })).items.length, 1);
    for (const purpose of ['share_with_agent', 'personalize_recommendation']) {
      assert.equal((await loop.memoryService.query({ purpose, domains: ['health'], memoryTypes: [], limit: 20 })).items.length, 0);
    }
    await assert.rejects(loop.memoryService.query({ purpose: '', domains: [], memoryTypes: [], limit: 20 }), /explicit purpose/);
    // 修改餐食：旧来源被撤回，新版本取代旧记忆，不会出现两条互相矛盾的记录。
    await loop.data.publishRecord(meal('meal-1', ['米饭', '青菜', '鸡蛋'], '2026-11-26T05:00:00.000Z', true));
    memories = await loop.memoryService.memories('health');
    assert.equal(memories.length, 1);
    assert.match(memories[0].content, /鸡蛋/);
    assert.deepEqual((await loop.db.query('SELECT status FROM pi_sources ORDER BY rowid', [])).map(row => row.status),
      ['deleted', 'processed']);
    // 删除餐食：关联证据撤回，情景记忆失效。
    await loop.data.retract(PI_NAMESPACE_HEALTH_AGENT, piMealContextKey('meal-1'));
    await loop.data.retract(PI_NAMESPACE_HEALTH_AGENT, piMealContextKey('meal-1'));
    assert.equal((await loop.memoryService.memories('health')).length, 0);
    // 来源撤回后，原记忆不再有任何可用证据。
    const remaining = await loop.memoryService.evidence(memories[0].memoryId);
    assert.ok(remaining.every(item => !item.available));
    assert.ok((await loop.data.getEvidence({ ids: evidence.map(item => item.sourceId) })).items.every(item => !item.available));
  } finally { loop.connection.close(); }
});

test('a confirmed trip forms Goal and State memories with a goal state machine; a single search never does', async () => {
  const loop = await openLoop();
  try {
    await loop.data.publishRecord(trip('trip-1', '成都', '2026-12-20', '2026-12-23'));
    await loop.data.publishRecord(trip('trip-1', '成都', '2026-12-20', '2026-12-23'));
    const memories = await loop.memoryService.memories('travel');
    assert.deepEqual(memories.map(memory => memory.memoryType).sort(), ['goal', 'state']);
    assert.deepEqual(memories.map(memory => memory.formationMode).sort(), ['explicit', 'state_derived']);
    const goals = await loop.goals.goals('travel');
    assert.equal(goals.length, 1);
    assert.equal(goals[0].status, 'confirmed');
    assert.equal(piTripOfGoal(goals[0]).destination, '成都');
    assert.equal((await loop.db.query('SELECT id FROM pi_life_plans', [])).length, 1);
    // 单次搜索只保留为行为事件：不形成 Goal，也不形成记忆。
    await loop.data.publish(travelEvent({ key: 'search-1', eventType: PI_TRAVEL_PLACE_SEARCHED,
      payload: JSON.stringify({ destination: '成都' }), content: '搜索了成都' }));
    assert.equal((await loop.goals.goals('travel')).length, 1);
    assert.equal((await loop.memoryService.memories('travel')).length, 2);
    const events = await loop.data.queryEvents({ domain: 'travel', limit: 10 });
    assert.deepEqual(events.items.map(event => event.eventType).sort(), ['travel.place_searched', 'travel.trip_confirmed']);
    assert.equal(events.items[0].subjectRef, 'self');
    // 覆盖旧行程：先迁移 Goal 状态，再撤回来源，派生的 Goal 与 State 记忆随之失效。
    await loop.data.publishRecord(piTripCancelledRecord('trip-1', '成都', '2026-12-20', '2026-12-23', NOW));
    assert.equal(JSON.parse((await loop.db.query('SELECT snapshot FROM pi_life_plans', []))[0].snapshot).status, 'cancelled');
    await loop.data.retract(PI_NAMESPACE_TRAVEL_AGENT, piTripContextKey('trip-1'));
    assert.equal((await loop.goals.goals('travel')).length, 0);
    assert.equal((await loop.memoryService.memories('travel')).length, 0);
    assert.equal(piTripCancelledKey('trip-1'), 'trip-cancelled:trip-1');
    // 同一行程再次确认会重新建立目标，不会被之前的取消阻断。
    await loop.data.publishRecord(trip('trip-1', '成都', '2026-12-20', '2026-12-23', '2026-11-26T06:00:00.000Z'));
    assert.equal((await loop.goals.goals('travel')).length, 1);
    assert.equal((await loop.goals.goals('travel'))[0].status, 'confirmed');
  } finally { loop.connection.close(); }
});

test('an expressed travel preference forms one explicit memory; a correction replaces it and forgetting keeps it from returning', async () => {
  const loop = await openLoop();
  try {
    await loop.data.publishRecord(piTravelPreferenceRecord('activity_start', '10:00', '以后旅行都十点出门', false, NOW));
    let memories = await loop.memoryService.memories('travel');
    assert.deepEqual(memories.map(memory => [memory.memoryType, memory.predicate, memory.value, memory.confirmation]),
      [['preference', 'travel.preference.activity_start', '10:00', 'user_confirmed']]);
    assert.equal((await loop.memoryService.query({ purpose: 'share_with_agent', domains: ['travel'], memoryTypes: ['preference'], limit: 20 })).items.length, 1);
    // 同一偏好键的新表达带有用户的纠正，旧值不再出现在有效记忆里。
    await loop.data.publishRecord(piTravelPreferenceRecord('activity_start', '09:00', '更正：旅行九点出门', true, NOW));
    memories = await loop.memoryService.memories('travel');
    assert.deepEqual(memories.map(memory => [memory.value, memory.confirmation, memory.content]), [['09:00', 'user_corrected', '更正：旅行九点出门']]);
    const forgotten = memories[0].memoryId;
    await loop.memoryService.forget(forgotten);
    assert.equal((await loop.memoryService.memories('travel')).length, 0);
    // 同一组证据重放不会让被忘记的偏好回来；新的独立表达仍可以重新记住。
    await loop.data.publishRecord(piTravelPreferenceRecord('activity_start', '09:00', '更正：旅行九点出门', true, NOW));
    assert.equal((await loop.memoryService.memories('travel')).length, 0);
    await loop.data.publishRecord(piTravelPreferenceRecord('activity_start', '08:30', '以后八点半出门', false, '2026-11-26T05:00:00.000Z'));
    assert.deepEqual((await loop.memoryService.memories('travel')).map(memory => memory.value), ['08:30']);
    assert.equal(PI_TRAVEL_PREFERENCE_EXPRESSED, 'travel.preference_expressed');
  } finally { loop.connection.close(); }
});

test('events whose subject is another person are recorded with that attribution and never become the user\'s memory', async () => {
  const loop = await openLoop();
  try {
    const input = travelEvent({ key: 'trip:friend', eventType: 'travel.trip_confirmed', subjectRef: 'other', content: '朋友计划去成都',
      payload: JSON.stringify({ tripId: 'friend', destination: '成都', startDate: '2026-12-20', endDate: '2026-12-23' }) });
    const envelope = PiSourceEnvelope.fromEvent(input);
    await loop.memory.upsertEnvelope(input.namespace, envelope);
    const events = await loop.data.queryEvents({ domain: 'travel', limit: 10 });
    assert.equal(events.items.length, 1);
    assert.equal(events.items[0].subjectRef, 'other');
    assert.equal((await loop.memoryService.memories('travel')).length, 0);
    assert.equal((await loop.goals.goals('travel')).length, 0);
  } finally { loop.connection.close(); }
});

test('events journaled while the runtime is closed are replayed once and form the same memory', async () => {
  const loop = await openLoop();
  try {
    const journal = new DataCoreEventJournal(loop.journalStore);
    const record = meal('meal-j', ['面条']);
    assert.equal(PiDataCoreService.journalRecord(journal, record, loop.registry, NOW), 1);
    assert.equal(PiDataCoreService.journalRecord(journal, record, loop.registry, NOW), 1);
    assert.equal(journal.size(), 1);
    assert.equal((await loop.memoryService.memories('health')).length, 0);
    const replay = await loop.data.drain();
    assert.equal(replay.replayed, 1);
    assert.equal(replay.pending, 0);
    assert.equal(journal.size(), 0);
    assert.equal((await loop.memoryService.memories('health')).length, 1);
    assert.equal((await loop.data.drain()).replayed, 0);
    assert.equal(PiDataCoreService.journalRecord(journal, { ...record, attributes: '{"recordId":"x"}' }, loop.registry, NOW), 0);
    assert.equal(journal.size(), 0);
  } finally { loop.connection.close(); }
});

test('inferred health candidates wait for confirmation; a forgotten conclusion is not resurrected by replayed evidence', async () => {
  const loop = await openLoop();
  try {
    const pattern = (key, sampleCount) => ({ namespace: PI_NAMESPACE_HEALTH_AGENT, idempotencyKey: key, domain: 'health',
      eventType: 'health.meal_pattern_observed', subjectRef: 'self', actorRef: 'self', content: '一段时间的饮食模式',
      occurredAt: NOW, recordedAt: NOW, confidence: 0.8, sensitivity: 'sensitive',
      purposes: ['store_evidence', 'create_event', 'derive_memory'], payloadVersion: 1,
      payload: JSON.stringify({ sampleCount, windowEnd: NOW, summary: '午餐多为米饭和蔬菜' }), objectRefs: [] });
    await loop.data.publish(pattern('pattern:small', 2));
    assert.equal((await loop.memoryService.pendingCandidates()).length, 0);
    await loop.data.publish(pattern('pattern:week', 4));
    assert.equal((await loop.memoryService.memories('health')).length, 0);
    const pending = await loop.memoryService.pendingCandidates();
    assert.equal(pending.length, 1);
    assert.equal(pending[0].memoryType, 'behavior_pattern');
    assert.equal(pending[0].evidenceIds.length, 1);
    await loop.memoryService.confirmCandidate(pending[0].candidateId);
    const active = await loop.memoryService.memories('health');
    assert.equal(active.length, 1);
    assert.equal(active[0].memoryType, 'pattern');
    assert.equal(active[0].confirmation, 'user_confirmed');
    assert.equal((await loop.db.query('SELECT type FROM pi_sources WHERE type = ?', ['user_action'])).length, 1);
    // 用户"不再记住"：结论退出在线查询；同一结论再次出现时被 HAR 的拒绝记录挡住。
    await loop.memoryService.forget(active[0].memoryId);
    assert.equal((await loop.memoryService.memories('health')).length, 0);
    await loop.data.publish(pattern('pattern:again', 5));
    assert.equal((await loop.memoryService.memories('health')).length, 0);
    assert.equal((await loop.memoryService.pendingCandidates()).length, 0);
  } finally { loop.connection.close(); }
});

test('profile is a recomputable projection that carries evidence and honors purpose and validity', async () => {
  const loop = await openLoop();
  try {
    await loop.data.publishRecord(trip('trip-p', '杭州', '2026-12-20', '2026-12-22'));
    const profile = await loop.memoryService.profile('travel', 'personalize_recommendation');
    assert.deepEqual(profile.map(attribute => attribute.profileKey).sort(),
      ['goal:travel.trip:trip:trip-p', 'state:travel.trip_status:trip:trip-p']);
    assert.ok(profile.every(attribute => attribute.evidenceMemoryIds.length === 1 && attribute.projectionVersion === '1'));
    assert.equal((await loop.memoryService.profile('health', 'share_with_agent')).length, 0);
    const memories = await loop.memoryService.memories('travel');
    assert.equal(piProjectProfile(memories, 'travel', 'personalize_recommendation', '2030-01-01T00:00:00.000Z').length, 0);
  } finally { loop.connection.close(); }
});

test('legacy index observations and typed domain events share one Memory Service without changing legacy behaviour', async () => {
  const loop = await openLoop();
  try {
    const observation = { key: 'event-1', content: '午餐吃了蔬菜', domain: 'eat', occurredAt: NOW, sensitive: false };
    await loop.memory.reconcile('indexed-events', [observation]);
    await loop.data.publishRecord(meal('meal-legacy', ['米饭']));
    const everything = await loop.memoryService.query({ purpose: 'manage_memory', domains: [], memoryTypes: [], limit: 20 });
    assert.deepEqual(everything.items.map(item => item.domain).sort(), ['eat', 'health']);
    assert.equal(everything.items.find(item => item.domain === 'eat').allowedPurposes.length, 6);
    const agents = await loop.memoryService.query({ purpose: 'share_with_agent', domains: [], memoryTypes: [], limit: 20 });
    assert.deepEqual(agents.items.map(item => item.domain), ['eat']);
    assert.equal((await loop.memory.query([], 20)).items.length, 2);
  } finally { loop.connection.close(); }
});

test('lifecycle policy: explicit statements beat inferences and goal transitions follow the state machine', () => {
  assert.equal(piMemoryTypeOf('profile', 'identity:home.city'), 'identity');
  assert.equal(piMemoryTypeOf('preference', 'preference:health.diet'), 'preference');
  assert.equal(piMemoryTypeOf('goal', 'goal:travel.trip'), 'goal');
  assert.equal(piMemoryTypeOf('behavior_pattern', 'pattern:health.meal_pattern'), 'pattern');
  assert.equal(piMemoryTypeOf('fact', 'state:travel.trip_status'), 'state');
  assert.equal(piMemoryTypeOf('fact', 'episodic:health.meal'), 'episodic');
  assert.equal(piMemoryTypeOf('fact', '["dongnilife-v1","indexed-events","event-1"]'), 'episodic');
  assert.equal(piResolveConflict({ confirmation: 'user_corrected' }, true), 'incoming_wins');
  assert.equal(piResolveConflict({ confirmation: 'user_confirmed' }, true), 'incoming_wins');
  assert.equal(piResolveConflict({ confirmation: 'none' }, true), 'keep_existing');
  assert.equal(piResolveConflict({ confirmation: 'none' }, false), 'needs_confirmation');
  assert.equal(piCanTransition('confirmed', 'in_progress'), true);
  assert.equal(piCanTransition('in_progress', 'completed'), true);
  assert.equal(piCanTransition('cancelled', 'confirmed'), false);
  assert.equal(piCanTransition('completed', 'active'), false);
  assert.equal(piPlanStatusOf('planning'), 'preparing');
});

test('intent detector: one search never forms intent; repeated diverse behaviour around one destination does', () => {
  const policy = { weights: { 'travel.place_searched': 1, 'travel.place_saved': 1.4 }, halfLifeDays: 7, windowDays: 14,
    minEvents: 3, minEventTypes: 2, scale: 10, conflictPenalty: 0.1, conflictTypes: ['travel.trip_cancelled'] };
  const behaviour = (id, eventType, entityKey, occurredAt = NOW, subjectRef = 'self') =>
    ({ eventId: id, eventType, entityKey, occurredAt, confidence: 1, subjectRef });
  assert.equal(piDetectIntent([behaviour('1', PI_TRAVEL_PLACE_SEARCHED, '成都')], policy, NOW).length, 0);
  assert.equal(piDetectIntent([behaviour('1', PI_TRAVEL_PLACE_SEARCHED, '成都'), behaviour('2', PI_TRAVEL_PLACE_SEARCHED, '成都'),
    behaviour('3', PI_TRAVEL_PLACE_SEARCHED, '成都')], policy, NOW).length, 0);
  const diverse = [behaviour('1', PI_TRAVEL_PLACE_SEARCHED, '成都'), behaviour('2', PI_TRAVEL_PLACE_SAVED, '成都'),
    behaviour('3', PI_TRAVEL_PLACE_SEARCHED, '成都', '2026-11-25T04:00:00.000Z')];
  const outcomes = piDetectIntent(diverse, policy, NOW);
  assert.equal(outcomes.length, 1);
  assert.equal(outcomes[0].entityKey, '成都');
  assert.equal(outcomes[0].eventIds.length, 3);
  assert.ok(outcomes[0].score > 0 && outcomes[0].score <= 1);
  assert.equal(piDetectIntent(diverse.map(event => ({ ...event, subjectRef: 'other' })), policy, NOW).length, 0);
  assert.equal(piDetectIntent(diverse.map(event => ({ ...event, occurredAt: '2026-11-01T04:00:00.000Z' })), policy, NOW).length, 0);
  assert.equal(piDetectIntent(diverse.map(event => ({ ...event, eventType: 'travel.unknown' })), policy, NOW).length, 0);
  const conflicted = piDetectIntent([...diverse, behaviour('4', 'travel.trip_cancelled', '成都')], policy, NOW);
  assert.ok(Math.abs(outcomes[0].score - conflicted[0].score - policy.conflictPenalty) < 1e-9);
});

test('five-stage evaluation is deterministic and explains every suppression with a reason code', () => {
  const policy = piDefaultEvaluationPolicy('travel');
  const base = piBaseCandidate('strategy', 'state', 'travel', NOW);
  base.candidateId = 'candidate';
  base.evidenceIds = ['evidence-1'];
  base.expiresAt = '2026-11-27T04:00:00.000Z';
  const env = { now: NOW, domainServiceEnabled: true, purposeAllowed: true, repeated: false };
  const accepted = piEvaluateCandidate(base, policy, env);
  assert.equal(accepted.passed, true);
  assert.equal(accepted.stage, 'utility');
  assert.ok(accepted.scores.utility > 0 && accepted.scores.utility <= 1);
  assert.deepEqual(accepted, piEvaluateCandidate(base, policy, env));
  assert.equal(piEvaluateCandidate({ ...base, evidenceIds: [] }, policy, env).reason, 'insufficient_evidence');
  assert.equal(piEvaluateCandidate(base, policy, { ...env, purposeAllowed: false }).reason, 'purpose_not_authorized');
  assert.equal(piEvaluateCandidate(base, policy, { ...env, domainServiceEnabled: false }).reason, 'domain_service_disabled');
  assert.equal(piEvaluateCandidate({ ...base, sensitivity: 'sensitive', userConfirmed: false }, policy, env).reason,
    'sensitive_not_confirmed');
  assert.equal(piEvaluateCandidate({ ...base, sensitivity: 'sensitive', userConfirmed: true }, policy, env).passed, true);
  assert.equal(piEvaluateCandidate({ ...base, intentScore: 0.1 }, { ...policy, minIntent: 0.5 }, env).reason, 'low_intent');
  assert.equal(piEvaluateCandidate({ ...base, relevance: 0.1 }, { ...policy, minRelevance: 0.5 }, env).reason, 'low_relevance');
  assert.equal(piEvaluateCandidate({ ...base, expiresAt: NOW }, policy, env).reason, 'outside_window');
  assert.equal(piEvaluateCandidate({ ...base, validFrom: '2026-11-27T04:00:00.000Z' }, policy, env).reason, 'outside_window');
  const hour = new Date(NOW).getHours();
  assert.equal(piEvaluateCandidate(base, { ...policy, quietStartHour: hour, quietEndHour: (hour + 1) % 24 }, env).reason,
    'quiet_hours');
  assert.equal(piEvaluateCandidate(base, { ...policy, quietStartHour: (hour + 1) % 24, quietEndHour: (hour + 2) % 24 }, env).passed,
    true);
  const worthless = { need: 0, serviceValue: 0, confidence: 0, timingFit: 0, interruptionCost: 0, repetitionPenalty: 0,
    sensitivityPenalty: 0 };
  assert.equal(piEvaluateCandidate({ ...base, factors: worthless }, policy, env).reason, 'low_utility');
  const repeated = piEvaluateCandidate({ ...base, factors: { ...base.factors, repetitionPenalty: 0.2 } }, policy, { ...env, repeated: true });
  assert.ok(repeated.scores.utility < accepted.scores.utility);
});

test('proactive engine dedupes by key, keeps shadow strategies out of delivery and suppresses disabled domains', async () => {
  const delivered = [];
  const recorded = [];
  let enabled = true;
  const trigger = { kind: 'meal_logged', scenarioId: 'meal', firedAt: NOW, payload: '' };
  const environment = {
    context: async (domain, trigger, now) => ({ trigger, now, domain, events: [], memories: [], goals: [], profile: [] }),
    resolveEvidence: async candidate => candidate.evidenceIds,
    allows: domain => enabled,
    purposeAllowed: () => true,
    isRepeated: async () => false,
    isCoolingDown: async () => false,
    deliver: async inputs => { delivered.push(...inputs.map(input => input.candidate.candidateId)); },
    record: result => recorded.push(result)
  };
  const candidate = (strategyId, suffix, overrides) => {
    const value = piBaseCandidate(strategyId, 'state', 'meal', NOW);
    Object.assign(value, { candidateId: strategyId + ':' + suffix, evidenceIds: ['evidence-' + suffix],
      expiresAt: '2026-11-27T04:00:00.000Z', dedupeKey: 'same-service', topic: 'topic' }, overrides);
    return value;
  };
  const live = { id: 'live.strategy', kind: 'state', domain: 'meal', version: '1', mode: PI_STRATEGY_MODE_LIVE,
    policy: piDefaultEvaluationPolicy('meal'), match: item => item.scenarioId === 'meal',
    evaluate: async context => [candidate('live.strategy', 'weak', { intentScore: 0.2 }), candidate('live.strategy', 'strong', { intentScore: 0.9 })] };
  const shadow = { id: 'shadow.strategy', kind: 'opportunity', domain: 'travel', version: '1', mode: PI_STRATEGY_MODE_SHADOW,
    policy: piDefaultEvaluationPolicy('travel'), match: () => true,
    evaluate: async context => [candidate('shadow.strategy', 'intent', { dedupeKey: 'intent', topic: 'intent' })] };
  const engine = new ProactiveEngine(new PiDomainRegistry(), environment, [live, shadow]);
  const outcome = await engine.onTrigger(trigger, NOW);
  assert.equal(outcome.matched, 2);
  assert.equal(outcome.generated, 3);
  assert.deepEqual(delivered, ['live.strategy:strong']);
  assert.equal(outcome.shadowed, 1);
  assert.equal(outcome.suppressed, 1);
  assert.ok(recorded.some(result => result.reason === PI_REASON_DUPLICATE));
  assert.ok(recorded.some(result => result.reason === PI_REASON_SHADOW && result.shadow === true));
  delivered.length = 0;
  enabled = false;
  const blocked = await engine.onTrigger(trigger, NOW);
  assert.equal(delivered.length, 0);
  assert.equal(blocked.delivered, 0);
  assert.ok(recorded.filter(result => result.reason === 'domain_service_disabled').length >= 2);
});

test('travel strategies read goals and behaviour events from the loop and stay in shadow mode', async () => {
  const loop = await openLoop();
  try {
    await loop.data.publishRecord(trip('trip-s', '成都', '2026-11-27', '2026-11-28'));
    const context = await travelContext(loop);
    const state = loop.registry.strategies().find(strategy => strategy.id === PI_TRAVEL_STRATEGY_STATE);
    assert.equal(state.mode, PI_STRATEGY_MODE_SHADOW);
    const upcoming = await state.evaluate(context);
    assert.equal(upcoming.length, 1);
    assert.match(upcoming[0].title, /成都/);
    assert.deepEqual(upcoming[0].evidenceIds, context.goals[0].evidenceIds);
    assert.equal((await state.evaluate({ ...context, goals: [] })).length, 0);
    for (let index = 0; index < 3; index++) {
      await loop.data.publish(travelEvent({ key: 'search-' + index, eventType: index % 2 ? PI_TRAVEL_PLACE_SAVED : PI_TRAVEL_PLACE_SEARCHED,
        payload: JSON.stringify({ destination: '大理' }), content: '关注大理' }));
    }
    const opportunity = loop.registry.strategies().find(strategy => strategy.id === PI_TRAVEL_STRATEGY_OPPORTUNITY);
    const intents = await opportunity.evaluate(await travelContext(loop));
    assert.equal(intents.length, 1);
    assert.equal(intents[0].strategyKind, 'opportunity');
    assert.equal(intents[0].subjectKey, '大理');
    assert.ok(intents[0].intentScore >= opportunity.policy.minIntent);
    assert.equal(intents[0].evidenceIds.length, 3);
    // 意图候选只是建议：没有形成任何 Goal 或记忆。
    assert.equal((await loop.goals.goals('travel')).length, 1);
    assert.equal((await loop.memoryService.memories('travel')).length, 2);
  } finally { loop.connection.close(); }
});

test('scenario ranking signals are deterministic: slot fit, trip proximity, pickup freshness and evidence count', () => {
  const localDate = offset => { const date = new Date(Date.parse(NOW) + offset * 24 * 60 * 60 * 1000);
    return [date.getFullYear(), String(date.getMonth() + 1).padStart(2, '0'), String(date.getDate()).padStart(2, '0')].join('-'); };
  const input = (scenarioId, candidateId, overrides) => ({ scenarioId, candidateId, evidenceCount: 1, timeSlot: 'non-meal',
    signals: [], ...overrides });
  const mealAtSlot = piScenarioSignals(input('meal', 'meal-log-this-meal-2026-11-26-lunch', { timeSlot: 'lunch' }), NOW);
  const mealOffSlot = piScenarioSignals(input('meal', 'meal-log-this-meal-2026-11-26-lunch'), NOW);
  assert.equal(mealAtSlot.timingFit, 1);
  assert.equal(mealOffSlot.timingFit, 0.6);
  assert.equal(mealAtSlot.urgency, 0.8);
  assert.equal(piScenarioSignals(input('meal', 'meal-record-meal-2026-11-26-lunch', { evidenceCount: 2 }), NOW).serviceValue, 0.9);
  const signals = [{ id: 'trip-1', kind: 'trip', time: localDate(0) + '~' + localDate(2), detectedAt: NOW },
    { id: 'express-1', kind: 'express', time: '', detectedAt: NOW },
    { id: 'express-old', kind: 'express', time: '', detectedAt: '2026-11-24T16:00:00.000Z' }];
  const departingToday = piScenarioSignals(input('trip', 'trip-pre-trip-1', { signals }), NOW);
  const departingLater = piScenarioSignals(input('trip', 'trip-pre-trip-1', { signals: [{ ...signals[0],
    time: localDate(4) + '~' + localDate(6) }] }), NOW);
  assert.equal(departingToday.urgency, 1);
  assert.equal(departingLater.urgency, 0.6);
  assert.equal(piScenarioSignals(input('trip', 'trip-in-trip-1', { signals }), NOW).urgency, 1);
  assert.equal(piScenarioSignals(input('express', 'express-express-1', { signals }), NOW).urgency, 1);
  assert.equal(piScenarioSignals(input('express', 'express-express-old', { signals }), NOW).urgency, 0.6);
  assert.equal(piScenarioSignals(input('meal', 'meal-x', { evidenceCount: 1 }), NOW).relevance, 0.8);
  assert.equal(piScenarioSignals(input('meal', 'meal-x', { evidenceCount: 3 }), NOW).relevance, 1);
  assert.equal(piScenarioSignals(input('meal', 'meal-x', { evidenceCount: 1 }), NOW).relevance, mealOffSlot.relevance);
  assert.equal(piEvaluateCandidate({ ...piBaseCandidate('s', 'state', 'meal', NOW), evidenceIds: ['e'],
    expiresAt: '2026-11-27T04:00:00.000Z' }, piDefaultEvaluationPolicy('meal'),
  { now: NOW, domainServiceEnabled: true, purposeAllowed: true, repeated: false, coolingDown: true }).reason, 'cooling_down');
});

test('dismissing one card cools down its topic: siblings hide, the topic stops delivering, undo restores it', async () => {
  const loop = await openLoop();
  try {
    const { db, connection, current, guarded } = loop;
    let time = NOW;
    const rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => time);
    const sourceId = await loop.memory.upsertEvidence('scenario-meal', { key: 'meal-1', content: '吃了米饭', domain: 'eat',
      occurredAt: NOW, sensitive: false, evidenceOnly: true });
    const base = { scenarioId: 'meal', domain: 'eat', title: '记一餐', desc: '', reason: '', evidenceIds: [sourceId],
      expiresAt: '2026-11-27T04:00:00.000Z', topic: 'meal:log-this-meal' };
    await rec.evaluate('meal', [{ ...base, key: 'lunch', title: '午餐吃了什么？' }, { ...base, key: 'lunch-veg', title: '记得吃点蔬菜' }]);
    const cards = rec.items();
    assert.equal(cards.length, 2);
    assert.deepEqual(await rec.coolingTopics(time), []);
    await rec.feedback(cards[0].id, 'dismissed');
    assert.equal(rec.items().length, 0, 'the sibling card of the same topic is hidden immediately');
    assert.deepEqual(await rec.coolingTopics(time), ['meal:log-this-meal']);
    await rec.evaluate('meal', [{ ...base, key: 'dinner', title: '晚餐吃了什么？' }]);
    assert.equal(rec.items().length, 0, 'the topic does not deliver again while cooling down');
    time = '2026-11-27T05:00:00.000Z';
    assert.deepEqual(await rec.coolingTopics(time), [], 'the cooldown expires after one day');
    await rec.feedback(cards[0].id, 'undo');
    assert.deepEqual(await rec.coolingTopics(time), []);
    await rec.evaluate('meal', [{ ...base, key: 'dinner', title: '晚餐吃了什么？', expiresAt: '2026-11-28T05:00:00.000Z' }]);
    assert.equal(rec.items().length, 1, 'the topic delivers again once the cooldown has ended or was undone');
  } finally { loop.connection.close(); }
});

test('decision audit stores reason codes, scores and evidence counts only', async () => {
  const { db, connection } = sqlite();
  try {
    const current = new IntelligenceSession(() => Date.parse(NOW));
    current.establish(identity);
    const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
    const log = await PiDecisionLog.open(guarded, identity.subjectId, crypto.nextId, () => NOW);
    const candidate = piBaseCandidate('travel.state.trip_upcoming', 'state', 'travel', NOW);
    candidate.candidateId = 'private-title-must-not-leak';
    candidate.title = '出发去成都';
    candidate.evidenceIds = ['e1', 'e2'];
    const result = { candidate, stage: 'shadow', reason: 'shadow', passed: false, utility: 0.5, shadow: true,
      scores: { relevance: 0.9, utility: 0.5, confidence: 1, urgency: 0.8, timing: 1, interruptionCost: 0.1 } };
    await log.record(result, false);
    const records = await log.recent(10);
    assert.equal(records.length, 1);
    assert.equal(records[0].reason, 'shadow');
    assert.equal(records[0].strategyKind, 'state');
    assert.equal(records[0].evidenceCount, 2);
    assert.equal(records[0].urgency, 0.8);
    const stored = (await db.query('SELECT document FROM dongni_pi_decisions', []))[0].document;
    assert.ok(!stored.includes(candidate.title) && !stored.includes(candidate.candidateId), 'no raw text is stored');
  } finally { connection.close(); }
});
test('a rule scenario becomes a real card through the scenario bridge, the engine and the delivery gateway', async () => {
  const loop = await openLoop();
  try {
    const recs = await IntelligenceRecommendations.open(loop.guarded, loop.current, crypto, () => NOW);
    // 与首页适配器一致：场景快照里的餐食先登记为证据，再由证据引用解析为来源 ID。
    const mealSource = await loop.memory.upsertEvidence('scenario-meal', { key: 'meal-m1', content: '吃了沙拉', domain: 'eat',
      occurredAt: NOW, sensitive: false, evidenceOnly: true });
    const snapshot = { scenarioId: 'meal', now: NOW, timeSlot: 'lunch', businessDate: '2026-11-26', profileLines: [], meals: [],
      eatEvents: [], signals: [], locationLabel: '', contextHash: 'context' };
    const scenario = { id: 'meal', match: trigger => trigger.scenarioId === 'meal' ? trigger : null,
      assemble: async () => snapshot,
      ruleCandidates: () => [{ id: 'meal-log-this-meal-2026-11-26-lunch', scenarioId: 'meal', title: '午餐吃了什么？',
        desc: '记一下这餐，我帮你留意营养搭配。', reason: '午餐未记录', topic: 'log-this-meal',
        evidence: [{ ref: 'meal-m1', label: '午餐：沙拉' }], category: 'life', generatedBy: 'rule-template',
        actions: [{ kind: 'record_meal_photo', label: '拍照 / 相册' }] }],
      expiresAt: () => '2026-11-26T06:00:00.000Z', llmPrompt: () => null };
    const bridge = new PiScenarioStrategy(scenario, () => ({}), 'eat');
    const sources = new Map([['meal-m1', mealSource]]);
    const environment = {
      context: async (domain, trigger, now) => ({ trigger, now, domain, events: [], memories: [], goals: [], profile: [] }),
      resolveEvidence: async candidate => { const ids = []; for (const ref of candidate.evidenceRefs) {
        if (sources.has(ref) && !ids.includes(sources.get(ref))) ids.push(sources.get(ref)); } return ids; },
      allows: () => true, purposeAllowed: () => true, isRepeated: async () => false,
      isCoolingDown: async topic => (await recs.coolingTopics(NOW)).includes(topic),
      deliver: async inputs => { await recs.evaluate('meal', inputs.map(piProposalOf)); }, record: () => {} };
    const engine = new ProactiveEngine(new PiDomainRegistry(), environment, [bridge]);
    const trigger = { kind: 'meal_logged', scenarioId: 'meal', firedAt: NOW, payload: '' };
    const outcome = await engine.onTrigger(trigger, NOW);
    assert.equal(outcome.matched, 1);
    assert.equal(outcome.generated, 1);
    assert.equal(outcome.delivered, 1);
    const items = recs.items();
    assert.equal(items.length, 1);
    const card = items[0].proposal;
    assert.equal(card.key, 'meal-log-this-meal-2026-11-26-lunch');
    assert.equal(card.title, '午餐吃了什么？');
    assert.equal(card.scenarioId, 'meal');
    assert.equal(card.domain, 'eat');
    assert.deepEqual(card.evidenceIds, [mealSource]);
    assert.deepEqual(card.evidenceLabels, ['午餐：沙拉']);
    assert.equal(card.topic, 'meal:log-this-meal');
    assert.deepEqual(card.actions.map(action => action.kind), ['record_meal_photo']);
    const actualScores = [card.scores.relevance, card.scores.utility, card.scores.urgency, card.scores.timing];
    [0.8, 0.7, 0.8, 1].forEach((expected, index) => assert.ok(Math.abs(actualScores[index] - expected) < 1e-9, 'score ' + index + ' is ' + actualScores[index]));
    // 不感兴趣之后，同一话题在冷却期内不再投递。
    await recs.feedback(items[0].id, 'dismissed');
    assert.equal(recs.items().length, 0);
    const again = await engine.onTrigger(trigger, NOW);
    assert.equal(again.delivered, 0);
    assert.equal(again.suppressed, 1);
    assert.equal(recs.items().length, 0);
  } finally { loop.connection.close(); }
});