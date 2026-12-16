import { AgentScope } from './AgentScope';
import { AgentPluginContext, PluginHost } from './AgentPlugin';
import { RunCancellationToken } from './CancellationToken';
import { RunController } from './RunController';
import { AgentContextComposer } from '../context/AgentContextComposer';
import { AgentLoop, AgentPausedError } from './AgentLoop';
import {
  AgentRunRequest,
  AgentRunResult,
  AgentRuntimeDeps,
  AgentRuntimeSpec,
  copyAgentRuntimeSpec,
  RuntimeTool,
  RuntimeEvent,
  RuntimeMessage,
  withScopeTrace
} from './AgentRuntimeTypes';
import { RuntimeToolContext } from './AgentRuntimeTypes';
import { stableTextHash } from '../observability/RunRecorder';
import { AgentCheckpoint, DEFAULT_CHECKPOINT_TTL_MS } from '../orchestration/CheckpointStore';
import { ManagedEventClock, ManagedEventGate, ManagedEventOperation } from './ManagedEventGate';
import { mcpToolAllowed } from '../plugins/mcp/McpToolPolicy';

class RuntimeGateOperation implements ManagedEventOperation {
  readonly operationId: string;
  readonly traceId: string;
  readonly parentOperationId: string | undefined;
  private readonly active: () => boolean;
  constructor(scope: AgentScope, active: () => boolean) {
    this.operationId = scope.runId; this.traceId = scope.traceId;
    this.parentOperationId = scope.parentRunId ? scope.parentRunId : undefined;
    this.active = active;
  }
  acceptsEvents(): boolean { return this.active(); }
}

interface RecoverableRuntimeCleanup {
  scope: AgentScope;
  workDrained: boolean;
  modelDrained: boolean;
  resourcesDrained: boolean;
}

export class AgentRuntime {
  private deps: AgentRuntimeDeps;
  private loop: AgentLoop;
  private contextComposer: AgentContextComposer;
  private controller: RunController = new RunController();
  private eventGeneration: number = 0;
  private eventGate: ManagedEventGate<RuntimeEvent> | null = null;
  private pauseRequested: boolean = false;
  private resumeLoading: boolean = false;
  private resumeCancelled: boolean = false;
  private consumedCheckpoints: string[] = [];
  private recoverableCleanup: RecoverableRuntimeCleanup | null = null;
  private recoveryPromise: Promise<boolean> | null = null;
  private unregisterRecovery: (() => void) | null = null;

  constructor(deps: AgentRuntimeDeps, maxMessages: number = 80) {
    this.deps = deps;
    this.loop = new AgentLoop({ model: deps.model, emit: (_event: RuntimeEvent): void => {}, pluginHost: deps.pluginHost,
      checkpointStore: deps.checkpointStore, retryPolicy: deps.retryPolicy, recorder: deps.recorder,
      circuitBreaker: deps.circuitBreaker, modelTimeoutMs: deps.modelTimeoutMs,
      pauseRequested: (): boolean => this.controller.pauseRequested });
    this.contextComposer = new AgentContextComposer({ maxMessages: maxMessages });
  }

  get isRunning(): boolean {
    return this.resumeLoading || this.controller.isRunning;
  }

  async retryResourceCleanup(): Promise<boolean> {
    if (this.recoveryPromise !== null) { await this.recoveryPromise; return false; }
    let cleanup = this.recoverableCleanup;
    if (cleanup === null) return false;
    this.recoveryPromise = this.retryCleanup(cleanup);
    try { return await this.recoveryPromise; } finally { this.recoveryPromise = null; }
  }

  hasPendingCleanup(): boolean { return this.recoverableCleanup !== null || this.recoveryPromise !== null; }

  private async retryCleanup(cleanup: RecoverableRuntimeCleanup): Promise<boolean> {
    if (!cleanup.workDrained) { await this.loop.drainModelWork(); cleanup.workDrained = true; }
    if (!cleanup.modelDrained) {
      if (this.deps.model.drain !== undefined) await this.deps.model.drain();
      cleanup.modelDrained = true;
    }
    if (!cleanup.resourcesDrained) { await cleanup.scope.resources.retryDispose(); cleanup.resourcesDrained = true; }
    if (this.recoverableCleanup !== cleanup) return false;
    this.recoverableCleanup = null;
    if (this.unregisterRecovery !== null) {
      let unregister = this.unregisterRecovery;
      this.unregisterRecovery = null;
      try { unregister(); } catch (_error) {}
    }
    this.controller.finish();
    return true;
  }

