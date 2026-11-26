import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
test('platform failures with only code produce an actionable sync error', async () => {
  const source = await readFile(new URL('../entry/src/main/ets/domain/data/SyncFailure.ets', import.meta.url), 'utf8');
  const { syncFailureMessage } = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source)).toString('base64'));
  assert.equal(syncFailureMessage('记忆数据库', { code: 14800000 }), '记忆数据库失败（错误码 14800000）');
  assert.equal(syncFailureMessage('记忆数据库', new Error('busy')), '记忆数据库失败：busy');
  assert.equal(syncFailureMessage('日历读取', {}), '日历读取失败，请重试');
});
test('first-use HUKS missing-key code is absence; permission and crypto errors remain failures', async () => {
  const source = await readFile(new URL('../entry/src/main/ets/intelligence/IntelligenceKeyExistence.ets', import.meta.url), 'utf8');
  const { intelligenceKeyExists } = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source)).toString('base64'));
  assert.equal(await intelligenceKeyExists(async () => true), true);
  assert.equal(await intelligenceKeyExists(async () => { throw { code: 12000011 }; }), false);
  const denied = { code: 12000005 };
  await assert.rejects(intelligenceKeyExists(async () => { throw denied; }), error => error === denied);
});
