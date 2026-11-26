import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

async function load(path, imports = '') {
  const url = new URL('../entry/src/main/ets/' + path, import.meta.url);
  const source = (await readFile(url, 'utf8')).replace(/^import[^;]+;\s*/gm, '');
  return import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(imports + source)).toString('base64'));
}

const request = { title: '可能重复记录', matches: [] };
const broker = async () => new (await load('services/records/DuplicateRecordConfirmation.ts')).DuplicateRecordConfirmation();

test('a confirmation can only be continued by the host presenting it', async () => {
  const queue = await broker();
  assert.equal(await queue.request(request), false);
  let decide;
  let closed = 0;
  const stop = queue.subscribe((shown, choice) => {
    assert.equal(shown, request);
    decide = choice;
    return () => closed++;
  });
  const continueSave = queue.request(request);
  decide(true);
  assert.equal(await continueSave, true);
  assert.equal(closed, 1);
  const cancelSave = queue.request(request);
  decide(false);
  assert.equal(await cancelSave, false);
  stop();
});

test('task cancellation and disappearance cancel pending requests and retire stale buttons', async () => {
  const queue = await broker();
  let oldDecide;
  let newDecide;
  let cancel;
  const token = { isCancelled: false, onCancel(listener) { cancel = listener; return () => { cancel = undefined; }; } };
  const stopMain = queue.subscribe((_, choice) => { oldDecide = choice; return () => {}; });
  const onMain = queue.request(request);
  const stopShare = queue.subscribe((_, choice) => { newDecide = choice; return () => {}; });
  assert.equal(await onMain, false);
  const onShare = queue.request(request, token);
  oldDecide(true);
  token.isCancelled = true;
  cancel();
  assert.equal(await onShare, false);
  assert.equal(cancel, undefined);
  newDecide(true);
  const willDisappear = queue.request(request);
  const queued = queue.request(request);
  stopShare();
  assert.deepEqual(await Promise.all([willDisappear, queued]), [false, false]);
  const logout = queue.request(request);
  queue.cancelAll();
  assert.equal(await logout, false);
  stopMain();
});

test('a failed dialog cleanup still releases the next queued confirmation', async () => {
  const queue = await broker();
  const choices = [];
  queue.subscribe((_, choice) => {
    choices.push(choice);
    return () => { throw new Error('closed window'); };
  });
  const first = queue.request(request);
  const second = queue.request(request);
  choices[0](false);
  assert.equal(await first, false);
  choices[1](true);
  assert.equal(await second, true);
});

const now = Date.parse('2026-11-26T00:00:00Z');
const draft = { sourceKey: 'new', pickupCode: ' A-12 ', station: '菜鸟 驿站' };
const old = {
  sourceKey: 'old', pickupCode: 'Ａ－１２', station: '菜鸟驿站',
  id: 'old', recordedAt: '2026-11-20T00:00:00.000Z', status: '已完成'
};
const policy = () => load('domain/records/ExpressRecordPolicy.ts');

test('same normalized code with a missing or changed station prompts with a distinct reason', async () => {
  const { findExpressMatches } = await policy();
  const same = findExpressMatches([old], draft, now)[0];
  const differentStation = findExpressMatches([old], { ...draft, station: '另一处驿站' }, now)[0];
  const missingStation = findExpressMatches([old], { ...draft, station: '' }, now)[0];
  assert.equal(same.id, old.id);
  assert.match(same.detail, /已完成/);
  assert.notEqual(same.reason, differentStation.reason);
  assert.notEqual(same.reason, missingStation.reason);
});

test('same station alone, different codes, and expired records do not prompt', async () => {
  const { findExpressMatches } = await policy();
  assert.deepEqual(findExpressMatches([old], { ...draft, pickupCode: '' }, now), []);
  assert.deepEqual(findExpressMatches([old], { ...draft, pickupCode: 'A-13' }, now), []);
  assert.deepEqual(findExpressMatches([{ ...old, recordedAt: '2026-11-18T00:00:00Z' }], draft, now), []);
});

