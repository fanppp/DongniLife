import { ChatTool, ChatToolExecutionContext } from '../utils/ChatToolRegistry';
import { CloudModelConfig } from '../utils/CloudModelClient';
import { ChatMessage } from '../pages/chat/ChatSessionTypes';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { SubAgentAuditRecord } from '../agents/SubAgentTypes';
import { AgentHarness } from './AgentHarness';
import { ScriptedModelPort, ScriptedModelPortOptions, ScriptedStep, scriptedToolCall } from './ScriptedModelPort';
import { fileIoOpenTarget } from './SubAgentSessionStore';
import { AuditWriter } from './AuditWriter';
import { parseJsonCompat } from '../utils/JsonCompat';
import {
  AgentDeps,
  AgentEndEvent,
  AgentEvent,
  AgentSpec,
  AgentSessionStore,
  AgentStartEvent,
  AgentToolEnv,
  MessageUpdateEvent,
  ThinkingUpdateEvent
} from './AgentHarnessTypes';

// AgentHarness 评测用例（设计稿 §4.7/§5 P1 验收）：用 ScriptedModelPort 驱动，
// 覆盖 loop 全链路。评测不碰 @kit（图片编码/沙箱文件），用内存版 SessionStore/AuditWriter。
// 验收五条：流式 delta、thinking 分离、tool call 循环、取消、流式/非流式一致性；
// 另加审计唯一终态、审计写失败、busy 互斥、错误路径清占位。

export interface HarnessEvalFailure {
  caseName: string;
  reason: string;
}

function fail(caseName: string, reason: string): HarnessEvalFailure {
  return { caseName: caseName, reason: reason };
}

function testConfig(): CloudModelConfig {
  return {
    plannerBaseUrl: 'http://eval.local', plannerModel: 'eval-model',
    deciderBaseUrl: 'http://eval.local', apiKey: '***', deciderModel: 'eval-decider'
  };
}

// —— 内存版会话存储（评测用，无 @kit 依赖） ——
class MemorySessionStore implements AgentSessionStore {
  messages: ChatMessage[] = [];
  private seq = 0;
  loadHistory(): ChatMessage[] { return this.messages.slice(); }
  sessionExists(): boolean { return true; }
  adoptImages(uris: string[]): Promise<string[]> { return Promise.resolve(uris.slice()); }
  appendUser(message: ChatMessage): void { this.messages.push(message); }
  appendAssistant(message: ChatMessage): string { this.messages.push(message); return message.id; }
  updateAssistant(messageId: string, content: string, trace: string[], thinking: string): void {
    for (let i = 0; i < this.messages.length; i++) {
      if (this.messages[i].id === messageId) {
        this.messages[i].content = content;
        this.messages[i].trace = trace.slice();
        this.messages[i].thinkingContent = thinking;
        return;
      }
    }
  }
  deleteMessage(messageId: string): void {
    this.messages = this.messages.filter((m: ChatMessage): boolean => m.id !== messageId);
  }
  clear(): void { this.messages = []; }
  lastAssistant(): ChatMessage | null {
    for (let i = this.messages.length - 1; i >= 0; i--) {
      if (this.messages[i].role === 'assistant') { return this.messages[i]; }
    }
    return null;
  }
  nextId(prefix: string): string { this.seq += 1; return prefix + '-' + this.seq.toString(); }
}

// —— 内存版审计写入（收集 record，可选注入写失败） ——
class MemoryAuditWriter implements AuditWriter {
  records: SubAgentAuditRecord[] = [];
  failStart: boolean = false;
  failFinish: boolean = false;
  startCalls: number = 0;
  finishCalls: number = 0;
  failCalls: number = 0;
  writeStart(record: SubAgentAuditRecord): boolean {
    this.startCalls += 1;
    if (this.failStart) { return false; }
    this.records.push(parseJsonCompat<SubAgentAuditRecord>(JSON.stringify(record)));
    return true;
  }
  writeAppend(record: SubAgentAuditRecord): boolean {
    this.records.push(parseJsonCompat<SubAgentAuditRecord>(JSON.stringify(record)));
    return true;
  }
  writeFinish(record: SubAgentAuditRecord): boolean {
    this.finishCalls += 1;
    if (this.failFinish) { return false; }
    this.records.push(parseJsonCompat<SubAgentAuditRecord>(JSON.stringify(record)));
    return true;
  }
  writeFail(record: SubAgentAuditRecord): boolean {
    this.failCalls += 1;
    this.records.push(parseJsonCompat<SubAgentAuditRecord>(JSON.stringify(record)));
    return true;
  }
}

