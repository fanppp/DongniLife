import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
async function encoder() {
  const source = (await readFile(new URL('../entry/src/main/ets/adapters/agent/AgentImageEncoder.ets', import.meta.url), 'utf8')).replace(/import[^;]+;\s*/g, '');
  return (await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes('const { fileIo, image, util } = globalThis.__chatImageTest;\n' + source)).toString('base64'))).AgentImageEncoder;
}
test('shared image encoder bounds decoded photos and JPEG payloads and releases every resource', async () => {
  const sizes = []; let releases = 0; let packs = 0;
  globalThis.__chatImageTest = {
    fileIo: { OpenMode: { READ_ONLY: 0 }, async open() { return { fd: 1 }; }, async close() { releases++; } },
    image: { createImageSource() { return { async getImageInfo() { return { size: { width: 8000, height: 6000 } }; },
      async createPixelMap(options) { sizes.push(options?.desiredSize); return { async release() { releases++; } }; }, async release() { releases++; } }; },
      createImagePacker() { return { async packToData() { packs++; return new ArrayBuffer(packs === 1 ? 5000000 : 120000); }, async release() { releases++; } }; } },
    util: { Base64Helper: class { encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); } } }
  };
  const type = await encoder(); const url = await type.encodeUri('file:///photo.jpg');
  assert.ok(sizes.length > 0); assert.ok(sizes.every(size => size && Math.max(size.width, size.height) <= 2048));
  assert.ok(url.length < 400000); assert.ok(packs >= 2); assert.ok(releases >= 4);
});
test('subagent exposes the main camera/album source menu and shared attachment selection', async () => {
  const page = await readFile(new URL('../entry/src/main/ets/pages/chat/ChatPage.ets', import.meta.url), 'utf8');
  const section = page.slice(page.indexOf('@Builder AttachmentSourceMenuOverlay'), page.indexOf('@Builder ImagePreviewOverlay'));
  assert.doesNotMatch(section, /if \(!this.standaloneAgent\)/);
  const agent = await readFile(new URL('../entry/src/main/ets/pages/agents/AgentsPage.ets', import.meta.url), 'utf8');
  assert.match(agent, /onTakePhotoAttachment:/); assert.match(agent, /selectAttachments\('camera'/);
});
test('the main request keeps both images in order instead of replacing or flattening their content', async () => {
  const prefix = new URL('../entry/src/main/ets/', import.meta.url);
  let policy = (await readFile(new URL('domain/chat/ChatImagePolicy.ets', prefix), 'utf8')).replace(/import[^;]+;\s*/g, '');
  const useCase = (await readFile(new URL('usecases/chat/ChatImageContextUseCase.ets', prefix), 'utf8')).replace(/import[^;]+;\s*/g, '');
  const { ChatImageContextUseCase } = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(
    'const chatMessageImagePaths = message => message.imagePaths;\n' + policy + '\n' + useCase)).toString('base64'));
  const urls = ['data:image/jpeg;base64,YQ==', 'data:image/jpeg;base64,Yg==']; let index = 0;
  const prepare = new ChatImageContextUseCase({ async encodeUri() { return urls[index++]; } });
  const result = await prepare.prepare([{ role: 'user', content: '分别说明两张图' }], { content: '分别说明两张图', imagePaths: ['a.jpg', 'b.jpg'] }, () => {});
  assert.deepEqual(result.imageDataUrls, urls);
  assert.deepEqual(result.messages[0].content.filter(part => part.type === 'image_url').map(part => part.image_url.url), urls);
});