  setEventSink(sink: (event: RuntimeEvent) => void): void {
    this.deps.emit = sink;
  }

  async prompt(request: AgentRunRequest, spec: AgentRuntimeSpec): Promise<AgentRunResult> {
    if (this.resumeLoading) throw new Error('Agent is already running.');
    this.controller.begin();
    let token = new RunCancellationToken();
    this.controller.attachToken(token);
    this.startEventGate(request.scope, token);
    try {
      let permit = this.deps.concurrency === undefined ? null :
        await this.deps.concurrency.acquire(request.scope.userId, request.scope.agentId, token,
          request.scope.runId, request.scope.parentRunId);
      this.controller.attachPermit(permit);
      token.throwIfCancelled();
    } catch (error) {
      this.closeEventGate();
      this.controller.finish();
      throw error as Error;
    }
    let context: AgentPluginContext = { scope: request.scope, cancellation: token };
    try {
      if (this.deps.model.beginRun !== undefined) this.deps.model.beginRun(request.scope.runId);
      let effectiveSpec = await this.prepareSpec(spec, request.scope);
      token.throwIfCancelled();
      let input = await this.deps.pluginHost.beforeRun({ text: request.text, messages: [] }, context);
      token.throwIfCancelled();
      let history = request.withoutHistory === true ? [] : await this.deps.session.load();
      token.throwIfCancelled();
      let userMessage: RuntimeMessage = { role: 'user', content: input.text,
        imageDataUrls: request.imageDataUrls === undefined ? [] : request.imageDataUrls.slice(),
        imagePaths: request.imagePaths === undefined ? [] : request.imagePaths.slice() };
      let toolContext: RuntimeToolContext = {
        filesDir: request.scope.sessionNamespace,
        sessionId: request.scope.sessionId ?? request.scope.sessionNamespace,
        userMessage: input.text, runId: request.scope.runId, traceId: request.scope.traceId, userId: request.scope.userId,
          imageDataUrls: request.imageDataUrls === undefined ? [] : request.imageDataUrls.slice(),
          imagePaths: request.imagePaths === undefined ? [] : request.imagePaths.slice()
      };
      for (let i = 0; i < effectiveSpec.tools.length; i++) {
        if (effectiveSpec.tools[i].setContext !== undefined) {
          effectiveSpec.tools[i].setContext!(toolContext);
        }
      }
      await this.deps.session.append(userMessage);
      token.throwIfCancelled();
      let messages = await this.contextComposer.compose(spec.systemPrompt, history, [userMessage],
        request.scope, context, async (items: RuntimeMessage[], pluginContext: AgentPluginContext): Promise<RuntimeMessage[]> => {
          let result = await this.deps.pluginHost.beforeContext(items as Object[], pluginContext);
          return result as RuntimeMessage[];
        });
      const direct = effectiveSpec.handleDirectRequest === undefined || userMessage.imageDataUrls?.length > 0 ? null :
        await effectiveSpec.handleDirectRequest(toolContext);
      let result: AgentRunResult = direct === null ? await this.loop.run(messages, effectiveSpec, context, token, toolContext) :
        { content: direct, finishReason: 'stop', iterations: 0, toolCallCount: 0, toolFacts: [] };
      token.throwIfCancelled();
      if (direct === null && effectiveSpec.presentResult !== undefined) result.content = effectiveSpec.presentResult(result.content, result.toolFacts);
      await this.deps.session.append({ role: 'assistant', content: result.content });
      token.throwIfCancelled();
      await this.deps.pluginHost.afterRun(result as Object, context);
      await this.finishRecorder(request, result);
      return result;
    } catch (error) {
      if (!(error instanceof AgentPausedError)) {
        await this.failRecorder(error as Error, request.scope);
        await this.deps.pluginHost.onError(error as Error, context);
      }
      throw error;
    } finally {
      await this.cleanup(context, request.scope);
    }
  }