// —— 一个计数工具（tool call 循环验证用） ——
interface CountState { value: number; }
interface CountToolParams {
  type: string;
  description: string;
  properties: Record<string, Object>;
  additionalProperties: boolean;
}
function makeCountTool(state: CountState): ChatTool {
  let params: CountToolParams = {
    type: 'object', description: 'count',
    properties: {} as Record<string, Object>, additionalProperties: false
  };
  let tool: ChatTool = {
    name: 'count_tool',
    description: '递增计数并返回当前值。',
    parameters: params as Object,
    strict: false,
    execute: async (_argsText: string, _ctx: ChatToolExecutionContext): Promise<string> => {
      state.value += 1;
      return '{"ok":true,"value":' + state.value.toString() + '}';
    }
  };
  return tool;
}

interface HarnessFixture {
  harness: AgentHarness;
  store: MemorySessionStore;
  audit: MemoryAuditWriter;
  countState: CountState;
}

export interface HarnessFixtureOptions {
  streamReply?: boolean;
  enableThinking?: boolean;
  persistError?: boolean;
  hangOnStep?: number;
  auditFailFinish?: boolean;
  chunkSize?: number;
}

function buildFixture(steps: ScriptedStep[], opts: HarnessFixtureOptions): HarnessFixture {
  let store = new MemorySessionStore();
  let audit = new MemoryAuditWriter();
  audit.failFinish = opts.auditFailFinish === true;
  let countState: CountState = { value: 0 };
  let portOptions: ScriptedModelPortOptions = {
    hangOnStep: opts.hangOnStep,
    streamChunkSize: opts.chunkSize
  };
  let port = new ScriptedModelPort(steps, portOptions);
  let spec: AgentSpec = {
    id: 'eval', displayName: 'Eval', description: 'eval agent',
    systemPromptProvider: (): string => '你是评测助手。',
    createTools: (_env: AgentToolEnv): ChatTool[] => [makeCountTool(countState)],
    sessionStore: store,
    contextPolicy: 'none', truncateMaxTurns: 0,
    streamReply: opts.streamReply === true,
    enableThinking: opts.enableThinking === true,
    maxIterations: 10, maxTokens: 1024,
    persistErrorAsMessage: opts.persistError === true
  };
  let deps: AgentDeps = {
    modelPort: port, storage: new DataManagerStorage(),
    filesDirProvider: (): string => '/eval', configProvider: (): CloudModelConfig => testConfig()
  };
  let harness = new AgentHarness(spec, deps);
  // 订阅审计（模拟 SubAgentHarnessFactory 的接线）
  harness.subscribe((event): void => { auditOnEvent(audit, event); });
  return { harness: harness, store: store, audit: audit, countState: countState };
}

// 审计订阅桥（与 AuditEventSubscriber 同逻辑，这里内联避免拉沙箱依赖）
function auditOnEvent(audit: MemoryAuditWriter, event: AgentEvent): void {
  // 简化：仅统计终态调用（详细字段断言用真实 AuditEventSubscriber 在装机/集成测）
  if (event.kind === 'agent_end') {
    let end = event as AgentEndEvent;
    let record = makeRecord(end.runId, end.agentId, end.content, end.finishReason, end.toolCallCount);
    if (end.finishReason === 'error') { audit.writeFail(record); } else { audit.writeFinish(record); }
  } else if (event.kind === 'agent_start') {
    let start = event as AgentStartEvent;
    audit.writeStart(makeRecord(start.runId, start.agentId, '', 'running', 0));
  }
}

function makeRecord(runId: string, agentId: string, content: string, finishReason: string,
  toolCallCount: number): SubAgentAuditRecord {
  return {
    runId: runId, agentId: agentId, startedAt: '', finishedAt: '', userMessage: '',
    systemPromptSha256: '', model: '', registeredTools: [], iterations: 0,
    toolCallCount: toolCallCount, toolCalls: [], reachedLimit: false,
    finishReason: finishReason, content: content, memoryEntryCount: 0, toolCallsComplete: true
  };
}

// ============ 验收用例 ============

