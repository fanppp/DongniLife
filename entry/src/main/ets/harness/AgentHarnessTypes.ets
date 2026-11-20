import { ChatTool } from '../utils/ChatToolRegistry';
import { ChatMessage } from '../pages/chat/ChatSessionTypes';
import { CloudModelConfig, CloudModelPort } from '../utils/CloudModelClient';
import { AppModuleLogger } from '../utils/AppLogger';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';

// Harness adapter contracts shared by the Agent targets.
// 铁律：全 App 只有这一套 harness，主/子 Agent 都是实例；会话/记忆/权限相互隔离
// （隔离由各自的 AgentSessionStore/沙箱实现承担，harness 本体无差别）。
// ArkTS 严格模式：不用索引签名、不用匿名对象字面量；事件=具名 interface +
// kind 字段 + 消费方显式 switch 后 as 窄化（P0 探针已验证可编译）。

// —— 事件 kind 常量（§4.2） ——
export const AGENT_EVENT_START = 'agent_start';
export const AGENT_EVENT_END = 'agent_end';
export const AGENT_EVENT_ERROR = 'agent_error';
export const AGENT_EVENT_RUN_CANCELLED = 'run_cancelled';
export const AGENT_EVENT_TURN_START = 'turn_start';
export const AGENT_EVENT_TURN_END = 'turn_end';
export const AGENT_EVENT_MESSAGE_UPDATE = 'message_update';
export const AGENT_EVENT_THINKING_UPDATE = 'thinking_update';
export const AGENT_EVENT_TOOL_START = 'tool_execution_start';
export const AGENT_EVENT_TOOL_END = 'tool_execution_end';
export const AGENT_EVENT_CONTEXT_COMPRESSED = 'context_compressed';

// 公共基字段（每个事件 interface 显式含这四个字段，不用继承）。
export interface AgentEventBase {
  kind: string;
  agentId: string;
  runId: string;
  at: number;
  // Canonical RuntimeEvent envelope fields. Harness projections preserve
  // these identifiers so audit/telemetry consumers do not need a second key.
  eventId?: string;
  seq?: number;
  schemaVersion?: number;
  payloadVersion?: number;
  traceId?: string;
  spanId?: string;
  parentRunId?: string;
}

export interface AgentStartEvent extends AgentEventBase {
  // 审计订阅者建 record 所需（§4.6：agent_start 时从事件读，不回查 run 内部）
  userMessage: string;
  systemPromptSha256: string;
  model: string;
  registeredTools: string[];
}

// finishReason 全集：'stop' | 'tool_terminal' | 'limit' | 'cancelled' | 'error'
export interface AgentEndEvent extends AgentEventBase {
  content: string;
  finishReason: string;
  iterations: number;
  toolCallCount: number;
  reachedLimit: boolean;
}

export interface AgentErrorEvent extends AgentEventBase {
  message: string;
}

export interface RunCancelledEvent extends AgentEventBase {
}

export interface TurnStartEvent extends AgentEventBase {
}

export interface TurnEndEvent extends AgentEventBase {
  content: string;
}

export interface MessageUpdateEvent extends AgentEventBase {
  delta: string;
}

export interface ThinkingUpdateEvent extends AgentEventBase {
  delta: string;
}

export interface ToolExecutionStartEvent extends AgentEventBase {
  toolCallId: string;
  toolName: string;
  argumentsText: string;
}

export interface ToolExecutionEndEvent extends AgentEventBase {
  toolCallId: string;
  toolName: string;
  argumentsText: string;
  success: boolean;
  terminal: boolean;
  contentPreview: string;
  durationMs: number;
}

export interface ContextCompressedEvent extends AgentEventBase {
  originalEstimatedTokens: number;
  estimatedTokens: number;
  retainedRounds: number;
  summaryUpdated: boolean;
}