  // Migration API for callers that already own transcript/placeholder persistence
  // (the current main chat path). It still uses the same loop, plugins and resource scope.
  async runPrepared(messages: RuntimeMessage[], request: AgentRunRequest,
    spec: AgentRuntimeSpec, checkpoint?: AgentCheckpoint): Promise<AgentRunResult> {
    if (this.resumeLoading && checkpoint === undefined) throw new Error('Agent is already running.');
    this.controller.begin();
    let token = new RunCancellationToken();
    this.controller.attachToken(token);
    this.startEventGate(request.scope, token);
    try {
      let permit = this.deps.concurrency === undefined ? null :
        await this.deps.concurrency.acquire(request.scope.userId, request.scope.agentId, token,
          request.scope.runId, request.scope.parentRunId);
      this.controller.attachPermit(permit);
      token.throwIfCancelled();
    } catch (error) {
      this.closeEventGate();
      this.controller.finish();
      throw error as Error;
    }
    let context: AgentPluginContext = { scope: request.scope, cancellation: token };
    try {
      if (this.deps.model.beginRun !== undefined) this.deps.model.beginRun(request.scope.runId);
      let effectiveSpec = await this.prepareSpec(spec, request.scope);
      token.throwIfCancelled();
      let toolContext: RuntimeToolContext = {
        filesDir: request.scope.sessionNamespace,
        sessionId: request.scope.sessionId ?? request.scope.sessionNamespace,
        userMessage: request.text, runId: request.scope.runId, traceId: request.scope.traceId, userId: request.scope.userId,
          imageDataUrls: request.imageDataUrls === undefined ? [] : request.imageDataUrls.slice(),
          imagePaths: request.imagePaths === undefined ? [] : request.imagePaths.slice()
      };
      for (let i = 0; i < effectiveSpec.tools.length; i++) {
        if (effectiveSpec.tools[i].setContext !== undefined) {
          effectiveSpec.tools[i].setContext!(toolContext);
        }
      }
      let result = await this.loop.run(messages, effectiveSpec, context, token, toolContext, checkpoint);
      token.throwIfCancelled();
      await this.deps.pluginHost.afterRun(result as Object, context);
      await this.finishRecorder(request, result);
      return result;
    } catch (error) {
      if (!(error instanceof AgentPausedError)) {
        await this.failRecorder(error as Error, request.scope);
        await this.deps.pluginHost.onError(error as Error, context);
      }
      throw error as Error;
    } finally {
      await this.cleanup(context, request.scope);
    }
  }

