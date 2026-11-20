import { AgentScope } from './AgentScope';
import { AgentPluginContext, PluginHost } from './AgentPlugin';
import { RunCancellationToken } from './CancellationToken';
import { AgentContextComposer } from '../context/AgentContextComposer';
import { AgentLoop, AgentPausedError } from './AgentLoop';
import {
  AgentRunRequest,
  AgentRunResult,
  AgentRuntimeDeps,
  AgentRuntimeSpec,
  RuntimeEvent,
  RuntimeMessage,
  withScopeTrace
} from './AgentRuntimeTypes';
import { RuntimeToolContext } from './AgentRuntimeTypes';
import { stableTextHash } from '../observability/RunRecorder';

export class AgentRuntime {
  private deps: AgentRuntimeDeps;
  private loop: AgentLoop;
  private contextComposer: AgentContextComposer;
  private activeToken: RunCancellationToken | null = null;
  private activePermit: (() => void) | null = null;
  private running: boolean = false;
  private eventSeq: number = 0;
  private pauseRequested: boolean = false;

  constructor(deps: AgentRuntimeDeps, maxMessages: number = 80) {
    this.deps = deps;
    this.loop = new AgentLoop({ model: deps.model, emit: (event: RuntimeEvent): void => this.dispatchEvent(event), pluginHost: deps.pluginHost,
      checkpointStore: deps.checkpointStore, retryPolicy: deps.retryPolicy, recorder: deps.recorder,
      circuitBreaker: deps.circuitBreaker, modelTimeoutMs: deps.modelTimeoutMs,
      pauseRequested: (): boolean => this.pauseRequested });
    this.contextComposer = new AgentContextComposer({ maxMessages: maxMessages });
  }

  get isRunning(): boolean {
    return this.running;
  }

  setEventSink(sink: (event: RuntimeEvent) => void): void {
    this.deps.emit = sink;
    this.loop = new AgentLoop({ model: this.deps.model, emit: (event: RuntimeEvent): void => this.dispatchEvent(event), pluginHost: this.deps.pluginHost,
      checkpointStore: this.deps.checkpointStore, retryPolicy: this.deps.retryPolicy,
      recorder: this.deps.recorder, circuitBreaker: this.deps.circuitBreaker,
      modelTimeoutMs: this.deps.modelTimeoutMs,
      pauseRequested: (): boolean => this.pauseRequested });
  }

  async prompt(request: AgentRunRequest, spec: AgentRuntimeSpec): Promise<AgentRunResult> {
    if (this.running) {
      throw new Error('Agent runtime is already running.');
    }
    this.running = true;
    this.pauseRequested = false;
    this.eventSeq = 0;
    try {
      this.activePermit = this.deps.concurrency === undefined ? null :
        await this.deps.concurrency.acquire(request.scope.userId, request.scope.agentId);
    } catch (error) {
      this.running = false;
      throw error as Error;
    }
    let token = new RunCancellationToken();
    this.activeToken = token;
    let context: AgentPluginContext = { scope: request.scope, cancellation: token };
    try {
      let effectiveSpec = await this.prepareSpec(spec, request.scope);
      let input = await this.deps.pluginHost.beforeRun({ text: request.text, messages: [] }, context);
      let history = await this.deps.session.load();
      let userMessage: RuntimeMessage = { role: 'user', content: input.text,
        imageDataUrls: request.imageDataUrls === undefined ? [] : request.imageDataUrls.slice(),
        imagePaths: request.imagePaths === undefined ? [] : request.imagePaths.slice() };
      let toolContext: RuntimeToolContext = {
        filesDir: request.scope.sessionNamespace,
        sessionId: request.scope.sessionNamespace,
        userMessage: input.text,
        imageDataUrls: request.imageDataUrls === undefined ? [] : request.imageDataUrls.slice()
      };
      for (let i = 0; i < effectiveSpec.tools.length; i++) {
        if (effectiveSpec.tools[i].setContext !== undefined) {
          effectiveSpec.tools[i].setContext!(toolContext);
        }
      }
      await this.deps.session.append(userMessage);
      let messages = await this.contextComposer.compose(spec.systemPrompt, history, [userMessage],
        request.scope, context, async (items: RuntimeMessage[], pluginContext: AgentPluginContext): Promise<RuntimeMessage[]> => {
          let result = await this.deps.pluginHost.beforeContext(items as Object[], pluginContext);
          return result as RuntimeMessage[];
        });
      let result = await this.loop.run(messages, effectiveSpec, context, token, toolContext);
      await this.deps.session.append({ role: 'assistant', content: result.content });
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
      await this.deps.pluginHost.dispose(context);
      await this.disposeMcp(request.scope);
      await request.scope.resources.dispose();
    this.activeToken = null;
      this.activePermit?.();
      this.activePermit = null;
      this.running = false;
    }
  }