export type AgentEvent = AgentStartEvent | AgentEndEvent | AgentErrorEvent |
  RunCancelledEvent | TurnStartEvent | TurnEndEvent | MessageUpdateEvent |
  ThinkingUpdateEvent | ToolExecutionStartEvent | ToolExecutionEndEvent |
  ContextCompressedEvent;

// 订阅者必须同步；异常由 emit 内部隔离（§4.2），绝不影响循环与其他订阅者。
export type AgentEventListener = (event: AgentEvent) => void;

// —— 运行入参/结果 ——

// 图片附件双形态（§4.4）：uris=本地 URI（UI 边界，harness 负责 adopt+编码）；
// dataUrls=已编码 jpeg data URL（仅 ask_sub_agent 转发，零重编码零再归档）。
// 显式互斥：同时非空或数组含空串→prompt 直接拒绝。都缺省=纯文本（合法）。
export interface AgentImageAttachments {
  uris?: string[];
  dataUrls?: string[];
}

export interface AgentRunResult {
  runId: string;
  agentId: string;
  content: string;
  finishReason: string;
  iterations: number;
  toolCallCount: number;
  reachedLimit: boolean;
}

export interface AgentTargetDescriptor {
  id: string;
  displayName: string;
  description: string;
}

// Execution target abstraction shared by UI routing and the Runtime adapter.
export interface AgentExecutionTarget {
  getDescriptor(): AgentTargetDescriptor;
  getSessionStore(): AgentSessionStore;
  readonly isBusy: boolean;
  prompt(text: string, images?: AgentImageAttachments, runIdPrefix?: string): Promise<AgentRunResult>;
  abort(): void;
  subscribe?(listener: AgentEventListener): () => void;
}

// —— 会话存储端口（§4.3；会话隔离的实现点） ——
export interface AgentSessionStore {
  loadHistory(): ChatMessage[];
  sessionExists(): boolean;
  adoptImages(uris: string[]): Promise<string[]>;
  appendUser(message: ChatMessage): void;
  appendAssistant(message: ChatMessage): string;
  updateAssistant(messageId: string, content: string, trace: string[], thinking: string): void;
  deleteMessage(messageId: string): void;
  updateSummary?(summary: string, untilMessageId: string, count: number): void;
  clear?(): void;
}

// —— 上下文策略（D6）：主=summary（P2 接线），子=truncate，评测=none ——
export type AgentContextPolicy = 'summary' | 'truncate' | 'none';

// —— 工具环境（§4.3）：harness 只提供通用环境；子 Agent 的 sandbox/memory 由
// 各自 spec 工厂在 createTools 闭包里自带（隔离在工厂内，harness 不感知沙箱细节，
// 也不反向依赖 agents/）。主实例工具（query_events/ask_sub_agent）用 filesDir 足够。 ——
export interface AgentToolEnv {
  log: AppModuleLogger;
  filesDir: string;
}

// —— 实例配置（差异全在这里，代码路径唯一） ——
export interface AgentSpec {
  id: string;
  displayName: string;
  description: string;
  systemPromptProvider: () => string;
  createTools: (env: AgentToolEnv) => ChatTool[];
  sessionStore: AgentSessionStore;
  contextPolicy: AgentContextPolicy;
  truncateMaxTurns: number;       // truncate 策略的轮数上限（D6/O4：子=40）
  streamReply: boolean;
  enableThinking: boolean;
  maxIterations: number;
  maxTokens: number;
  persistErrorAsMessage: boolean;
}

// —— 依赖注入（§4.1） ——
export interface AgentDeps {
  modelPort: CloudModelPort;
  storage: DataManagerStorage;
  filesDirProvider: () => string;
  configProvider: () => CloudModelConfig;
  // 主实例需要：本轮 deepThinking 开关快照（chatDeepThinkingEnabled 现状语义，
  // 轮中 UI 切换不影响本轮）；子实例缺省 false。
  deepThinkingProvider?: () => boolean;
}
