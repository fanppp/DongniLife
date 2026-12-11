import test from 'node:test';
import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { createHmac, createHash, randomUUID } from 'node:crypto';
import { IntelligenceSession, GuardedIntelligenceDatabase } from '../entry/src/main/ets/intelligence/IntelligenceSession.ets';
import { IntelligenceMemory } from '../entry/src/main/ets/intelligence/IntelligenceMemory.ets';
import { PiMemoryFormation } from '../entry/src/main/ets/intelligence/memorycore/PiMemoryFormation.ets';
import { PiDomainRegistry } from '../entry/src/main/ets/intelligence/domains/PiDomainAdapter.ets';
import { IntelligenceRecommendations } from '../entry/src/main/ets/intelligence/IntelligenceRecommendations.ets';
import { IntelligenceEventPump } from '../entry/src/main/ets/intelligence/IntelligenceEventPump.ets';
import { IntelligenceDataOwnership } from '../entry/src/main/ets/intelligence/IntelligenceDataOwnership.ets';
import { indexedIntelligenceObservations } from '../entry/src/main/ets/intelligence/IntelligenceObservationMapper.ets';
import { HarmonySqlDatabase } from '../entry/src/main/ets/intelligence/HarmonySqlDatabase.ts';

// 既有用例只覆盖旧观察格式：使用空领域注册表，行为与重构前逐项一致。领域闭环见 test_personal_intelligence_loop.mjs。
// 网关现在要求显式提供抽取规则（Memory Core 的 PiMemoryFormation）。
const openMemory = (db, session, crypto, clock) =>
  IntelligenceMemory.open(db, session, crypto, clock, new PiMemoryFormation(new PiDomainRegistry()));
const now = '2026-11-26T04:00:00.000Z';
function identity(subjectId = 'verified-subject-a') {
  return { subjectId, subjectGroupId: 'dongni-subject-group', keyVersion: 1,
    sessionRevision: 'login-revision', expiresAt: '2026-12-26T04:00:00.000Z' };
}
function session(subject = 'verified-subject-a') {
  const value = new IntelligenceSession(() => Date.parse(now));
  value.establish(identity(subject));
  return value;
}
function sqlite() {
  const connection = new DatabaseSync(':memory:');
  const db = {
    async execute(sql, params) { return Number(connection.prepare(sql).run(...params).changes); },
    async query(sql, params) { return connection.prepare(sql).all(...params); },
    async transaction(work) {
      connection.exec('BEGIN IMMEDIATE');
      try { const result = await work(db); connection.exec('COMMIT'); return result; }
      catch (error) { connection.exec('ROLLBACK'); throw error; }
    }
  };
  return { db, connection };
}
const crypto = {
  nextId: () => randomUUID(),
  hash: value => createHash('sha256').update(value).digest('hex'),
  fingerprint: { digest: async (user, value) => createHmac('sha256', 'test-key').update(JSON.stringify([user, value])).digest('hex') }
};
const observation = (content = '午餐吃了蔬菜') => ({ key: 'event-1', content, domain: 'eat', occurredAt: now, sensitive: false });
test('real core Memory import is idempotent, updates retract old facts, deletions retract all evidence', async () => {
  const { db, connection } = sqlite(); const current = session();
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => now);
  await memory.reconcile('events', [observation()]);
  await memory.reconcile('events', [observation()]);
  assert.equal((await memory.query([], 20)).items.length, 1);
  assert.equal((await db.query('SELECT * FROM pi_sources', [])).length, 1);
  await memory.reconcile('events', [observation('午餐改为沙拉')]);
  assert.deepEqual((await memory.query([], 20)).items.map(x => x.content), ['午餐改为沙拉']);
  await memory.reconcile('events', []);
  assert.equal((await memory.query([], 20)).items.length, 0);
  assert.equal((await db.query('SELECT * FROM pi_outbox', [])).length > 0, true);
  connection.close();
});

