// 身份分区合并的真实执行验证（node 直跑 MealRecordStore.mergePartitions，不依赖 hypium 运行器）。
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

const root = new URL('../entry/src/main/ets/', import.meta.url);
const read = (rel) => fs.readFile(new URL(rel, root), 'utf8');
// 去掉 import/export-from 行（符号由 globalThis 注入），再剥 TS 类型。
const strip = (src) => stripTypeScriptTypes(src
  .replace(/^import\s+\{[^}]*\}\s+from\s+'[^']+';\s*$/gm, '')
  .replace(/^import type\s+\{[^}]*\}\s+from\s+'[^']+';\s*$/gm, ''), { mode: 'strip' });
const load = async (src) => import(`data:text/javascript;base64,${Buffer.from(strip(src)).toString('base64')}`);

const { copyMeal, localMealDate, MEAL_CATEGORIES } = await load(await read('domain/health/MealModels.ts'));
const { parseFlexibleMealTime } = await load(await read('domain/health/MealTime.ts'));
Object.assign(globalThis, { copyMeal, localMealDate, MEAL_CATEGORIES, parseFlexibleMealTime });
const { canonicalMealTime, findMealDuplicates, validateMealDraft } = await load(await read('domain/health/MealPolicies.ts'));
Object.assign(globalThis, { canonicalMealTime, findMealDuplicates, validateMealDraft });
const { MealRecordStore } = await load(await read('services/health/MealRecordStore.ts'));

class Mem { constructor() { this.document = { records: [], deletedSourceKeys: [] }; }
  load() { return JSON.parse(JSON.stringify(this.document)); }
  save(d) { this.document = JSON.parse(JSON.stringify(d)); } }

const rec = (id, key, eatenAt, name) => ({ id, category: 'breakfast', eatenAt,
  foods: [{ name, portion: '1份', nutritionSource: 'user' }], attachments: [], source: 'chat', sourceKey: key, createdAt: eatenAt, updatedAt: eatenAt });

// 场景 = 真机取证复刻：当前分区只有午餐，旧分区有早餐+同一午餐+用户已删晚餐
const mem = new Mem();
mem.document.records.push(rec('lunch-1', 'chat:lunch-1', '2026-11-27T12:00:00.000Z', '白米饭'));
mem.document.deletedSourceKeys.push('chat:deleted-1');
const store = new MealRecordStore(mem, () => new Date(), () => 'new-id');
const old = { records: [
  rec('breakfast-1', 'chat:breakfast-1', '2026-11-27T08:30:00.000Z', '茶叶蛋'),
  rec('lunch-1', 'chat:lunch-1', '2026-11-27T12:00:00.000Z', '白米饭'),
  rec('deleted-1', 'chat:deleted-1', '2026-11-26T18:00:00.000Z', '已删晚餐')], deletedSourceKeys: [] };

let r = await store.mergePartitions([old]);
assert.deepEqual([r.imported, r.skippedDeleted], [1, 1], `imported=${r.imported} skipped=${r.skippedDeleted}`);
assert.equal(mem.document.records.length, 2);
assert.ok(mem.document.records.some(x => x.id === 'breakfast-1'), '早餐应被救回');
assert.ok(!mem.document.records.some(x => x.sourceKey === 'chat:deleted-1'), '已删记录不得复活');

r = await store.mergePartitions([old]);
assert.equal(r.imported, 0, '幂等：二次合并不新增');

// 内容指纹去重：不同 id/sourceKey 但同一餐
r = await store.mergePartitions([{ records: [rec('other-id', 'chat:other-key', '2026-11-27T08:30:00.000Z', '茶叶蛋')], deletedSourceKeys: [] }]);
assert.equal(r.imported, 0, '内容重复不导入');

// 旧分区的删除标记跨分区生效
r = await store.mergePartitions([{ records: [rec('gone', 'chat:gone', '2026-11-25T08:00:00.000Z', '油条')], deletedSourceKeys: ['chat:gone'] }]);
assert.deepEqual([r.imported, r.skippedDeleted], [0, 1]);

// 附件重定位钩子被调用且路径被重写
const withImg = rec('img-1', 'chat:img-1', '2026-11-25T09:00:00.000Z', '包子');
withImg.attachments = [{ path: 'file:///old/images/abc.jpg', hash: 'abc' }];
const relocated = new MealRecordStore(mem, () => new Date(), () => 'x', () => {}, (i) => ({ path: i.path.replace('/old/', '/new/'), hash: i.hash }));
r = await relocated.mergePartitions([{ records: [withImg], deletedSourceKeys: [] }]);
assert.equal(r.imported, 1);
assert.equal(mem.document.records.find(x => x.id === 'img-1').attachments[0].path, 'file:///new/images/abc.jpg');

console.log('MealPartitionMerge harness: PASS (6 assertion groups)');