  // Migration API for callers that already own transcript/placeholder persistence
  // (the current main chat path). It still uses the same loop, plugins and resource scope.
  async runPrepared(messages: RuntimeMessage[], request: AgentRunRequest,
    spec: AgentRuntimeSpec): Promise<AgentRunResult> {
    if (this.running) {
      throw new Error('Agent runtime is already running.');
    }
    this.running = true;
    this.pauseRequested = false;
    this.eventSeq = 0;
    try {
      this.activePermit = this.deps.concurrency === undefined ? null :
        await this.deps.concurrency.acquire(request.scope.userId, request.scope.agentId);
    } catch (error) {
      this.running = false;
      throw error as Error;
    }
    let token = new RunCancellationToken();
    this.activeToken = token;
    let context: AgentPluginContext = { scope: request.scope, cancellation: token };
    try {
      let effectiveSpec = await this.prepareSpec(spec, request.scope);
      let toolContext: RuntimeToolContext = {
        filesDir: request.scope.sessionNamespace,
        sessionId: request.scope.sessionNamespace,
        userMessage: request.text,
        imageDataUrls: request.imageDataUrls === undefined ? [] : request.imageDataUrls.slice()
      };
      for (let i = 0; i < effectiveSpec.tools.length; i++) {
        if (effectiveSpec.tools[i].setContext !== undefined) {
          effectiveSpec.tools[i].setContext!(toolContext);
        }
      }
      let result = await this.loop.run(messages, effectiveSpec, context, token, toolContext);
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
      await this.deps.pluginHost.dispose(context);
      await this.disposeMcp(request.scope);
      await request.scope.resources.dispose();
      this.activeToken = null;
      this.activePermit?.();
      this.activePermit = null;
      this.running = false;
    }
  }

  async resume(checkpointId: string, request: AgentRunRequest,
    spec: AgentRuntimeSpec): Promise<AgentRunResult> {
    if (this.deps.checkpointStore === undefined) {
      throw new Error('Checkpoint store is not configured.');
    }
    let checkpoint = await this.deps.checkpointStore.load(checkpointId, request.scope);
    if (checkpoint === null) {
      throw new Error('Checkpoint not found: ' + checkpointId);
    }
    if (checkpoint.agentId !== request.scope.agentId || checkpoint.scopeNamespace !== request.scope.sessionNamespace) {
      throw new Error('Checkpoint scope mismatch: ' + checkpointId);
    }
    return this.runPrepared(checkpoint.messages, request, spec);
  }

  pause(): void {
    if (this.running) this.pauseRequested = true;
  }

  cancel(): void {
    if (this.activeToken === null) {
      return;
    }
    this.activeToken.cancel();
    this.deps.model.cancel();
  }

  private async prepareSpec(spec: AgentRuntimeSpec, scope: AgentScope): Promise<AgentRuntimeSpec> {
    if (this.deps.mcpCatalog === undefined) {
      return spec;
    }
    let mcpTools = await this.deps.mcpCatalog.listTools(scope);
    return {
      systemPrompt: spec.systemPrompt,
      model: spec.model,
      maxTokens: spec.maxTokens,
      temperature: spec.temperature,
      maxIterations: spec.maxIterations,
      stream: spec.stream,
      tools: spec.tools.concat(mcpTools),
      plugins: spec.plugins.slice()
    };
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

  private dispatchEvent(event: RuntimeEvent): void {
    let normalized = withScopeTrace(event);
    this.eventSeq += 1;
    normalized.eventId = normalized.scope.runId + ':' + this.eventSeq.toString();
    normalized.seq = this.eventSeq;
    normalized.schemaVersion = 1;
    normalized.payloadVersion = 1;
    normalized.at = new Date().getTime();
    normalized.spanId = normalized.scope.runId + ':span';
    if (this.deps.eventSinks === undefined || this.deps.eventSinks.length === 0) {
      this.deps.emit(normalized);
      return;
    }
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
