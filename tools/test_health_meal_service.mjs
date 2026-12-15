import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createHash, randomUUID } from 'node:crypto';
import { registerHooks, stripTypeScriptTypes } from 'node:module';

const hook = registerHooks({ resolve(specifier, context, next) {
  if (context.parentURL?.endsWith('.ts') && specifier.startsWith('.') && !/\.[a-z]+$/.test(specifier)) return next(specifier + '.ts', context);
  return next(specifier, context);
} });
const { MealRecordStore } = await import('../entry/src/main/ets/services/health/MealRecordStore.ts');
const { validateMealDraft } = await import('../entry/src/main/ets/domain/health/MealPolicies.ts');
const { mealCategoryLabel } = await import('../entry/src/main/ets/domain/health/MealModels.ts');
const { duplicateRecordConfirmation } = await import('../entry/src/main/ets/services/records/DuplicateRecordConfirmation.ts');
hook.deregister();

class Storage {
  join(...parts) { return parts.join('/'); }
  exists(file) { return fs.existsSync(file); }
  dirname(file) { return path.dirname(file); }
  ensureDir(file) { fs.mkdirSync(file, { recursive: true }); }
  readTextForUpdate(file) { return fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null; }
  readJson(file, fallback) { return fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : fallback; }
  writeJsonAtomic(file, value) { this.ensureDir(path.dirname(file)); fs.writeFileSync(file, JSON.stringify(value)); }
  writeBytesAtomic(file, value) { this.ensureDir(path.dirname(file)); fs.writeFileSync(file, value); }
  sha256Text(value) { return createHash('sha256').update(value).digest('hex'); }
  listDir(file) { return fs.existsSync(file) ? fs.readdirSync(file) : []; }
  removeFile(file) { fs.unlinkSync(file); }
  prepareExternalWrite() {}
  invalidateExternalWrite() {}
}
const realFileIo = {
  OpenMode: { READ_ONLY: 1, CREATE: 2, WRITE_ONLY: 4, TRUNC: 8 }, openSync: (file, mode) => ({ fd: fs.openSync(file, mode === 1 ? 'r' : 'w') }),
  statSync: fd => fs.fstatSync(fd), closeSync: file => fs.closeSync(file.fd),
  readSync: (fd, buffer) => fs.readSync(fd, new Uint8Array(buffer)),
  writeSync: (fd, buffer) => fs.writeSync(fd, new Uint8Array(buffer)),
  fsyncSync: fs.fsyncSync, renameSync: fs.renameSync, unlinkSync: fs.unlinkSync
};
const deps = {
  fileIo: realFileIo,
  cryptoFramework: { createMd() { const hash = createHash('sha256'); return { updateSync: blob => hash.update(blob.data), digestSync: () => ({ data: new Uint8Array(hash.digest()) }) }; } },
  util: { generateRandomUUID: () => randomUUID(), Base64Helper: class { decodeSync(value) { return new Uint8Array(Buffer.from(value, 'base64')); } } },
  MealRecordStore, mealCategoryLabel, validateMealDraft, duplicateRecordConfirmation,
  encodeUtf8Compat: text => new Uint8Array(Buffer.from(text, 'utf8')),
  DataManagerStorage: Storage,
  AtomicTextWriter: { async writeChecked(storage, file, value, before, finish) {
    assert.equal(before(), true); await Promise.resolve(); assert.equal(finish(), true);
    storage.ensureDir(path.dirname(file)); fs.writeFileSync(file + '.tmp', value); fs.renameSync(file + '.tmp', file);
  } },
  personalIntelligenceSession: { onInvalidate() {}, require() { throw new Error('No production account in fixture'); } },
  parseJsonCompat: JSON.parse, stringifyJsonCompat: JSON.stringify,
  recTimeSlotOf: () => 'dinner'
};
const values = new Map(); globalThis.AppStorage = { get: key => values.get(key), setOrCreate: (key, value) => values.set(key, value) };
globalThis.__healthMealServiceTestDeps = deps;
let source = fs.readFileSync(new URL('../entry/src/main/ets/services/health/HealthMealService.ets', import.meta.url), 'utf8');
source = source.replace(/^import[\s\S]*?from\s+['"][^'"]+['"];\s*/gm, '');
source = 'const {' + Object.keys(deps).join(',') + '} = globalThis.__healthMealServiceTestDeps;\n' + source + '\n//# sourceURL=HealthMealService-under-test.mjs';
const { HealthMealService } = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source, { mode: 'transform' })).toString('base64'));
const dataUrl = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/a9sAAAAASUVORK5CYII=';
const draft = sourceKey => ({ category: 'dinner', eatenAt: '2026-11-26T17:00:00+08:00', foods: [{ name: '米饭', portion: '一碗', calories: 200, nutritionSource: 'estimate' }], attachments: [], source: 'chat', sourceKey });

