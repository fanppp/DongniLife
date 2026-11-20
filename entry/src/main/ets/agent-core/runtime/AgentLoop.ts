import { AgentPluginContext, PluginHost } from './AgentPlugin';
import { CancellationToken } from './CancellationToken';
import {
  AgentRuntimeSpec,
  AgentRunResult,
  RuntimeEvent,
  RuntimeMessage,
  RuntimeToolResult,
  RuntimeToolContext,
  toolByName,
  runtimeToolDefinitions
} from './AgentRuntimeTypes';
import { ModelPort, ModelResponse } from '../ports/AgentPorts';
import { CheckpointStore, NoopCheckpointStore } from '../orchestration/CheckpointStore';
import { RetryPolicy, withRetry } from '../orchestration/RetryPolicy';
import { RunRecorder } from '../observability/RunRecorder';
import { ModelRequest } from '../ports/AgentPorts';
import { CircuitBreaker } from '../orchestration/CircuitBreaker';
import { withTimeout } from '../orchestration/Timeout';

export interface AgentLoopDeps {
  model: ModelPort;
  emit(event: RuntimeEvent): void;
  pluginHost: PluginHost;
  checkpointStore?: CheckpointStore;
  retryPolicy?: RetryPolicy;
  recorder?: RunRecorder;
  circuitBreaker?: CircuitBreaker;
  modelTimeoutMs?: number;
  pauseRequested?: () => boolean;
}

export class AgentPausedError extends Error {
  constructor() {
    super('Agent run paused at checkpoint.');
    this.name = 'AgentPausedError';
  }
}

export class AgentLoop {
  private deps: AgentLoopDeps;

  constructor(deps: AgentLoopDeps) {
    this.deps = deps;
  }

  async run(messages: RuntimeMessage[], spec: AgentRuntimeSpec,
    pluginContext: AgentPluginContext, token: CancellationToken,
    toolContext: RuntimeToolContext): Promise<AgentRunResult> {
    let context = messages.slice();
    let finalContent = '';
    let toolCallCount = 0;
    let finishReason = 'stop';
    let iterations = 0;
    for (iterations = 1; iterations <= spec.maxIterations; iterations++) {
      token.throwIfCancelled();
      if (this.deps.pauseRequested !== undefined && this.deps.pauseRequested()) {
        this.deps.emit({ kind: 'run_paused', scope: pluginContext.scope, iteration: iterations - 1 });
        throw new AgentPausedError();
      }
      this.deps.emit({ kind: 'turn_start', scope: pluginContext.scope, iteration: iterations });
      let response = await this.request(context, spec, token, pluginContext.scope, iterations);
      finalContent = response.content;
      context.push({ role: 'assistant', content: response.content, toolCalls: response.toolCalls.slice() });
      if (response.toolCalls.length === 0) {
        finishReason = response.finishReason.length > 0 ? response.finishReason : 'stop';
        break;
      }
      let shouldTerminate = false;
      for (let i = 0; i < response.toolCalls.length; i++) {
        token.throwIfCancelled();
        let rawCall = response.toolCalls[i];
        let call = await this.deps.pluginHost.beforeToolCall({
          toolCallId: rawCall.id,
          toolName: rawCall.name,
          argumentsText: rawCall.argumentsText
        }, pluginContext);
        toolCallCount += 1;
        this.deps.emit({ kind: 'tool_start', scope: pluginContext.scope, iteration: iterations,
          toolCallId: call.toolCallId, toolName: call.toolName, argumentsText: call.argumentsText });
        let tool = toolByName(spec.tools, call.toolName);
        let result: RuntimeToolResult;
        if (tool === null) {
          result = { content: 'Unknown tool: ' + call.toolName, success: false, terminal: true };
        } else {
          result = await tool.execute(call.toolCallId, call.argumentsText, token, toolContext);
        }
        let output: RuntimeToolResult = await this.deps.pluginHost.afterToolCall(call, result, pluginContext);
        context.push({ role: 'tool', content: output.content, toolCallId: call.toolCallId });
        this.deps.emit({ kind: 'tool_end', scope: pluginContext.scope, iteration: iterations,
          toolCallId: call.toolCallId, toolName: call.toolName, argumentsText: call.argumentsText,
          content: output.content, success: output.success, terminal: output.terminal, durationMs: 0 });
        if (output.terminal) {
          shouldTerminate = true;
        }
      }
      this.deps.emit({ kind: 'turn_end', scope: pluginContext.scope, iteration: iterations });
      await this.saveCheckpoint(context, pluginContext.scope, iterations, toolCallCount, finishReason);
      if (this.deps.pauseRequested !== undefined && this.deps.pauseRequested()) {
        this.deps.emit({ kind: 'run_paused', scope: pluginContext.scope, iteration: iterations });
        throw new AgentPausedError();
      }
      if (shouldTerminate) {
        finishReason = 'tool_terminal';
        break;
      }
    }
    if (iterations > spec.maxIterations) {
      iterations = spec.maxIterations;
      finishReason = 'limit';
    }
    return { content: finalContent, finishReason: finishReason, iterations: iterations, toolCallCount: toolCallCount };
  }