test('current proposal expiry hides an old card and prevents stale feedback', async () => {
  const { db, connection } = sqlite(); const current = session();
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => now);
  const source = await memory.ingest('events', observation());
  const rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => now);
  const proposal = { key: 'expiry', scenarioId: 'express', domain: 'live', title: 'test', desc: '', reason: '', evidenceIds: [source], expiresAt: '2026-11-27T04:00:00.000Z' };
  await rec.evaluate('express', [proposal]); const id = rec.items()[0].id;
  await rec.evaluate('express', [{ ...proposal, expiresAt: '2026-11-26T03:59:00.000Z' }]);
  assert.equal(rec.items().length, 0);
  await assert.rejects(rec.feedback(id, 'completed'));
  connection.close();
});

test('renewing an expired proposal displays only its new delivery and rejects feedback on the old card', async () => {
  const { db, connection } = sqlite(); const current = session(); let clock = now;
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => clock);
  const source = await memory.ingest('events', observation());
  const rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => clock);
  const proposal = { key: 'renew', scenarioId: 'express', domain: 'live', title: 'test', desc: '', reason: '', evidenceIds: [source], expiresAt: '2026-11-26T04:01:00.000Z' };
  await rec.evaluate('express', [proposal]); const oldId = rec.items()[0].id;
  clock = '2026-11-26T04:02:00.000Z';
  await rec.evaluate('express', [{ ...proposal, expiresAt: '2026-11-27T04:00:00.000Z' }]);
  assert.equal(rec.items().length, 1); assert.notEqual(rec.items()[0].id, oldId);
  await assert.rejects(rec.feedback(oldId, 'completed'));
  connection.close();
});