test('real service retains independent images across restart and deletes only unreferenced images', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'dongni-meal-service-')).replaceAll('\\', '/');
  const storage = new Storage();
  const host = duplicateRecordConfirmation.subscribe((_request, decide) => { decide(true); return () => {}; });
  try {
    const first = new HealthMealService(directory, storage, 'fixture', () => {});
    const a = await first.save(draft('a'), [], [dataUrl]);
    assert.equal(a.attachments.length, 1, 'the photo of the message being recorded is attached to the meal');
    const updated = await first.save({ ...draft('a'), foods: [{ name: '米饭', portion: '一碗', calories: 250, nutritionSource: 'user' }], attachments: a.attachments }, [], [], a.id);
    assert.equal(updated.foods[0].calories, 250);
    assert.equal((await new HealthMealService(directory, storage, 'fixture', () => {}).list())[0].foods[0].calories, 250);
    const b = await first.save(draft('b'), [], [dataUrl]);
    assert.equal(a.attachments[0].path, b.attachments[0].path);
    assert.ok(fs.existsSync(a.attachments[0].path.slice(7)));
    const reopened = new HealthMealService(directory, storage, 'fixture', () => {});
    assert.equal((await reopened.list()).length, 2);
    await reopened.remove(a.id); assert.ok(fs.existsSync(b.attachments[0].path.slice(7)));
    await reopened.remove(b.id); assert.equal(fs.existsSync(b.attachments[0].path.slice(7)), false);
  } finally { host(); fs.rmSync(directory, { recursive: true }); }
});

test('partial writes and failed atomic replacement preserve the previous meal document', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'dongni-meal-atomic-')).replaceAll('\\', '/');
  const service = new HealthMealService(directory, new Storage(), 'fixture', () => {});
  const originalWrite = realFileIo.writeSync, originalRename = realFileIo.renameSync;
  try {
    const original = await service.save(draft('original'));
    realFileIo.writeSync = () => 0;
    await assert.rejects(service.save({ ...draft('original'), category: 'lunch' }, [], [], original.id), /写入不完整/);
    realFileIo.writeSync = originalWrite;
    assert.equal((await service.list())[0].category, 'dinner');
    realFileIo.renameSync = () => { throw new Error('replace failed'); };
    await assert.rejects(service.remove(original.id), /replace failed/);
    realFileIo.renameSync = originalRename;
    assert.equal((await service.list()).length, 1);
  } finally { realFileIo.writeSync = originalWrite; realFileIo.renameSync = originalRename; fs.rmSync(directory, { recursive: true }); }
});

test('cancelled duplicate removes staged images and does not change persisted history', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'dongni-meal-cancel-')).replaceAll('\\', '/');
  const service = new HealthMealService(directory, new Storage(), 'fixture', () => {});
  const host = duplicateRecordConfirmation.subscribe((_request, decide) => { decide(false); return () => {}; });
  try {
    await service.save(draft('a'));
    assert.equal(await service.save(draft('b'), [], [dataUrl]), null);
    assert.equal((await service.list()).length, 1);
    const imageDirs = fs.readdirSync(directory + '/health-records');
    const images = directory + '/health-records/' + imageDirs[0] + '/images';
    assert.deepEqual(fs.existsSync(images) ? fs.readdirSync(images) : [], []);
    await assert.rejects(service.save({ ...draft('evil'), attachments: [{ path: '/private-file', hash: 'x' }] }), /附件不属于/);
  } finally { host(); fs.rmSync(directory, { recursive: true }); }
});

test('only explicit old meal entries migrate once and deleted migrated records stay deleted', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'dongni-meal-migrate-')).replaceAll('\\', '/');
  const storage = new Storage();
  const memory = directory + '/agents/health/memory/memory.json';
  storage.writeJsonAtomic(memory, { entries: [
    { id: 'safe', text: '用户用餐记录：晚餐 吃了 米饭、鸡蛋（来源：截图分享）', createdAt: '2026-11-26T09:00:00.000Z' },
    { id: 'preference', text: '用户说朋友昨天吃了饭', createdAt: '2026-11-26T09:00:00.000Z' }
  ] });
  try {
    const service = new HealthMealService(directory, storage, 'fixture', () => {}, true);
    const meals = await service.list(); assert.equal(meals.length, 1); assert.equal(meals[0].foods[0].calories, undefined);
    await service.remove(meals[0].id);
    const reopened = new HealthMealService(directory, storage, 'fixture', () => {}, true);
    assert.equal((await reopened.list()).length, 0);
  } finally { fs.rmSync(directory, { recursive: true }); }
});
