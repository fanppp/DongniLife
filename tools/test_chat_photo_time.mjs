import assert from 'node:assert/strict';
import test from 'node:test';
import { registerHooks, stripTypeScriptTypes } from 'node:module';
import { readFileSync } from 'node:fs';

const hook = registerHooks({ resolve(specifier, context, next) {
  if (/\.(ets|ts)$/.test(context.parentURL ?? '') && specifier.startsWith('.') && !/\.[a-z]+$/.test(specifier)) return next(specifier + '.ts', context);
  return next(specifier, context);
} });
const { chatPhotoTimeNote } = await import('../entry/src/main/ets/domain/chat/ChatPhotoTimeNote.ts');
hook.deregister();
const stripImports = (path) => readFileSync(new URL('../entry/src/main/ets/' + path, import.meta.url), 'utf8').replace(/^import[^;]+;\s*/gm, '');
const source = ['domain/health/HealthFormat.ts', 'domain/chat/ChatPhotoTimeNote.ts', 'domain/chat/ChatImagePolicy.ets', 'usecases/chat/ChatImageContextUseCase.ets'].map(stripImports).join('\n');
const { ChatImageContextUseCase } = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(
  'const chatMessageImagePaths = message => message.imagePaths ?? [];\n' + source, { mode: 'strip' })).toString('base64'));

const taken = new Date(2026, 11, 15, 7, 49).toISOString();
const contentText = (content) => typeof content === 'string' ? content : content.map((part) => part.text ?? '').join(' ');

test('the shooting time read from each photo is written into the message the model receives', async () => {
  assert.equal(chatPhotoTimeNote([taken, null]), '[系统读取的照片拍摄时间：第1张 2026-12-15 07:49。]');
  assert.equal(chatPhotoTimeNote([null, null]), '', 'photos without shooting information add nothing');
  const current = { role: 'user', content: '帮我记录这一餐', imagePaths: ['a.jpg', 'b.jpg', 'c.jpg'] };
  const prepared = await new ChatImageContextUseCase({ async encodeUri(uri) { return 'data:image/jpeg;base64,' + uri; } },
    { async takenAt(uri) { return uri === 'a.jpg' ? taken : null; } }).prepare([{ role: 'user', content: '帮我记录这一餐' }], current, () => {});
  const text = contentText(prepared.messages[0].content);
  assert.ok(text.startsWith('[系统读取的照片拍摄时间：第1张 2026-12-15 07:49。]\n帮我记录这一餐'), text);
  assert.equal(current.content, '帮我记录这一餐', 'the stored chat message is not changed');
});

test('without a photo time reader the message sent to the model is unchanged', async () => {
  const prepared = await new ChatImageContextUseCase({ async encodeUri(uri) { return 'data:image/jpeg;base64,' + uri; } })
    .prepare([{ role: 'user', content: '看看这个' }], { role: 'user', content: '看看这个', imagePaths: ['a.jpg'] }, () => {});
  assert.ok(contentText(prepared.messages[0].content).startsWith('看看这个'));
  assert.equal(contentText(prepared.messages[0].content).includes('拍摄时间'), false);
});
