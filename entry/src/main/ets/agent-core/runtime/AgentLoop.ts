import { AgentPluginContext, PluginHost } from './AgentPlugin';
import { CancellationToken, RunCancellationToken } from './CancellationToken';
import { LOOP_CALL_BLOCKED_MESSAGE, LoopGuard } from './LoopGuard';
import {
  AgentRuntimeSpec,
  AgentRunResult,
  AgentToolFact,
  FINISH_REASON_LOOP_DETECTED,
  RuntimeEvent,
  RuntimeMessage,
  RuntimeTool,
  RuntimeToolResult,
  RuntimeToolContext,
  toolByName,
  runtimeToolDefinitions
} from './AgentRuntimeTypes';
import { ModelPort, ModelResponse } from '../ports/AgentPorts';
import { AgentCheckpoint, CheckpointStore, DEFAULT_CHECKPOINT_TTL_MS } from '../orchestration/CheckpointStore';
import { RetryPolicy, withRetry } from '../orchestration/RetryPolicy';
import { RunRecorder } from '../observability/RunRecorder';
import { ModelRequest } from '../ports/AgentPorts';
import { CircuitBreaker } from '../orchestration/CircuitBreaker';
import { withTimeout } from '../orchestration/Timeout';

/** 事实账本里单条工具返回的截断长度：够判定 ok/record.id 等业务字段，不撑爆结果对象。 */
const TOOL_FACT_CONTENT_MAX: number = 4096;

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
  checkpointNow?: () => number;
  checkpointTtlMs?: number;
}

export class AgentPausedError extends Error {
  readonly checkpointId: string;
  constructor(checkpointId: string) {
    super('Agent run paused at checkpoint.');
    this.name = 'AgentPausedError';
    this.checkpointId = checkpointId;
  }
}

export class AgentLoop {
  private deps: AgentLoopDeps;
  private pendingModelWork: Promise<void>[] = [];

  constructor(deps: AgentLoopDeps) {
    this.deps = deps;
  }

  async drainModelWork(): Promise<void> {
    while (this.pendingModelWork.length > 0) await Promise.all(this.pendingModelWork.slice());
  }

  private trackModelWork<T>(work: Promise<T>): Promise<T> {
    let settled = work.then((): void => {}, (_error: Error): void => {});
    this.pendingModelWork.push(settled);
    settled.then((): void => {
      this.pendingModelWork = this.pendingModelWork.filter((item: Promise<void>): boolean => item !== settled);
    });
    return work;
  }