test('same image or tracking number can match with unrelated pickup fields', async () => {
  const { findExpressMatches } = await policy();
  const fromImage = findExpressMatches(
    [{ ...old, imageHash: 'digest', imagePath: '/private/image' }],
    { sourceKey: 'new', pickupCode: '', station: '', imageHash: 'digest' }, now);
  assert.deepEqual(fromImage[0].imagePaths, ['/private/image']);
  assert.equal(findExpressMatches(
    [{ ...old, trackingNumber: 'SF 123' }],
    { sourceKey: 'new', pickupCode: 'unrelated', station: '', trackingNumber: 'sf123' }, now
  )[0].id, old.id);
});

test('a repeated operation remains idempotent after its comparison window and a reloaded service', async () => {
  const { ExpressRecordStore } = await load('services/records/ExpressRecordStore.ts',
    (await readFile(new URL('../entry/src/main/ets/domain/records/ExpressRecordPolicy.ts', import.meta.url), 'utf8'))
      .replace(/^import[^;]+;\s*/gm, ''));
  let saved = [old];
  let writes = 0;
  const store = { read: () => saved, commit(record) { writes++; saved = [...saved, record]; } };
  const confirm = async () => { throw new Error('unexpected confirmation'); };
  const first = await new ExpressRecordStore(store, confirm, () => now).save({ ...draft, pickupCode: 'different' });
  const second = await new ExpressRecordStore(store, confirm, () => now + 8 * 86400000).save(draft);
  assert.deepEqual([first.status, second.status, writes], ['saved', 'existing', 1]);
});

test('confirmation is renewed after a visible match changes and ownership is rechecked before commit', async () => {
  const { ExpressRecordStore } = await load('services/records/ExpressRecordStore.ts',
    (await readFile(new URL('../entry/src/main/ets/domain/records/ExpressRecordPolicy.ts', import.meta.url), 'utf8'))
      .replace(/^import[^;]+;\s*/gm, ''));
  let saved = [old];
  let isCurrent = true;
  const seen = [];
  const store = { read: () => saved, commit(record) { saved = [...saved, record]; } };
  const confirm = async (request) => {
    seen.push(request.matches[0].detail);
    if (seen.length === 1) saved = [{ ...old, status: '待取件' }];
    if (seen.length === 2) isCurrent = false;
    return true;
  };
  const result = await new ExpressRecordStore(store, confirm, () => now).save(draft, () => isCurrent);
  assert.equal(seen.length, 2);
  assert.equal(result.status, 'cancelled');
  assert.equal(saved.length, 1);
});

async function expressSignalsFixture() {
  const { RecSignals, files } = await load('recommend/RecSignals.ets', `
    export const files = new Map();
    const parseJsonCompat = JSON.parse;
    const stringifyJsonCompat = JSON.stringify;
    const fs = {
      OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4 },
      openSync: (path) => ({ fd: path }),
      writeSync: (path, text) => files.set(path, text),
      fsyncSync: () => {},
      closeSync: () => {},
      renameSync: (source, target) => { files.set(target, files.get(source)); files.delete(source); },
      unlinkSync: (path) => files.delete(path)
    };
  `);
  let writes = 0;
  const storage = {
    sha256Text: (text) => 'digest-' + text,
    join: (...parts) => parts.join('/'),
    dirname: (path) => path.slice(0, path.lastIndexOf('/')),
    readTextForUpdate: (path) => files.get(path) ?? null,
    ensureDir: () => {},
    prepareExternalWrite: () => { writes++; },
    invalidateExternalWrite: () => {}
  };
  return { RecSignals, storage, writes: () => writes };
}

