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
}

export interface AgentRunRequest {
  text: string;
  scope: AgentScope;
  imageDataUrls?: string[];
  imagePaths?: string[];
}

export interface AgentRunResult {
  content: string;
  finishReason: string;
  iterations: number;
  toolCallCount: number;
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