  private async saveCheckpoint(messages: RuntimeMessage[], scope: AgentPluginContext['scope'],
    iteration: number, toolCallCount: number, finishReason: string): Promise<void> {
    let store = this.deps.checkpointStore === undefined ? new NoopCheckpointStore() : this.deps.checkpointStore;
    try {
      await store.save({
        schemaVersion: 1,
        checkpointId: scope.runId + '-iteration-' + iteration.toString(),
        agentId: scope.agentId,
        scopeNamespace: scope.sessionNamespace,
        runId: scope.runId,
        iteration: iteration,
        messages: messages.slice(),
        toolCallCount: toolCallCount,
        finishReason: finishReason,
        createdAt: new Date().getTime()
      }, scope);
    } catch (error) {
      this.deps.emit({ kind: 'checkpoint_error', scope: scope, iteration: iteration,
        error: (error as Error).message });
    }
  }

  private async request(messages: RuntimeMessage[], spec: AgentRuntimeSpec,
    token: CancellationToken, scope: AgentPluginContext['scope'], iteration: number): Promise<ModelResponse> {
    token.throwIfCancelled();
    let request = {
      model: spec.model,
      messages: messages,
      tools: runtimeToolDefinitions(spec.tools),
      maxTokens: spec.maxTokens,
      temperature: spec.temperature
    };
    if (!spec.stream) {
      let operation = (): Promise<ModelResponse> => this.deps.retryPolicy === undefined ?
        this.deps.model.complete(request) : withRetry(() => this.deps.model.complete(request), this.deps.retryPolicy);
      let timedOperation = (): Promise<ModelResponse> => this.deps.modelTimeoutMs === undefined ? operation() :
        withTimeout(operation, this.deps.modelTimeoutMs, 'Model completion timed out.',
          (): void => this.deps.model.cancel());
      let response = await (this.deps.circuitBreaker === undefined ? timedOperation() :
        this.deps.circuitBreaker.execute(timedOperation));
      if (this.deps.recorder !== undefined) {
        await this.deps.recorder.record({ sequence: iteration, request: request as ModelRequest,
          response: response }, scope);
      }
      return response;
    }
    let streamed = '';
    let streamOperation = (): Promise<ModelResponse> => this.deps.model.stream(request, {
      onContentDelta: (delta: string): void => {
        streamed += delta;
        this.deps.emit({ kind: 'message_update', scope: scope, iteration: iteration, content: delta });
      }
    });
    // Streaming retries can duplicate deltas and corrupt UI/recording state. Retry only complete calls
    // until the provider exposes an attempt-scoped resumable stream contract.
    let streamedOperation = (): Promise<ModelResponse> => streamOperation();
    let timedStream = (): Promise<ModelResponse> => this.deps.modelTimeoutMs === undefined ? streamedOperation() :
      withTimeout(streamedOperation, this.deps.modelTimeoutMs, 'Model stream timed out.',
        (): void => this.deps.model.cancel());
    let response = await (this.deps.circuitBreaker === undefined ? timedStream() :
      this.deps.circuitBreaker.execute(timedStream));
    if (streamed.length > 0) {
      response.content = streamed;
    }
    if (this.deps.recorder !== undefined) {
      await this.deps.recorder.record({ sequence: iteration, request: request as ModelRequest,
        response: response }, scope);
    }
    return response;
  }
}