// ① 流式 delta：message_update 事件按切片到达，拼接=终稿
export async function harnessStreamChecks(): Promise<HarnessEvalFailure[]> {
  let failures: HarnessEvalFailure[] = [];
  let steps: ScriptedStep[] = [{ content: '这是流式回复内容', toolCalls: [] }];
  let fixture = buildFixture(steps, { streamReply: true, chunkSize: 3 });
  let deltas: string[] = [];
  fixture.harness.subscribe((event): void => {
    if (event.kind === 'message_update') {
      deltas.push((event as MessageUpdateEvent).delta);
    }
  });
  let result = await fixture.harness.prompt('你好');
  if (result.content !== '这是流式回复内容') {
    failures.push(fail('stream-content', 'content mismatch: ' + result.content));
  }
  if (deltas.length < 2) {
    failures.push(fail('stream-chunked', 'expected multiple deltas, got ' + deltas.length.toString()));
  }
  if (deltas.join('') !== '这是流式回复内容') {
    failures.push(fail('stream-reassemble', 'delta join mismatch: ' + deltas.join('')));
  }
  if (result.finishReason !== 'stop') {
    failures.push(fail('stream-finish', 'finishReason=' + result.finishReason));
  }
  return failures;
}

// ② thinking 分离：<think> 标签内容进 thinking_update，可见文本进 message_update
export async function harnessThinkingChecks(): Promise<HarnessEvalFailure[]> {
  let failures: HarnessEvalFailure[] = [];
  let steps: ScriptedStep[] = [{ content: '<think>推理过程</think>可见答案', toolCalls: [] }];
  let fixture = buildFixture(steps, { streamReply: true, enableThinking: true });
  let thinking: string[] = [];
  let visible: string[] = [];
  fixture.harness.subscribe((event): void => {
    if (event.kind === 'thinking_update') {
      thinking.push((event as ThinkingUpdateEvent).delta);
    } else if (event.kind === 'message_update') {
      visible.push((event as MessageUpdateEvent).delta);
    }
  });
  let result = await fixture.harness.prompt('问');
  if (visible.join('').indexOf('可见答案') < 0) {
    failures.push(fail('thinking-visible', 'visible missing 可见答案: ' + visible.join('')));
  }
  if (visible.join('').indexOf('推理过程') >= 0) {
    failures.push(fail('thinking-leak', 'thinking leaked into visible: ' + visible.join('')));
  }
  if (thinking.join('').indexOf('推理过程') < 0) {
    failures.push(fail('thinking-captured', 'thinking not captured: ' + thinking.join('')));
  }
  // 终稿=可见文本（thinking 不入 content）
  if (result.content.indexOf('推理过程') >= 0) {
    failures.push(fail('thinking-final-leak', 'final content contains thinking'));
  }
  return failures;
}

// ③ tool call 循环：模型先调 count_tool 再给终稿，工具真执行，审计记 toolCallCount
export async function harnessToolCallChecks(): Promise<HarnessEvalFailure[]> {
  let failures: HarnessEvalFailure[] = [];
  let steps: ScriptedStep[] = [
    { content: '', toolCalls: [scriptedToolCall('c1', 'count_tool', '{}')] },
    { content: '计数完成', toolCalls: [] }
  ];
  let fixture = buildFixture(steps, { streamReply: false });
  let toolEnds: number = 0;
  fixture.harness.subscribe((event): void => {
    if (event.kind === 'tool_execution_end') { toolEnds += 1; }
  });
  let result = await fixture.harness.prompt('数一下');
  if (fixture.countState.value !== 1) {
    failures.push(fail('tool-executed', 'count not incremented: ' + fixture.countState.value.toString()));
  }
  if (toolEnds !== 1) {
    failures.push(fail('tool-event', 'tool_execution_end count=' + toolEnds.toString()));
  }
  if (result.toolCallCount !== 1) {
    failures.push(fail('tool-result-count', 'result.toolCallCount=' + result.toolCallCount.toString()));
  }
  if (result.content !== '计数完成') {
    failures.push(fail('tool-final', 'content=' + result.content));
  }
  return failures;
}

// ④ 取消：模型挂起→abort→prompt 以 cancelled 终态结束，审计有终态（不留孤儿 running）
export async function harnessCancelChecks(): Promise<HarnessEvalFailure[]> {
  let failures: HarnessEvalFailure[] = [];
  let steps: ScriptedStep[] = [{ content: 'never', toolCalls: [] }];
  let fixture = buildFixture(steps, { streamReply: false, hangOnStep: 0 });
  let cancelled = false;
  let endReason = '';
  fixture.harness.subscribe((event): void => {
    if (event.kind === 'run_cancelled') { cancelled = true; }
    if (event.kind === 'agent_end') { endReason = (event as AgentEndEvent).finishReason; }
  });
  let promptPromise = fixture.harness.prompt('慢任务');
  // 让 promise 链跑到模型挂起点
  await delay(20);
  fixture.harness.abort();
  let threw = false;
  try {
    await promptPromise;
  } catch (e) {
    threw = true;
  }
  if (!threw) { failures.push(fail('cancel-throws', 'prompt should reject on cancel')); }
  if (!cancelled) { failures.push(fail('cancel-event', 'run_cancelled not emitted')); }
  if (endReason !== 'cancelled') { failures.push(fail('cancel-end-reason', 'agent_end finishReason=' + endReason)); }
  if (fixture.harness.isBusy) { failures.push(fail('cancel-busy-reset', 'busy not reset after cancel')); }
  // 审计终态唯一（恰好一个非 running 终态）
  let terminals = fixture.audit.records.filter((r: SubAgentAuditRecord): boolean => r.finishReason !== 'running');
  if (terminals.length !== 1) {
    failures.push(fail('cancel-audit-terminal', 'terminal audit records=' + terminals.length.toString()));
  }
  return failures;
}