  async resume(checkpointId: string, request: AgentRunRequest,
    spec: AgentRuntimeSpec): Promise<AgentRunResult> {
    if (this.deps.checkpointStore === undefined) {
      throw new Error('Checkpoint store is not configured.');
    }
    if (this.resumeLoading || this.controller.isRunning) throw new Error('Agent is already running.');
    let key = JSON.stringify([request.scope.agentId, request.scope.sessionNamespace, checkpointId]);
    if (this.consumedCheckpoints.indexOf(key) >= 0) throw new Error('Checkpoint has already been resumed.');
    this.resumeLoading = true;
    this.resumeCancelled = false;
    try {
      let checkpoint = await this.deps.checkpointStore.load(checkpointId, request.scope);
      if (this.resumeCancelled) throw new Error('Agent run cancelled.');
      if (checkpoint === null) throw new Error('Checkpoint not found: ' + checkpointId);
      if (checkpoint.schemaVersion !== 1 || checkpoint.checkpointId !== checkpointId ||
        checkpoint.agentId !== request.scope.agentId || checkpoint.scopeNamespace !== request.scope.sessionNamespace) {
        throw new Error('Checkpoint scope or version mismatch: ' + checkpointId);
      }
      if (!Number.isSafeInteger(spec.maxIterations) || spec.maxIterations < 1 ||
        !Number.isSafeInteger(checkpoint.iteration) || checkpoint.iteration < 0 ||
        checkpoint.iteration >= spec.maxIterations || !Number.isSafeInteger(checkpoint.toolCallCount) ||
        checkpoint.toolCallCount < 0 || !Array.isArray(checkpoint.messages)) {
        throw new Error('Invalid checkpoint state: ' + checkpointId);
      }
      let ttl = this.deps.checkpointTtlMs === undefined ? DEFAULT_CHECKPOINT_TTL_MS : this.deps.checkpointTtlMs;
      let now = this.deps.eventClock === undefined ? new Date().getTime() : this.deps.eventClock.nowMs();
      let maximumExpiry = checkpoint.createdAt + ttl;
      let expiresAt = checkpoint.expiresAt === undefined ? maximumExpiry : checkpoint.expiresAt;
      if (!Number.isSafeInteger(ttl) || ttl < 1 || !Number.isSafeInteger(now) || now < 0 ||
        !Number.isSafeInteger(checkpoint.createdAt) || checkpoint.createdAt < 0 || checkpoint.createdAt > now ||
        !Number.isSafeInteger(maximumExpiry) || !Number.isSafeInteger(expiresAt) || expiresAt <= checkpoint.createdAt ||
        now >= Math.min(expiresAt, maximumExpiry)) {
        throw new Error('Checkpoint expired or has invalid lifetime: ' + checkpointId);
      }
      let pendingToolIds: string[] = [];
      for (let i = 0; i < checkpoint.messages.length; i++) {
        let message = checkpoint.messages[i];
        if (message === null || typeof message !== 'object' || typeof message.role !== 'string' ||
          message.role.length === 0 || typeof message.content !== 'string') {
          throw new Error('Invalid checkpoint message: ' + checkpointId);
        }
        if (message.role === 'tool') {
          let index = typeof message.toolCallId === 'string' ? pendingToolIds.indexOf(message.toolCallId) : -1;
          if (index < 0) throw new Error('Invalid checkpoint tool result: ' + checkpointId);
          pendingToolIds.splice(index, 1);
        } else {
          if (pendingToolIds.length > 0) throw new Error('Incomplete checkpoint tool calls: ' + checkpointId);
          if (message.toolCalls !== undefined) {
            if (message.role !== 'assistant' || !Array.isArray(message.toolCalls)) {
              throw new Error('Invalid checkpoint tool calls: ' + checkpointId);
            }
            for (let j = 0; j < message.toolCalls.length; j++) {
              let call = message.toolCalls[j];
              if (call === null || typeof call !== 'object' || typeof call.id !== 'string' || call.id.length === 0 ||
                typeof call.name !== 'string' || call.name.length === 0 || typeof call.argumentsText !== 'string' ||
                pendingToolIds.indexOf(call.id) >= 0) throw new Error('Invalid checkpoint tool calls: ' + checkpointId);
              pendingToolIds.push(call.id);
            }
          }
        }
      }
      if (pendingToolIds.length > 0) throw new Error('Incomplete checkpoint tool calls: ' + checkpointId);
      if (this.controller.isRunning) throw new Error('Agent is already running.');
      if (this.resumeCancelled) throw new Error('Agent run cancelled.');
      if (!await this.deps.checkpointStore.claim(checkpoint, request.scope)) {
        throw new Error('Checkpoint has already been resumed or changed.');
      }
      if (this.resumeCancelled) throw new Error('Agent run cancelled.');
      let claimedAt = this.deps.eventClock === undefined ? new Date().getTime() : this.deps.eventClock.nowMs();
      if (!Number.isSafeInteger(claimedAt) || claimedAt < checkpoint.createdAt ||
        claimedAt >= Math.min(expiresAt, maximumExpiry)) {
        throw new Error('Checkpoint expired or has invalid lifetime: ' + checkpointId);
      }
      let resumed = this.runPrepared(checkpoint.messages, request, spec, checkpoint);
      this.consumedCheckpoints.push(key);
      return await resumed;
    } finally {
      this.resumeLoading = false;
      this.resumeCancelled = false;
    }
  }

  pause(): void {
    this.controller.requestPause();
  }

  cancel(): void {
    if (this.resumeLoading && !this.controller.isRunning) this.resumeCancelled = true;
    if (this.controller.token === null) {
      return;
    }
    this.controller.cancel();
    this.deps.model.cancel();
  }

