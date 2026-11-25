import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';

let source = await readFile(new URL('../entry/src/main/ets/utils/PageDialogService.ets', import.meta.url), 'utf8');
source = source.replace(/^import .*;\s*$/gm, '');
globalThis.__dialogTest = { index: 0, error: null, options: null };
const prefix = `const promptAction = { showDialog: async options => {
  globalThis.__dialogTest.options = options;
  if (globalThis.__dialogTest.error) throw globalThis.__dialogTest.error;
  return { index: globalThis.__dialogTest.index };
} }; const AppTheme = { dialogText: color => color };\n`;
const code = stripTypeScriptTypes(prefix + source, { mode: 'strip' });
const { PageDialogService } = await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`);

for (const invoke of [() => PageDialogService.confirmDelete('test'),
  () => PageDialogService.approveAgentResponse('test'),
  () => PageDialogService.confirmAvatarRegeneration(),
  () => PageDialogService.offerCollectionReminder('08:30')]) {
  globalThis.__dialogTest.index = 0;
  assert.equal(await invoke(), false);
  globalThis.__dialogTest.index = 1;
  assert.equal(await invoke(), true);
}
assert.match(globalThis.__dialogTest.options.message, /08:30/);
globalThis.__dialogTest.error = new Error('dialog unavailable');
assert.equal(await PageDialogService.confirmDelete('test'), false);
assert.equal(await PageDialogService.approveAgentResponse('test'), false);
assert.equal(await PageDialogService.confirmAvatarRegeneration(), false);
await assert.rejects(PageDialogService.offerCollectionReminder('08:30'), /dialog unavailable/);
console.log('Page dialog contracts passed');