// ⑤ 流式/非流式一致性：同一脚本两条路径，content/finishReason/toolCalls 逐字段相等
export async function harnessConsistencyChecks(): Promise<HarnessEvalFailure[]> {
  let failures: HarnessEvalFailure[] = [];
  let steps: ScriptedStep[] = [
    { content: '', toolCalls: [scriptedToolCall('c1', 'count_tool', '{}')] },
    { content: '一致结果', toolCalls: [] }
  ];
  let nonStream = buildFixture(steps, { streamReply: false });
  let stream = buildFixture(steps, { streamReply: true });
  let r1 = await nonStream.harness.prompt('x');
  let r2 = await stream.harness.prompt('x');
  if (r1.content !== r2.content) {
    failures.push(fail('consistency-content', r1.content + ' != ' + r2.content));
  }
  if (r1.finishReason !== r2.finishReason) {
    failures.push(fail('consistency-finish', r1.finishReason + ' != ' + r2.finishReason));
  }
  if (r1.toolCallCount !== r2.toolCallCount) {
    failures.push(fail('consistency-tools', r1.toolCallCount.toString() + ' != ' + r2.toolCallCount.toString()));
  }
  return failures;
}

// ⑥ 审计写失败：writeFinish 返回 false→run 照常完成、内容正确（isPersisted 语义不反杀业务）
export async function harnessAuditFailChecks(): Promise<HarnessEvalFailure[]> {
  let failures: HarnessEvalFailure[] = [];
  let steps: ScriptedStep[] = [{ content: '写失败也要正常返回', toolCalls: [] }];
  let fixture = buildFixture(steps, { streamReply: false, auditFailFinish: true });
  let result = await fixture.harness.prompt('x');
  if (result.content !== '写失败也要正常返回') {
    failures.push(fail('auditfail-content', 'run affected by audit write failure: ' + result.content));
  }
  if (result.finishReason !== 'stop') {
    failures.push(fail('auditfail-finish', 'finishReason=' + result.finishReason));
  }
  return failures;
}

// ⑦ busy 互斥：进行中再 prompt 直接拒绝
export async function harnessBusyChecks(): Promise<HarnessEvalFailure[]> {
  let failures: HarnessEvalFailure[] = [];
  let steps: ScriptedStep[] = [{ content: 'slow', toolCalls: [] }];
  let fixture = buildFixture(steps, { streamReply: false, hangOnStep: 0 });
  let p = fixture.harness.prompt('first');
  await delay(20);
  let rejected = false;
  try {
    await fixture.harness.prompt('second');
  } catch (e) {
    rejected = (e as Error).message.indexOf('正在处理') >= 0;
  }
  if (!rejected) { failures.push(fail('busy-reject', 'second prompt not rejected while busy')); }
  fixture.harness.abort();
  try { await p; } catch (e) { /* cancelled */ }
  return failures;
}

// ⑧ 错误路径：persistErrorAsMessage=false 时不留半截占位
export async function harnessErrorCleanupChecks(): Promise<HarnessEvalFailure[]> {
  let failures: HarnessEvalFailure[] = [];
  // 触发错误：脚本用尽后仍要求工具→这里用一个会抛错的工具更直接。
  // 简化：systemPromptProvider 抛错（步 3 错误路径）。
  let store = new MemorySessionStore();
  let countState: CountState = { value: 0 };
  let port = new ScriptedModelPort([{ content: 'x', toolCalls: [] }]);
  let spec: AgentSpec = {
    id: 'err', displayName: 'E', description: '', systemPromptProvider: (): string => {
      throw new Error('prompt boom');
    },
    createTools: (_e: AgentToolEnv): ChatTool[] => [makeCountTool(countState)],
    sessionStore: store, contextPolicy: 'none', truncateMaxTurns: 0,
    streamReply: false, enableThinking: false, maxIterations: 5, maxTokens: 256,
    persistErrorAsMessage: false
  };
  let deps: AgentDeps = {
    modelPort: port, storage: new DataManagerStorage(),
    filesDirProvider: (): string => '/e', configProvider: (): CloudModelConfig => testConfig()
  };
  let harness = new AgentHarness(spec, deps);
  let threw = false;
  try { await harness.prompt('go'); } catch (e) { threw = true; }
  if (!threw) { failures.push(fail('err-throws', 'prompt should throw on systemPrompt error')); }
  let assistants = store.messages.filter((m: ChatMessage): boolean => m.role === 'assistant');
  if (assistants.length !== 0) {
    failures.push(fail('err-no-placeholder', 'leftover assistant placeholder: ' + assistants.length.toString()));
  }
  if (harness.isBusy) { failures.push(fail('err-busy-reset', 'busy not reset after error')); }
  return failures;
}

