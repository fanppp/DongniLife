import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
test('share analysis content is inside the same bounded scroll container passed to FrostedPage', async () => {
  const source = await readFile(new URL('../entry/src/main/ets/pages/share/ShareResultPage.ets', import.meta.url), 'utf8');
  const content = source.slice(source.indexOf('@Builder ContentBuilder()'), source.indexOf('  build()'));
  assert.match(content, /Scroll\(this.pageScroller\)\s*\{\s*Column/);
  assert.match(content, /ForEach\(this.items/); assert.match(content, /this.ActionBar\(\)/);
  assert.match(content, /\.height\('100%'\)/); assert.match(source, /scrollers: \[this.pageScroller\]/);
});