test('repeated disinterest also hides already delivered cards, while unrelated scenarios stay visible', async () => {
  const { db, connection } = sqlite(); const current = session();
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => now);
  const source = await memory.ingest('events', observation());
  let rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => now);
  const base = { scenarioId: 'express', domain: 'live', title: 'test', desc: '', reason: '', evidenceIds: [source], expiresAt: '2026-11-27T04:00:00.000Z' };
  await rec.evaluate('express', ['a', 'b', 'c'].map(key => ({ ...base, key })));
  const ids = rec.items().map(card => card.id);
  await rec.feedback(ids[0], 'dismissed'); await rec.feedback(ids[1], 'dismissed');
  assert.equal(rec.items().length, 0);
  rec.dispose(); rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => now);
  assert.equal(rec.items().length, 0);
  await rec.evaluate('meal', [{ ...base, scenarioId: 'meal', key: 'food' }]);
  assert.deepEqual(rec.items().map(card => card.proposal.scenarioId), ['meal']);
  await rec.feedback(ids[0], 'undo');
  assert.equal(rec.items().filter(card => card.proposal.scenarioId === 'express').length, 2);
  connection.close();
});
test('no identity, expiry, reserved IDs and logout deny access', () => {
  let time = Date.parse(now);
  const value = new IntelligenceSession(() => time);
  assert.throws(() => value.require(), /身份/);
  assert.throws(() => value.establish(identity('local-user')));
  value.establish(identity());
  assert.equal(value.require().subjectId, 'verified-subject-a');
  time = Date.parse('2027-01-01T00:00:00.000Z');
  assert.throws(() => value.require(), /身份/);
  time = Date.parse(now);
  value.establish(identity());
  value.invalidate();
  assert.throws(() => value.require(), /身份/);
});
test('real core evaluates, delivers, persists feedback, suppresses rejection and clears cards on logout', async () => {
  const { db, connection } = sqlite(); const current = session();
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => now);
  const sourceId = await memory.ingest('scenario:meal', observation());
  const recommendations = await IntelligenceRecommendations.open(guarded, current, crypto, () => now);
  const proposal = { key: 'eat-vegetables', scenarioId: 'meal', domain: 'eat', title: '晚餐搭配蔬菜',
    desc: '根据午餐记录', reason: '均衡搭配', evidenceIds: [sourceId], expiresAt: '2026-11-27T04:00:00.000Z' };
  await recommendations.evaluate('meal', [proposal]);
  const cards = recommendations.items(); assert.equal(cards.length, 1);
  assert.equal(JSON.parse((await db.query('SELECT snapshot FROM pi_recommendations', []))[0].snapshot).status, 'delivered');
  await recommendations.feedback(cards[0].id, 'dismissed');
  await recommendations.feedback(cards[0].id, 'dismissed'); // same request is idempotent
  assert.equal((await db.query('SELECT * FROM pi_feedback', [])).length, 1);
  await recommendations.evaluate('meal', [proposal]);
  assert.equal(recommendations.items().length, 0);
  await assert.rejects(recommendations.feedback('foreign-id', 'completed'));
  assert.ok((await db.query('SELECT * FROM pi_recommendation_audits', [])).length > 0);
  current.invalidate(); assert.deepEqual(recommendations.items(), []);
  await assert.rejects(recommendations.evaluate('meal', [proposal]), /身份/);
  connection.close();
});
test('logout or subject change inside a transaction rolls back, including previously captured services', async () => {
  const { db, connection } = sqlite();
  const current = session();
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  await guarded.execute('CREATE TABLE example (id TEXT)', []);
  await assert.rejects(guarded.transaction(async tx => {
    await tx.execute('INSERT INTO example VALUES (?)', ['private']);
    current.establish(identity('verified-subject-b'));
  }), /身份/);
  assert.equal((await db.query('SELECT * FROM example', [])).length, 0);
  await assert.rejects(guarded.query('SELECT * FROM example', []), /身份/);
  connection.close();
});
test('outbox consumes Memory events once and drains recommendation reevaluation commands', async () => {
  const { db, connection } = sqlite(); const current = session();
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => now);
  const recommendations = await IntelligenceRecommendations.open(guarded, current, crypto, () => now);
  const pump = await IntelligenceEventPump.open(guarded, current, crypto, await recommendations.coreService(), () => now);
  await memory.reconcile('events', [observation()]);
  const first = await pump.flush(); assert.ok(first.published > 0); assert.ok(first.completed > 0);
  const second = await pump.flush(); assert.equal(second.published, 0); assert.equal(second.completed, 0);
  connection.close();
});
test('source removal and restoration, and reverting an edit, create active facts again', async () => {
  const { db, connection } = sqlite(); const current = session();
  const memory = await openMemory(new GuardedIntelligenceDatabase(db, current, current.capture()), current, crypto, () => now);
  await memory.reconcile('events', [observation()]);
  await memory.reconcile('events', [observation('changed')]);
  await memory.reconcile('events', [observation()]);
  assert.equal((await memory.query([], 10)).items.length, 1);
  await memory.reconcile('events', []); await memory.reconcile('events', [observation()]);
  assert.equal((await memory.query([], 10)).items.length, 1);
  connection.close();
});
test('feedback retry after clock changes is idempotent; completed items never return', async () => {
  const { db, connection } = sqlite(); const current = session(); let time = now;
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => time);
  const id = await memory.ingest('events', observation());
  const rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => time);
  const proposal = { key: 'package-1', scenarioId: 'express', domain: 'live', title: '取件', desc: '', reason: '', evidenceIds: [id], expiresAt: '2026-11-27T04:00:00.000Z' };
  await rec.evaluate('express', [proposal]); const card = rec.items()[0];
  time = '2026-11-26T05:00:00.000Z'; await rec.feedback(card.id, 'useful');
  time = '2026-11-26T06:00:00.000Z'; await rec.feedback(card.id, 'useful');
  await rec.feedback(card.id, 'completed'); await rec.feedback(card.id, 'useful');
  assert.equal(rec.items().length, 0);
  await rec.evaluate('express', [proposal]); assert.equal(rec.items().length, 0);
  assert.equal((await db.query('SELECT * FROM pi_feedback', [])).length, 2);
  connection.close();
});
test('legacy data ownership persists and cannot transfer on account switch', () => {
  let persisted = '';
  const policy = new IntelligenceDataOwnership(() => persisted, value => { persisted = value; });
  policy.claim('group-a:subject-a'); policy.claim('group-a:subject-a');
  const restarted = new IntelligenceDataOwnership(() => persisted, value => { persisted = value; });
  assert.throws(() => restarted.claim('group-a:subject-b'), /归属/);
  assert.throws(() => restarted.claim('group-b:subject-a'), /归属/);
  assert.equal(persisted, 'group-a:subject-a');
});
test('two subjects cannot read Memory, recommendations, feedback, audits or outbox through each other runtime', async () => {
  const { db, connection } = sqlite(); const a = session(); const b = session('verified-subject-b');
  const guardedA = new GuardedIntelligenceDatabase(db, a, a.capture());
  const guardedB = new GuardedIntelligenceDatabase(db, b, b.capture());
  const memoryA = await openMemory(guardedA, a, crypto, () => now);
  const memoryB = await openMemory(guardedB, b, crypto, () => now);
  const sourceA = await memoryA.ingest('events', observation('a-private'));
  await memoryB.ingest('events', observation('b-private'));
  assert.deepEqual((await memoryA.query([], 10)).items.map(item => item.content), ['a-private']);
  assert.deepEqual((await memoryB.query([], 10)).items.map(item => item.content), ['b-private']);
  const recA = await IntelligenceRecommendations.open(guardedA, a, crypto, () => now);
  const recB = await IntelligenceRecommendations.open(guardedB, b, crypto, () => now);
  const proposal = { key: 'same-item', scenarioId: 'meal', domain: 'eat', title: 'private', desc: '', reason: '', evidenceIds: [sourceA], expiresAt: '2026-11-27T04:00:00.000Z' };
  await recA.evaluate('meal', [proposal]); const id = recA.items()[0].id;
  await recB.evaluate('meal', [proposal]); assert.equal(recB.items().length, 0);
  await assert.rejects(recB.feedback(id, 'dismissed'));
  const coreB = await recB.coreService();
  await assert.rejects(coreB.submitFeedback({ schemaVersion: 1, userId: a.require().subjectId, recommendationId: id, requestId: 'bad', type: 'rejected', occurredAt: now }), /身份/);
  await assert.rejects(memoryB.query([], 10, JSON.stringify({ scope: 'a', lastId: '' })));
  b.invalidate();
  await assert.rejects(coreB.evaluate({ schemaVersion: 1, userId: 'verified-subject-b', now }), /身份/);
  // Stored rows remain owned; failure must not mutate the other subject's feedback.
  assert.equal((await db.query('SELECT * FROM pi_feedback', [])).length, 0);
  assert.ok((await db.query('SELECT * FROM pi_recommendation_audits WHERE user_id = ?', [a.require().subjectId])).length > 0);
  assert.ok((await db.query('SELECT * FROM pi_outbox WHERE user_id = ?', [a.require().subjectId])).length > 0);
  connection.close();
});
test('withdrawn or replaced proposals cannot leave stale cards or accept stale feedback', async () => {
  const { db, connection } = sqlite(); const current = session();
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => now);
  const source = await memory.ingest('events', observation());
  const rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => now);
  const proposal = { key: 'same-logical-item', scenarioId: 'meal', domain: 'eat', title: 'old', desc: '', reason: '', evidenceIds: [source], expiresAt: '2026-11-27T04:00:00.000Z' };
  await rec.evaluate('meal', [proposal]); const old = rec.items()[0].id;
  await rec.evaluate('meal', []); assert.equal(rec.items().length, 0);
  await assert.rejects(rec.feedback(old, 'completed'));
  await rec.evaluate('meal', [{ ...proposal, title: 'new' }]);
  assert.deepEqual(rec.items().map(x => x.proposal.title), ['new']);
  assert.notEqual(rec.items()[0].id, old);
  connection.close();
});
test('bounded recommendation inputs never delete long-term Memory or bypass canonical event ownership', async () => {
  const { db, connection } = sqlite(); const current = session();
  const memory = await openMemory(new GuardedIntelligenceDatabase(db, current, current.capture()), current, crypto, () => now);
  await memory.reconcile('indexed-events', [observation()]);
  const canonical = await memory.sourceFor('indexed-events', 'event-1'); assert.ok(canonical);
  await memory.upsertEvidence('meal-context', { ...observation(), key: 'meal-1', evidenceOnly: true });
  await memory.upsertEvidence('meal-context', { ...observation(), key: 'meal-2', evidenceOnly: true });
  assert.equal((await memory.query([], 20)).items.length, 1);
  await memory.reconcile('indexed-events', []);
  assert.equal(await memory.sourceFor('indexed-events', 'event-1'), undefined);
  assert.equal((await memory.query([], 20)).items.length, 0);
  const base = { event_id: 'person-event', normalized_fact: '朋友的午餐', summary: '', event_date: '2026-11-26', domains: ['eat'] };
  assert.equal(indexedIntelligenceObservations([{ ...base, chat_attribution: { user_involved: true, subject: 'other' } }]).length, 0);
  assert.equal(indexedIntelligenceObservations([{ ...base, chat_attribution: { user_involved: false, subject: 'unknown' } }]).length, 0);
  assert.equal(indexedIntelligenceObservations([{ ...base, chat_attribution: { user_involved: true, subject: 'self' } }]).length, 1);
  connection.close();
});
test('simultaneous authoritative syncs are serialized before reading import baselines', async () => {
  const { db, connection } = sqlite(); const current = session();
  const memory = await openMemory(new GuardedIntelligenceDatabase(db, current, current.capture()), current, crypto, () => now);
  await Promise.all([memory.reconcile('indexed-events', [observation('first')]), memory.reconcile('indexed-events', [observation('latest')])]);
  assert.deepEqual((await memory.query([], 20)).items.map(item => item.content), ['latest']);
  connection.close();
});
test('Harmony SQL adapter serializes transactions, returns changes(), and rolls back failed work', async () => {
  const connection = new DatabaseSync(':memory:');
  const database = new HarmonySqlDatabase({ async begin() {
    connection.exec('BEGIN IMMEDIATE');
    return {
      async execute(sql, params) { connection.prepare(sql).run(...params); },
      async query(sql, params) { return connection.prepare(sql).all(...params); },
      async commit() { connection.exec('COMMIT'); },
      async rollback() { connection.exec('ROLLBACK'); }
    };
  } });
  await database.execute('CREATE TABLE native_test (id TEXT PRIMARY KEY)', []);
  const order = [];
  await Promise.all([database.transaction(async tx => { order.push('first'); await Promise.resolve(); assert.equal(await tx.execute('INSERT INTO native_test VALUES (?)', ['a']), 1); }),
    database.transaction(async tx => { order.push('second'); assert.equal(await tx.execute('UPDATE native_test SET id = ? WHERE id = ?', ['b', 'missing']), 0); })]);
  assert.deepEqual(order, ['first', 'second']);
  await assert.rejects(database.transaction(async tx => { await tx.execute('INSERT INTO native_test VALUES (?)', ['rollback']); throw new Error('cancelled'); }), /cancelled/);
  assert.deepEqual((await database.query('SELECT id FROM native_test', [])).map(row => row.id), ['a']);
  await database.settle(); connection.close();
});
test('Memory continuation cursors retain query time across real clock ticks and stay user scoped', async () => {
  const { db, connection } = sqlite(); const current = session(); let time = now;
  const memory = await openMemory(new GuardedIntelligenceDatabase(db, current, current.capture()), current, crypto, () => time);
  await memory.reconcile('indexed-events', [observation('one'), { ...observation('two'), key: 'event-2' }]);
  const first = await memory.query([], 1); assert.ok(first.nextCursor);
  time = '2026-11-26T04:00:01.000Z';
  const second = await memory.query([], 1, first.nextCursor);
  assert.equal(second.items.length, 1); assert.notEqual(first.items[0].id, second.items[0].id);
  await assert.rejects(memory.query(['live'], 1, first.nextCursor));
  connection.close();
});
test('feedback can change useful to dismissed; history and undo survive restart without erasing core feedback', async () => {
  const { db, connection } = sqlite(); const current = session();
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => now);
  const source = await memory.ingest('events', observation());
  let rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => now);
  const proposal = { key: 'reversible', scenarioId: 'meal', domain: 'eat', title: '补充蔬菜', desc: '', reason: '', evidenceIds: [source], expiresAt: '2026-11-27T04:00:00.000Z' };
  await rec.evaluate('meal', [proposal]); const id = rec.items()[0].id;
  await rec.feedback(id, 'useful'); await rec.feedback(id, 'dismissed');
  assert.equal(rec.items().length, 0); assert.equal(rec.historyItems()[0].state, 'dismissed');
  rec.dispose(); rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => now);
  await rec.feedback(id, 'undo'); assert.equal(rec.items()[0].state, '');
  await rec.feedback(id, 'completed'); assert.equal(rec.historyItems()[0].state, 'completed');
  await rec.feedback(id, 'undo'); await rec.feedback(id, 'completed');
  assert.equal(rec.items().length, 0);
  assert.ok((await db.query('SELECT * FROM pi_feedback', [])).length >= 6);
  connection.close();
});
test('undo never resurrects expired or deleted evidence; feedback history remains available', async () => {
  const { db, connection } = sqlite(); const current = session(); let clock = now;
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => clock);
  const source = await memory.ingest('events', observation());
  const rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => clock);
  const proposal = { key: 'expired-undo', scenarioId: 'meal', domain: 'eat', title: 'test', desc: '', reason: '', evidenceIds: [source], expiresAt: '2026-11-27T04:00:00.000Z' };
  await rec.evaluate('meal', [proposal]); const id = rec.items()[0].id;
  await rec.feedback(id, 'completed'); clock = '2026-11-28T04:00:00.000Z';
  assert.equal(rec.historyItems().length, 1); await rec.feedback(id, 'undo'); assert.equal(rec.items().length, 0);
  connection.close();
});
test('ordinary time refresh does not invalidate a displayed feedback target', async () => {
  const { db, connection } = sqlite(); const current = session();
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => now);
  const source = await memory.ingest('events', observation());
  const rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => now);
  const proposal = { key: 'stable', scenarioId: 'express', domain: 'live', title: 'test', desc: '', reason: '', evidenceIds: [source], expiresAt: '2026-11-27T04:00:00.000Z' };
  await rec.evaluate('express', [proposal]); const id = rec.items()[0].id;
  await rec.evaluate('express', [{ ...proposal, expiresAt: '2026-11-27T05:00:00.000Z' }]);
  assert.equal(rec.items()[0].id, id); await rec.feedback(id, 'dismissed'); assert.equal(rec.items().length, 0);
  connection.close();
});
test('undoing a rejection removes it from future category suppression without deleting original feedback', async () => {
  const { db, connection } = sqlite(); const current = session();
  const guarded = new GuardedIntelligenceDatabase(db, current, current.capture());
  const memory = await openMemory(guarded, current, crypto, () => now);
  const source = await memory.ingest('events', observation());
  const rec = await IntelligenceRecommendations.open(guarded, current, crypto, () => now);
  const base = { scenarioId: 'meal', domain: 'eat', title: 'test', desc: '', reason: '', evidenceIds: [source], expiresAt: '2026-11-27T04:00:00.000Z' };
  await rec.evaluate('meal', [{ ...base, key: 'a' }, { ...base, key: 'b' }]);
  const ids = rec.items().map(card => card.id);
  await rec.feedback(ids[0], 'dismissed'); await rec.feedback(ids[1], 'dismissed');
  await rec.evaluate('meal', [{ ...base, key: 'c' }]); assert.equal(rec.items().length, 0);
  await rec.feedback(ids[0], 'undo');
  await rec.evaluate('meal', [{ ...base, key: 'c' }]); assert.equal(rec.items().length, 1);
  const count = (await db.query('SELECT * FROM pi_feedback', [])).length; assert.equal(count, 3);
  connection.close();
});
