import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
const path = new URL('../entry/src/main/ets/pages/agents/SubAgentChatMessages.ets', import.meta.url);
test('subagent history maps stable messages and preserves images for the shared main chat UI', async () => {
  const source = (await readFile(path, 'utf8')).replace(/import[^;]+;\s*/g, '');
  const { subAgentChatMessages } = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source)).toString('base64'));
  const history = [{ role: 'user', text: '午饭', imagePaths: ['image.jpg'] }, { role: 'assistant', text: '**已记录**' }];
  const mapped = subAgentChatMessages('health', history);
  assert.equal(mapped[0].content, '午饭'); assert.deepEqual(mapped[0].imagePaths, ['image.jpg']);
  assert.equal(mapped[1].content, '**已记录**'); assert.equal(mapped[1].kind, 'chat');
  assert.deepEqual(mapped.map(x => x.id), subAgentChatMessages('health', history).map(x => x.id));
  assert.notEqual(mapped[0].id, subAgentChatMessages('travel', history)[0].id);
  mapped[0].imagePaths.push('other'); assert.equal(history[0].imagePaths.length, 1);
});
test('subagent conversation renders the actual main ChatPage, without a duplicate bubble or composer', async () => {
  const source = await readFile(new URL('../entry/src/main/ets/pages/agents/AgentsPage.ets', import.meta.url), 'utf8');
  assert.match(source, /ChatPage\(\{/); assert.doesNotMatch(source, /@Builder ChatBubble|TextInput\(/);
});
test('workspace forwards incremental text only during its own send and unsubscribes after completion', async () => {
  const source = (await readFile(new URL('../entry/src/main/ets/services/agent/AgentWorkspaceService.ets', import.meta.url), 'utf8')).replace(/import[^;]+;\s*/g, '');
  const cancellation = await readFile(new URL('../entry/src/main/ets/agent-core/runtime/CancellationToken.ts', import.meta.url), 'utf8');
  const { AgentWorkspaceService } = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes('class AgentWorkspacePort {}\nclass DailyNutritionAnalysisService { constructor() {} async analyse() { return null; } }\n' + cancellation + '\n' + source)).toString('base64'));
  let listener; let detached = false; const chunks = [];
  const target = { isBusy: false, subscribe(fn) { listener = fn; return () => { detached = true; }; }, async prompt() {
    listener({ kind: 'turn_start' }); listener({ kind: 'message_update', delta: '你' }); listener({ kind: 'message_update', delta: '好' });
    return { content: '你好' };
  } };
  const workspace = new AgentWorkspaceService({}, { get: () => target }, { filesDir: '/data', cloudReady: () => true }, {});
  assert.equal(await workspace.send('health', 'hi', [], text => chunks.push(text)), '你好');
  assert.deepEqual(chunks, ['', '你', '你好']); assert.ok(detached);
});
test('audit JSON read treats unavailable text as missing instead of throwing after a successful reply', async () => {
  let source = await readFile(new URL('../entry/src/main/ets/datamanager/DataManagerStorage.ets', import.meta.url), 'utf8');
  source = source.replace(/import[^;]+;\s*/g, '');
  const { DataManagerStorage } = await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes('const parseJsonCompat = JSON.parse;\n' + source)).toString('base64'));
  const storage = new DataManagerStorage();
  storage.readText = () => undefined;
  assert.equal(storage.readJson('/audit.json', null), null);
  storage.readText = () => '{invalid'; assert.equal(storage.readJson('/audit.json', null), null);
  storage.readText = () => '{"content":"reply"}'; assert.deepEqual(storage.readJson('/audit.json', null), { content: 'reply' });
});
