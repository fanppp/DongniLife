import { ChatMessage } from '../../domain/chat/ChatSessionTypes';
import { CloudModelPort } from '../../ports/model/CloudModelPort';
import { CloudModelConfig } from '../../utils/CloudModelClient';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { AgentConcurrencyPort } from '../../agent-core/runtime/AgentRuntimeTypes';
import { AgentToolFact } from '../../domain/agent/AgentTypes';

// Adapter adapter contracts shared by the Agent targets.
// 铁律：全 App 只有这一套 adapter，主/扩展 Agent 都是实例；会话/记忆/权限相互隔离
// （隔离由各自的 AgentSessionStore/沙箱实现承担，adapter 本体无差别）。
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
  // Canonical RuntimeEvent envelope fields. Adapter projections preserve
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

// finishReason 全集：'stop' | 'tool_terminal' | 'limit' | 'loop_detected' | 'cancelled' | 'error'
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

// 图片附件双形态（§4.4）：uris=本地 URI（UI 边界，adapter 负责 adopt+编码）；
// dataUrls=已编码 jpeg data URL（仅跨 Agent 转发，零重编码零再归档）。
// 显式互斥：同时非空或数组含空串→prompt 直接拒绝。都缺省=纯文本（合法）。
export interface AgentImageAttachments {
  uris?: string[];
  dataUrls?: string[];
  // Actual per-turn originals for persistence; dataUrls remain the model payload.
  originalPaths?: string[];
}

export interface AgentRunResult {
  runId: string;
  agentId: string;
  content: string;
  finishReason: string;
  iterations: number;
  toolCallCount: number;
  reachedLimit: boolean;
  /** 本轮工具调用客观事实（Runtime 采集，不经模型）；业务"是否真完成"以此为准。 */
  toolFacts: AgentToolFact[];
}

export interface AgentTargetDescriptor {
  id: string;
  displayName: string;
  description: string;
}

// Execution target abstraction shared by UI routing and the Runtime adapter.
export interface AgentParentRun { runId: string; traceId: string; userId: string; }

export interface AgentPromptOptions {
  withoutHistory?: boolean;
}

export interface AgentExecutionTarget {
  getDescriptor(): AgentTargetDescriptor;
  getSessionStore(): AgentSessionStore;
  readonly isBusy: boolean;
  prompt(text: string, images?: AgentImageAttachments, runIdPrefix?: string, parent?: AgentParentRun,
    options?: AgentPromptOptions): Promise<AgentRunResult>;
  abort(): void;
  settleCleanup(): Promise<boolean>;
  subscribe?(listener: AgentEventListener): () => void;
}

// —— 会话存储端口（§4.3；会话隔离的实现点） ——
export interface AgentSessionStore {
  loadHistory(): Promise<ChatMessage[]>;
  sessionExists(): boolean;
  adoptImages(uris: string[]): Promise<string[]>;
  discardAdoptedImages?(paths: string[]): Promise<void>;
  appendUser(message: ChatMessage): Promise<void>;
  appendAssistant(message: ChatMessage): Promise<string>;
  updateAssistant(messageId: string, content: string, trace: string[], thinking: string): Promise<void>;
  deleteMessage(messageId: string): Promise<void>;
  updateSummary?(summary: string, untilMessageId: string, count: number): Promise<void>;
  clear?(): Promise<void>;
}

// —— 上下文策略（D6）：主=summary（P2 接线），子=truncate，评测=none ——
export interface AgentTargetSpec {
  id: string;
  displayName: string;
  description: string;
  sessionStore: AgentSessionStore;
}

// —— 依赖注入（§4.1） ——
export interface AgentDeps {
  concurrency?: AgentConcurrencyPort;
  onCleanupBlocked?: (retry: () => Promise<boolean>) => () => void;
  modelPort: CloudModelPort;
  storage: DataManagerStorage;
  filesDirProvider: () => string;
  configProvider: () => CloudModelConfig;
  // 主实例需要：本轮 deepThinking 开关快照（chatDeepThinkingEnabled 现状语义，
  // 轮中 UI 切换不影响本轮）；子实例缺省 false。
  deepThinkingProvider?: () => boolean;
}