// ⑨ 多轮持久化：两轮对话，第二轮 loadHistory 含第一轮
export async function harnessMultiTurnChecks(): Promise<HarnessEvalFailure[]> {
  let failures: HarnessEvalFailure[] = [];
  let store = new MemorySessionStore();
  let countState: CountState = { value: 0 };
  let makePort = (): ScriptedModelPort => new ScriptedModelPort([{ content: '回复', toolCalls: [] }]);
  let spec: AgentSpec = {
    id: 'mt', displayName: 'M', description: '', systemPromptProvider: (): string => 'sys',
    createTools: (_e: AgentToolEnv): ChatTool[] => [makeCountTool(countState)],
    sessionStore: store, contextPolicy: 'none', truncateMaxTurns: 0,
    streamReply: false, enableThinking: false, maxIterations: 5, maxTokens: 256,
    persistErrorAsMessage: false
  };
  let deps: AgentDeps = {
    modelPort: makePort(), storage: new DataManagerStorage(),
    filesDirProvider: (): string => '/m', configProvider: (): CloudModelConfig => testConfig()
  };
  let harness = new AgentHarness(spec, deps);
  await harness.prompt('第一轮');
  await harness.prompt('第二轮');
  let history = store.loadHistory();
  let userMsgs = history.filter((m: ChatMessage): boolean => m.role === 'user');
  if (userMsgs.length !== 2) {
    failures.push(fail('multiturn-users', 'user messages=' + userMsgs.length.toString()));
  }
  if (history.length !== 4) {
    failures.push(fail('multiturn-total', 'total messages=' + history.length.toString()));
  }
  return failures;
}

function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve) => { setTimeout(resolve, ms); });
}

// ⑩ 图片 URI 处理回归（曾把 file://media/... 误剥前缀致 no such file）
export function harnessImageUriChecks(): HarnessEvalFailure[] {
  let failures: HarnessEvalFailure[] = [];
  // datashare URI（相册/相机）必须原样保留，交给 fileIo.open 走 URI 授权
  let datashare = 'file://media/Photo/12/IMG_0001/IMG_0001.jpg';
  if (fileIoOpenTarget(datashare) !== datashare) {
    failures.push(fail('uri-datashare', 'datashare URI altered: ' + fileIoOpenTarget(datashare)));
  }
  // file:/// 三斜杠=真实路径，剥 file:// 前缀得 /storage/...
  let real = 'file:///storage/Users/currentUser/photo.jpg';
  if (fileIoOpenTarget(real) !== '/storage/Users/currentUser/photo.jpg') {
    failures.push(fail('uri-realpath', 'file:/// not stripped: ' + fileIoOpenTarget(real)));
  }
  // 裸路径原样
  let bare = '/data/storage/el2/base/files/x.jpg';
  if (fileIoOpenTarget(bare) !== bare) {
    failures.push(fail('uri-bare', 'bare path altered: ' + fileIoOpenTarget(bare)));
  }
  return failures;
}

export async function runAllHarnessChecks(): Promise<HarnessEvalFailure[]> {
  let all: HarnessEvalFailure[] = [];
  all = all.concat(await harnessStreamChecks());
  all = all.concat(await harnessThinkingChecks());
  all = all.concat(await harnessToolCallChecks());
  all = all.concat(await harnessCancelChecks());
  all = all.concat(await harnessConsistencyChecks());
  all = all.concat(await harnessAuditFailChecks());
  all = all.concat(await harnessBusyChecks());
  all = all.concat(await harnessErrorCleanupChecks());
  all = all.concat(await harnessMultiTurnChecks());
  all = all.concat(harnessImageUriChecks());
  return all;
}
