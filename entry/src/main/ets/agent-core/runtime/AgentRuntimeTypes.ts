import { AgentScope } from './AgentScope';
import { AgentPlugin, PluginHost } from './AgentPlugin';
import { ModelPort, ModelToolCall, ModelToolDefinition } from '../ports/AgentPorts';
import { AgentTool, AgentToolContext, AgentToolResult } from '../ports/ToolPort';
import { CheckpointStore } from '../orchestration/CheckpointStore';
import { CancellationToken } from './CancellationToken';
import { RetryPolicy } from '../orchestration/RetryPolicy';
import { RunRecorder } from '../observability/RunRecorder';
import { McpToolCatalog } from '../plugins/mcp/McpProvider';
import { CircuitBreaker } from '../orchestration/CircuitBreaker';
import { AgentSessionMessage, AgentSessionStore } from '../session/AgentSessionTypes';

export type RuntimeMessage = AgentSessionMessage;

export type RuntimeTool = AgentTool;
export type RuntimeToolContext = AgentToolContext;
export type RuntimeToolResult = AgentToolResult;

export type RuntimeSessionPort = AgentSessionStore;

export interface AgentRuntimeSpec {
  systemPrompt: string;
  model: string;
  maxTokens: number;
  temperature: number;
  maxIterations: number;
  stream: boolean;
  tools: RuntimeTool[];
  plugins: AgentPlugin[];
  /** 单次工具执行超时；省略或 ≤0 = 不超时（保持原行为）。超时按失败结果回灌模型，不终结整轮。 */
  toolTimeoutMs?: number;
  /**
   * 允许使用的 MCP 工具名 glob 模式（如 ['*search*']）。省略/空 = 不使用任何 MCP 工具（默认拒绝）。
   * 由各 Agent 在自己的 spec 里声明，新增 Agent 想用 MCP 只加这一行，不改 Runtime。
   */
  mcpTools?: string[];
  presentResult?: (content: string, facts: AgentToolFact[]) => string;
  missingToolPrompt?: (message: string) => string;
  handleDirectRequest?: (context: RuntimeToolContext) => Promise<string | null>;
}

/**
 * 完整拷贝一份 runtime spec（ArkTS 不允许对象 spread）。
 * 这是 spec 字段的唯一拷贝点：给 AgentRuntimeSpec 加字段时在这里补一行即可，
 * 所有需要重建 spec 的地方（adapter 装配 / prepareSpec）都复用它，不会各自漏字段。
 */
export function copyAgentRuntimeSpec(spec: AgentRuntimeSpec): AgentRuntimeSpec {
  return {
    systemPrompt: spec.systemPrompt, model: spec.model, maxTokens: spec.maxTokens, temperature: spec.temperature,
    maxIterations: spec.maxIterations, stream: spec.stream, tools: spec.tools.slice(), plugins: spec.plugins.slice(),
    presentResult: spec.presentResult, handleDirectRequest: spec.handleDirectRequest,
    missingToolPrompt: spec.missingToolPrompt,
    toolTimeoutMs: spec.toolTimeoutMs, mcpTools: spec.mcpTools === undefined ? undefined : spec.mcpTools.slice()
  };
}

export interface AgentRunRequest {
  text: string;
  scope: AgentScope;
  imageDataUrls?: string[];
  imagePaths?: string[];
  withoutHistory?: boolean;
}

/**
 * 本轮一次工具调用的客观事实（由 Runtime 从工具真实返回采集，不经过模型）。
 * 任务"是否真的完成"以这里为准：模型说"已保存"但 toolFacts 里没有对应成功记录 = 假完成。
 */
export interface AgentToolFact {
  toolName: string;
  toolCallId: string;
  success: boolean;
  /** 工具的结构化返回原文（截断），供上层按工具语义判定业务事实。 */
  content: string;
}

export interface AgentRunResult {
  content: string;
  finishReason: string;
  iterations: number;
  toolCallCount: number;
  /** 本轮全部工具调用事实，按发生顺序。 */
  toolFacts: AgentToolFact[];
}

export const FINISH_REASON_LIMIT: string = 'limit';
export const FINISH_REASON_LOOP_DETECTED: string = 'loop_detected';

export function isInconclusiveFinishReason(finishReason: string): boolean {
  return finishReason === FINISH_REASON_LIMIT || finishReason === FINISH_REASON_LOOP_DETECTED;
}

export interface AgentConcurrencyPort {
  acquire(userId: string, agentId: string, cancellation?: CancellationToken,
    operationId?: string, parentOperationId?: string): Promise<() => void>;
}

export interface AgentRuntimeDeps {
  model: ModelPort;
  session: RuntimeSessionPort;
  pluginHost: PluginHost;
  emit(event: RuntimeEvent): void;
  checkpointStore?: CheckpointStore;
  concurrency?: AgentConcurrencyPort;
  onCleanupBlocked?: (retry: () => Promise<boolean>) => () => void;
  retryPolicy?: RetryPolicy;
  recorder?: RunRecorder;
  mcpCatalog?: McpToolCatalog;
  circuitBreaker?: CircuitBreaker;
  modelTimeoutMs?: number;
  eventSinks?: RuntimeEventSink[];
  pauseRequested?: () => boolean;
  eventClock?: RuntimeEventClock;
  checkpointTtlMs?: number;
}

export interface RuntimeEventClock { nowMs(): number; }

export interface RuntimeEventSink {
  onEvent(event: RuntimeEvent): void;
  flush?(scope: AgentScope): Promise<void>;
}

export interface RuntimeEvent {
  kind: string;
  scope: AgentScope;
  eventId?: string;
  seq?: number;
  schemaVersion?: number;
  payloadVersion?: number;
  at?: number;
  traceId?: string;
  spanId?: string;
  parentRunId?: string;
  iteration: number;
  checkpointId?: string;
  toolCallId?: string;
  toolName?: string;
  argumentsText?: string;
  success?: boolean;
  terminal?: boolean;
  durationMs?: number;
  content?: string;
  error?: string;
}

export function withScopeTrace(event: RuntimeEvent): RuntimeEvent {
  return {
    kind: event.kind,
    scope: event.scope,
    eventId: event.eventId,
    seq: event.seq,
    schemaVersion: event.schemaVersion,
    payloadVersion: event.payloadVersion,
    at: event.at,
    traceId: event.traceId === undefined ? event.scope.traceId : event.traceId,
    spanId: event.spanId === undefined ? event.scope.runId + ':span' : event.spanId,
    parentRunId: event.parentRunId === undefined ? event.scope.parentRunId : event.parentRunId,
    iteration: event.iteration,
    checkpointId: event.checkpointId,
    toolCallId: event.toolCallId,
    toolName: event.toolName,
    argumentsText: event.argumentsText,
    success: event.success,
    terminal: event.terminal,
    durationMs: event.durationMs,
    content: event.content,
    error: event.error
  };
}

export function runtimeToolDefinitions(tools: RuntimeTool[]): ModelToolDefinition[] {
  return tools.map((tool: RuntimeTool): ModelToolDefinition => tool.definition);
}

export function toolByName(tools: RuntimeTool[], name: string): RuntimeTool | null {
  for (let i = 0; i < tools.length; i++) {
    if (tools[i].definition.name === name) {
      return tools[i];
    }
  }
  return null;
}