test('the retained express history survives reminder completion, TTL cleanup, and a fresh loader', async () => {
  const { RecSignals, storage } = await expressSignalsFixture();
  const signals = new RecSignals('/data', storage);
  signals.add({ id: 'legacy', kind: 'express', place: '驿站', order: '123',
    time: '', detectedAt: new Date(now).toISOString() });
  signals.addExpressRecord({ ...old, recordedAt: new Date(now).toISOString(), status: '待取件' }, 'owner');
  signals.consume([old.id]);
  const later = new RecSignals('/data', storage);
  assert.equal(later.load(now + 4 * 86400000).length, 0);
  assert.equal(later.readExpressHistory('owner')[0].status, '已完成');
  assert.equal(later.readExpressHistory('')[0].id, 'legacy');
  assert.deepEqual(later.readExpressHistory('another-owner'), []);
});

test('completion and undo update retained history without removing the active signal', async () => {
  const { RecSignals, storage, writes } = await expressSignalsFixture();
  const signals = new RecSignals('/status', storage);
  signals.addExpressRecord({ ...old, recordedAt: new Date(now).toISOString(), status: '待取件' }, 'owner');
  const before = writes();
  signals.setExpressRecordStatus('missing', '已完成');
  signals.setExpressRecordStatus(old.id, '待取件');
  assert.equal(writes(), before);
  signals.setExpressRecordStatus(old.id, '已完成');
  const reloaded = new RecSignals('/status', storage);
  assert.equal(reloaded.readExpressHistory('owner')[0].status, '已完成');
  assert.deepEqual(reloaded.load(now).map((signal) => signal.id), [old.id]);
  reloaded.setExpressRecordStatus(old.id, '待取件');
  assert.equal(signals.readExpressHistory('owner')[0].status, '待取件');
});

test('verified legacy import isolates accounts and preserves completed and expired history', async () => {
  const { RecSignals, storage, writes } = await expressSignalsFixture();
  const { ExpressRecordService } = await load('services/records/ExpressRecordService.ets');
  const { findExpressMatches } = await policy();
  const base = '/migration';
  const alice = ExpressRecordService.dataDirectory(base, storage, 'alice');
  const bob = ExpressRecordService.dataDirectory(base, storage, 'bob');
  assert.notEqual(alice, bob);
  assert.equal(ExpressRecordService.dataDirectory(base, storage, ''), base);
  const legacy = new RecSignals(base, storage);
  legacy.add({ id: 'old', kind: 'express', place: old.station, order: old.pickupCode,
    time: '', detectedAt: new Date(now - 86400000).toISOString() });
  legacy.add({ id: 'expired', kind: 'express', place: '站', order: '123',
    time: '', detectedAt: new Date(now - 5 * 86400000).toISOString() });
  legacy.addExpressRecord({ ...old, id: 'completed', sourceKey: 'completed',
    recordedAt: new Date(now).toISOString() }, 'alice');
  legacy.addExpressRecord({ ...old, id: 'another-owner', sourceKey: 'another-owner',
    recordedAt: new Date(now).toISOString() }, 'bob');
  const imported = new RecSignals(alice, storage);
  imported.importLegacyExpress(legacy, 'alice', now);
  let history = imported.readExpressHistory('alice');
  assert.deepEqual(history.map((entry) => entry.id).sort(), ['completed', 'expired', 'old']);
  assert.deepEqual(findExpressMatches(history, draft, now).map((entry) => entry.id), ['completed', 'old']);
  assert.deepEqual(imported.load(now).map((signal) => signal.id), ['old']);
  assert.deepEqual(new RecSignals(bob, storage).readExpressHistory('bob'), []);
  imported.consume(['old']);
  const before = writes();
  imported.importLegacyExpress(legacy, 'alice', now);
  assert.equal(writes(), before);
  assert.deepEqual(imported.load(now), []);
  history = imported.readExpressHistory('alice');
  assert.equal(history.find((entry) => entry.id === 'old').status, '已完成');
});