  private async cleanup(context: AgentPluginContext, scope: AgentScope): Promise<void> {
    this.closeEventGate();
    let workDrained = false;
    let modelDrained = false;
    let resourcesDrained = false;
    try {
      await this.loop.drainModelWork();
      workDrained = true;
    } finally {
      try {
        if (this.deps.model.drain !== undefined) await this.deps.model.drain();
        modelDrained = true;
      } finally {
        try {
          await this.deps.pluginHost.dispose(context);
        } finally {
          try {
            await this.disposeMcp(scope);
          } finally {
            try {
              await this.flushEventSinks(scope);
            } finally {
              try { await scope.resources.dispose(); resourcesDrained = true; }
              finally {
                if (workDrained && modelDrained && resourcesDrained) this.controller.finish();
                else {
                  this.recoverableCleanup = { scope: scope, workDrained: workDrained,
                    modelDrained: modelDrained, resourcesDrained: resourcesDrained };
                  if (this.deps.onCleanupBlocked !== undefined) {
                    try { this.unregisterRecovery = this.deps.onCleanupBlocked(
                      (): Promise<boolean> => this.retryResourceCleanup()); } catch (_error) {}
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  private async flushEventSinks(scope: AgentScope): Promise<void> {
    if (this.deps.eventSinks === undefined) return;
    for (let i = 0; i < this.deps.eventSinks.length; i++) {
      let sink = this.deps.eventSinks[i];
      try { if (sink.flush !== undefined) await sink.flush(scope); } catch (_error) {}
    }
  }

  private async prepareSpec(spec: AgentRuntimeSpec, scope: AgentScope): Promise<AgentRuntimeSpec> {
    // MCP 工具按 Agent 声明的模式过滤（默认拒绝）；未声明的 Agent 一个也拿不到，不再全局放大。
    const mcpAllowed = spec.mcpTools !== undefined && spec.mcpTools.length > 0;
    if (this.deps.mcpCatalog === undefined || !mcpAllowed) {
      return spec;
    }
    const all = await this.deps.mcpCatalog.listTools(scope);
    const mcpTools = all.filter((tool: RuntimeTool): boolean => mcpToolAllowed(tool.definition.name, spec.mcpTools));
    // 以 copyAgentRuntimeSpec 为底再换 tools，保证 spec 其它字段（toolTimeoutMs/mcpTools…）一个不丢。
    const merged: AgentRuntimeSpec = copyAgentRuntimeSpec(spec);
    merged.tools = spec.tools.concat(mcpTools);
    return merged;
  }

  private async disposeMcp(scope: AgentScope): Promise<void> {
    if (this.deps.mcpCatalog === undefined) {
      return;
    }
    try {
      await this.deps.mcpCatalog.dispose(scope);
    } catch (error) {
      this.deps.emit({ kind: 'mcp_dispose_error', scope: scope, iteration: 0,
        error: (error as Error).message });
    }
  }

  private startEventGate(scope: AgentScope, token: RunCancellationToken): void {
    this.closeEventGate();
    let generation = ++this.eventGeneration;
    let operation = new RuntimeGateOperation(scope, (): boolean => this.controller.isRunning &&
      this.controller.token === token && !token.isCancelled && this.eventGeneration === generation);
    let clock: ManagedEventClock = this.deps.eventClock === undefined ?
      { nowMs: (): number => new Date().getTime() } : this.deps.eventClock;
    let gate = new ManagedEventGate<RuntimeEvent>(operation, clock, generation);
    this.eventGate = gate;
    this.loop = new AgentLoop({ model: this.deps.model,
      emit: (event: RuntimeEvent): void => this.dispatchEvent(event, gate, scope), pluginHost: this.deps.pluginHost,
      checkpointStore: this.deps.checkpointStore, retryPolicy: this.deps.retryPolicy, recorder: this.deps.recorder,
      circuitBreaker: this.deps.circuitBreaker, modelTimeoutMs: this.deps.modelTimeoutMs,
      checkpointNow: this.deps.eventClock === undefined ? undefined : (): number => this.deps.eventClock!.nowMs(),
      checkpointTtlMs: this.deps.checkpointTtlMs,
      pauseRequested: (): boolean => this.controller.pauseRequested });
  }

  private closeEventGate(): void {
    if (this.eventGate !== null) this.eventGate.close();
    this.eventGate = null;
  }

  private dispatchEvent(event: RuntimeEvent, gate: ManagedEventGate<RuntimeEvent>, scope: AgentScope): void {
    if (event.scope !== scope) return;
    let envelope = gate.emit(event);
    if (envelope === null) return;
    let normalized = withScopeTrace(event);
    normalized.eventId = envelope.eventId;
    normalized.seq = envelope.seq;
    normalized.schemaVersion = 1;
    normalized.payloadVersion = 1;
    normalized.at = envelope.at;
    normalized.spanId = normalized.scope.runId + ':span';
    try { this.deps.emit(normalized); } catch (_error) {}
    if (this.deps.eventSinks === undefined) return;
    for (let i = 0; i < this.deps.eventSinks.length; i++) {
      try {
        this.deps.eventSinks[i].onEvent(normalized);
      } catch (_error) {
        // Observability failures are isolated from the run.
      }
    }
  }

  private async finishRecorder(request: AgentRunRequest, result: AgentRunResult): Promise<void> {
    if (this.deps.recorder === undefined) {
      return;
    }
    await this.deps.recorder.finish({
      schemaVersion: 1,
      agentId: request.scope.agentId,
      runId: request.scope.runId,
      promptHash: stableTextHash(request.text),
      exchanges: [],
      createdAt: new Date().getTime()
    }, request.scope);
    void result;
  }

  private async failRecorder(error: Error, scope: AgentScope): Promise<void> {
    if (this.deps.recorder === undefined || this.deps.recorder.fail === undefined) {
      return;
    }
    try {
      await this.deps.recorder.fail(error, scope);
    } catch (_recorderError) {
      // Preserve the original run error when observability storage fails.
    }
  }

}