  async run(messages: RuntimeMessage[], spec: AgentRuntimeSpec,
    pluginContext: AgentPluginContext, token: CancellationToken,
    toolContext: RuntimeToolContext, checkpoint?: AgentCheckpoint): Promise<AgentRunResult> {
    if (!Number.isSafeInteger(spec.maxIterations) || spec.maxIterations < 1) {
      throw new Error('Invalid agent runtime spec: maxIterations must be a positive integer.');
    }
    let context = messages.slice();
    let finalContent = '';
    let toolCallCount = checkpoint === undefined ? 0 : checkpoint.toolCallCount;
    // 任务事实账本：只记工具真实返回，不信模型文本。resume 时从 checkpoint 后重新累计。
    let toolFacts: AgentToolFact[] = [];
    let guard = new LoopGuard();
    let finishReason = 'stop';
    let iterations = 0;
    let firstIteration = checkpoint === undefined ? 1 : checkpoint.iteration + 1;
    for (iterations = firstIteration; iterations <= spec.maxIterations; iterations++) {
      token.throwIfCancelled();
      if (this.deps.pauseRequested !== undefined && this.deps.pauseRequested()) {
        let checkpointId = await this.saveCheckpoint(context, pluginContext.scope, iterations - 1, toolCallCount, finishReason);
        token.throwIfCancelled();
        if (checkpointId === null) throw new Error('Cannot pause without a saved checkpoint.');
        this.deps.emit({ kind: 'run_paused', scope: pluginContext.scope, iteration: iterations - 1, checkpointId: checkpointId });
        throw new AgentPausedError(checkpointId);
      }
      this.deps.emit({ kind: 'turn_start', scope: pluginContext.scope, iteration: iterations });
      let response = await this.request(context, spec, token, pluginContext.scope, iterations);
      if (!checkpoint && iterations === 1 && toolCallCount === 0 && !response.toolCalls.length && spec.missingToolPrompt) {
        const prompt = spec.missingToolPrompt(toolContext.userMessage);
        if (prompt) {
          token.throwIfCancelled();
          const retry = context.slice();
          retry.push({ role: 'user', content: prompt });
          response = await this.request(retry, spec, token, pluginContext.scope, iterations);
          if (!response.toolCalls.length) response.content = '本次未提交规划，请检查目的地和日期后重试。';
        }
      }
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
        token.throwIfCancelled();
        toolCallCount += 1;
        this.deps.emit({ kind: 'tool_start', scope: pluginContext.scope, iteration: iterations,
          toolCallId: call.toolCallId, toolName: call.toolName, argumentsText: call.argumentsText });
        let tool = toolByName(spec.tools, call.toolName);
        let result: RuntimeToolResult;
        let blocked = tool !== null && guard.shouldBlock(call.toolName, call.argumentsText);
        if (tool === null) {
          result = { content: 'Unknown tool: ' + call.toolName, success: false, terminal: false };
        } else if (blocked) {
          result = { content: LOOP_CALL_BLOCKED_MESSAGE, success: false, terminal: false };
          this.deps.emit({ kind: 'tool_blocked', scope: pluginContext.scope, iteration: iterations,
            toolCallId: call.toolCallId, toolName: call.toolName, argumentsText: call.argumentsText });
        } else {
          // 工具异常/超时不终结整轮：作为失败结果回灌模型，由模型决定澄清提问或换路。
          try {
            result = await this.executeTool(tool, call.toolCallId, call.argumentsText, token, toolContext, spec);
          } catch (error) {
            token.throwIfCancelled();
            result = { content: '工具执行失败：' + (error as Error).message +
              '。不要直接向用户报错终止；若信息缺失请向用户提问澄清，否则说明情况并给出替代方案。',
              success: false, terminal: false };
          }
        }
        token.throwIfCancelled();
        let output: RuntimeToolResult = await this.deps.pluginHost.afterToolCall(call, result, pluginContext);
        token.throwIfCancelled();
        context.push({ role: 'tool', content: output.content, toolCallId: call.toolCallId });
        // 事实账本：记 afterToolCall 之后的最终返回（插件改写也算最终事实）。
        toolFacts.push({ toolName: call.toolName, toolCallId: call.toolCallId,
          success: output.success, content: TOOL_FACT_CONTENT_MAX < output.content.length ?
            output.content.substring(0, TOOL_FACT_CONTENT_MAX) : output.content });
        if (blocked) guard.recordBlocked();
        else guard.recordResult(call.toolName, call.argumentsText, output.success, output.content);
        this.deps.emit({ kind: 'tool_end', scope: pluginContext.scope, iteration: iterations,
          toolCallId: call.toolCallId, toolName: call.toolName, argumentsText: call.argumentsText,
          content: output.content, success: output.success, terminal: output.terminal, durationMs: 0 });
        if (output.terminal) {
          shouldTerminate = true;
          break;
        }
      }
      this.deps.emit({ kind: 'turn_end', scope: pluginContext.scope, iteration: iterations });
      if (shouldTerminate) {
        finishReason = 'tool_terminal';
        break;
      }
      if (guard.endIteration()) {
        finishReason = FINISH_REASON_LOOP_DETECTED;
        this.deps.emit({ kind: 'run_loop_detected', scope: pluginContext.scope, iteration: iterations });
        break;
      }
      let checkpointId = await this.saveCheckpoint(context, pluginContext.scope, iterations, toolCallCount, finishReason);
      token.throwIfCancelled();
      if (this.deps.pauseRequested !== undefined && this.deps.pauseRequested()) {
        if (checkpointId === null) throw new Error('Cannot pause without a saved checkpoint.');
        this.deps.emit({ kind: 'run_paused', scope: pluginContext.scope, iteration: iterations, checkpointId: checkpointId });
        throw new AgentPausedError(checkpointId);
      }
    }
    if (iterations > spec.maxIterations) {
      iterations = spec.maxIterations;
      finishReason = 'limit';
    }
    return { content: finalContent, finishReason: finishReason, iterations: iterations, toolCallCount: toolCallCount,
      toolFacts: toolFacts };
  }

  /**
   * 工具级超时：用子 token 包一层，超时就 cancel 它（工具内部 throwIfCancelled 会中断），
   * 外层 token 不受影响。超时抛错由调用方转成失败结果回灌模型，不终结整轮。
   */
  private async executeTool(tool: RuntimeTool, callId: string, argumentsText: string, token: CancellationToken,
    toolContext: RuntimeToolContext, spec: AgentRuntimeSpec): Promise<RuntimeToolResult> {
    // 工具自己声明的时限优先：长时间运行的工具（如操作手机设备）可设为 ≤0 表示不受工具级超时限制。
    let timeoutMs = tool.timeoutMs !== undefined ? tool.timeoutMs :
      (spec.toolTimeoutMs === undefined ? 0 : spec.toolTimeoutMs);
    if (timeoutMs <= 0) return tool.execute(callId, argumentsText, token, toolContext);
    let toolToken = new RunCancellationToken();
    let unsubscribe = token.onCancel((): void => toolToken.cancel());
    try {
      return await withTimeout((): Promise<RuntimeToolResult> => tool.execute(callId, argumentsText, toolToken, toolContext),
        timeoutMs, '工具执行超时（' + timeoutMs.toString() + 'ms）', (): void => toolToken.cancel());
    } finally { unsubscribe(); }
  }

  private async saveCheckpoint(messages: RuntimeMessage[], scope: AgentPluginContext['scope'],
    iteration: number, toolCallCount: number, finishReason: string): Promise<string | null> {
    let store = this.deps.checkpointStore;
    if (store === undefined) return null;
    let checkpointId = scope.runId + '-iteration-' + iteration.toString();
    try {
      let now = this.deps.checkpointNow === undefined ? new Date().getTime() : this.deps.checkpointNow();
      let ttl = this.deps.checkpointTtlMs === undefined ? DEFAULT_CHECKPOINT_TTL_MS : this.deps.checkpointTtlMs;
      if (!Number.isSafeInteger(now) || now < 0 || !Number.isSafeInteger(ttl) || ttl < 1 ||
        !Number.isSafeInteger(now + ttl)) throw new Error('invalid checkpoint lifetime');
      await store.save({
        schemaVersion: 1,
        checkpointId: checkpointId,
        agentId: scope.agentId,
        scopeNamespace: scope.sessionNamespace,
        runId: scope.runId,
        iteration: iteration,
        messages: messages.slice(),
        toolCallCount: toolCallCount,
        finishReason: finishReason,
        createdAt: now,
        expiresAt: now + ttl
      }, scope);
      return checkpointId;
    } catch (error) {
      this.deps.emit({ kind: 'checkpoint_error', scope: scope, iteration: iteration,
        error: (error as Error).message });
      return null;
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
      let retryCancellation = new RunCancellationToken();
      let unsubscribe = token.onCancel((): void => retryCancellation.cancel());
      let invoke = (): Promise<ModelResponse> => this.trackModelWork(this.deps.model.complete(request));
      let operation = (): Promise<ModelResponse> => this.deps.retryPolicy === undefined ?
        invoke() : withRetry(invoke, this.deps.retryPolicy,
          retryCancellation);
      let timedOperation = (): Promise<ModelResponse> => this.deps.modelTimeoutMs === undefined ? operation() :
        withTimeout(operation, this.deps.modelTimeoutMs, 'Model completion timed out.',
          (): void => { retryCancellation.cancel(); this.deps.model.cancel(); });
      let response: ModelResponse;
      try {
        response = await (this.deps.circuitBreaker === undefined ? timedOperation() :
          this.deps.circuitBreaker.execute(timedOperation));
        token.throwIfCancelled();
      } finally { unsubscribe(); }
      if (this.deps.recorder !== undefined) {
        await this.deps.recorder.record({ sequence: iteration, request: request as ModelRequest,
          response: response }, scope);
      }
      return response;
    }
    let streamed = '';
    let streamExpired = false;
    let streamOperation = (): Promise<ModelResponse> => this.trackModelWork(this.deps.model.stream(request, {
      onContentDelta: (delta: string): void => {
        if (token.isCancelled || streamExpired) return;
        streamed += delta;
        this.deps.emit({ kind: 'message_update', scope: scope, iteration: iteration, content: delta });
      }
    }));
    // Streaming retries can duplicate deltas and corrupt UI/recording state. Retry only complete calls
    // until the provider exposes an attempt-scoped resumable stream contract.
    let streamedOperation = (): Promise<ModelResponse> => streamOperation();
    let timedStream = (): Promise<ModelResponse> => this.deps.modelTimeoutMs === undefined ? streamedOperation() :
      withTimeout(streamedOperation, this.deps.modelTimeoutMs, 'Model stream timed out.',
        (): void => { streamExpired = true; this.deps.model.cancel(); });
    let response = await (this.deps.circuitBreaker === undefined ? timedStream() :
      this.deps.circuitBreaker.execute(timedStream));
    token.throwIfCancelled();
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
