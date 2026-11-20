import { AgentScope } from './AgentScope';
import { CancellationToken } from './CancellationToken';
import { AgentPlugin, PluginHost } from './AgentPlugin';
import { ModelPort, ModelResponse, ModelToolCall, ModelToolDefinition } from '../ports/AgentPorts';
import { CheckpointStore } from '../orchestration/CheckpointStore';
import { ConcurrencyController } from '../orchestration/ConcurrencyController';
import { RetryPolicy } from '../orchestration/RetryPolicy';
import { RunRecorder } from '../observability/RunRecorder';
import { McpToolCatalog } from '../plugins/mcp/McpProvider';
import { CircuitBreaker } from '../orchestration/CircuitBreaker';

export interface RuntimeMessage {
  role: string;
  content: string;
  imageDataUrls?: string[];
  imagePaths?: string[];
  toolCalls?: ModelToolCall[];
  toolCallId?: string;
}

export interface RuntimeTool {
  definition: ModelToolDefinition;
  execute(callId: string, argumentsText: string, token: CancellationToken,
    context?: RuntimeToolContext): Promise<RuntimeToolResult>;
  setContext?(context: RuntimeToolContext): void;
}

export interface RuntimeToolContext {
  filesDir: string;
  sessionId: string;
  userMessage: string;
  imageDataUrls: string[];
}

export interface RuntimeToolResult {
  content: string;
  success: boolean;
  terminal: boolean;
}

export interface RuntimeSessionPort {
  load(): Promise<RuntimeMessage[]>;
  append(message: RuntimeMessage): Promise<void>;
  replace(messages: RuntimeMessage[]): Promise<void>;
}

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

export interface AgentRuntimeDeps {
  model: ModelPort;
  session: RuntimeSessionPort;
  pluginHost: PluginHost;
  emit(event: RuntimeEvent): void;
  checkpointStore?: CheckpointStore;
  concurrency?: ConcurrencyController;
  retryPolicy?: RetryPolicy;
  recorder?: RunRecorder;
  mcpCatalog?: McpToolCatalog;
  circuitBreaker?: CircuitBreaker;
  modelTimeoutMs?: number;
  eventSinks?: RuntimeEventSink[];
  pauseRequested?: () => boolean;
}

export interface RuntimeEventSink {
  onEvent(event: RuntimeEvent): void;
}

export interface RuntimeEvent {
  kind: string;
  scope: AgentScope;
  eventId?: string;
  seq?: number;
  schemaVersion?: number;
  traceId?: string;
  parentRunId?: string;
  iteration: number;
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
    traceId: event.traceId === undefined ? event.scope.traceId : event.traceId,
    parentRunId: event.parentRunId === undefined ? event.scope.parentRunId : event.parentRunId,
    iteration: event.iteration,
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
