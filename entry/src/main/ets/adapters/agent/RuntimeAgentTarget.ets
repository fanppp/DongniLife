import { hilog } from '@kit.PerformanceAnalysisKit';
import { AgentExecutionTarget, AgentImageAttachments, AgentParentRun, AgentPromptOptions, AgentRunResult, AgentTargetSpec } from './AgentAdapterTypes';
import { AgentToolFact } from '../../domain/agent/AgentTypes';
import { AgentRuntime } from '../../agent-core/runtime/AgentRuntime';
import { AgentScopeFactory } from '../../agent-core/module/AgentScopeFactory';
import { AgentRuntimeSpec } from '../../agent-core/runtime/AgentRuntimeTypes';
import { AgentImageEncoder } from './AgentImageEncoder';
import { AgentEvent, AgentEventListener, AgentTargetDescriptor } from './AgentAdapterTypes';
import { makeMessageUpdate, makeAgentEnd, makeAgentError, makeAgentStart, makeToolEnd, makeToolStart,
  makeTurnEnd, makeTurnStart } from './AgentEvents';
import { RuntimeEvent } from '../../agent-core/runtime/AgentRuntimeTypes';
import { ClockPort } from '../../agent-core/ports/AgentPorts';
import { PhotoTimePort } from '../../ports/platform/PhotoTimePort';
import { chatPhotoTimeNote } from '../../domain/chat/ChatPhotoTimeNote';

import { stripChatActionCardBlocks } from '../../domain/chat/ChatActionCard';
import { parseJsonCompat } from '../../utils/JsonCompat';

interface TravelReplyPayload {
  action?: string;
  message?: string;
  card_block?: string;
  plan_text?: string[];
}

export function travelReply(modelText: string, facts: AgentToolFact[]): string {
  hilog.info(0xD003D00, 'TravelReply', 'modelLength=%{public}d tools=%{public}d', modelText.length, facts.length);
  for (let i = facts.length - 1; i >= 0; i--) {
    const fact = facts[i];
    if (fact.toolName === 'save_trip') continue;
    try {
      const result = parseJsonCompat<TravelReplyPayload>(fact.content);
      if (result.action === 'result') continue;
      if (!result.action || !result.message) continue;
      const lines = result.action === 'progress' && result.card_block?.includes('查看攻略规划') ?
        [] : [result.message].concat(result.plan_text ?? []);
      if (result.card_block) lines.push(result.card_block);
      return lines.join('\n\n');
    } catch (_) {
      continue;
    }
  }
  const visible = stripChatActionCardBlocks(modelText.replace(/<think>[\s\S]*?(?:<\/think>|$)/gi, '')).trim();
  if (visible.trim()) return visible;
  return facts.length === 0 ? '本次没有收到有效回复，也没有执行旅行操作，请重试。' :
    '没有收到可展示的结果，请先在旅游记录中核对行程状态。';
}

export class RuntimeAgentTarget implements AgentExecutionTarget {
  private static nextRunSequence: number = 0;
  private spec: AgentTargetSpec;
  private runtimeSpec: AgentRuntimeSpec;
  private runtime: AgentRuntime;
  private scopeFactory: AgentScopeFactory;
  private running: boolean = false;
  private cancelRequested: boolean = false;
  private lastIterations: number = 0;
  private lastToolCallCount: number = 0;
  private listeners: AgentEventListener[] = [];
  private clock?: ClockPort;
  private readonly flushEvents: (() => Promise<void>) | undefined;
  private readonly beforePrompt: (() => void) | undefined;
  private readonly photoTime: PhotoTimePort | undefined;

  constructor(spec: AgentTargetSpec, runtimeSpec: AgentRuntimeSpec, runtime: AgentRuntime,
    scopeFactory: AgentScopeFactory, clock?: ClockPort, flushEvents?: () => Promise<void>, beforePrompt?: () => void,
    photoTime?: PhotoTimePort) {
    this.spec = spec;
    this.runtimeSpec = runtimeSpec;
    this.runtime = runtime;
    this.scopeFactory = scopeFactory;
    this.clock = clock;
    this.flushEvents = flushEvents;
    this.beforePrompt = beforePrompt;
    this.photoTime = photoTime;
    this.runtime.setEventSink((event: RuntimeEvent): void => { this.emitRuntimeEvent(event); });
  }

  subscribe(listener: AgentEventListener): () => void {
    this.listeners.push(listener);
    return (): void => {
      this.listeners = this.listeners.filter((item: AgentEventListener): boolean => item !== listener);
    };
  }

  getDescriptor(): AgentTargetDescriptor {
    return { id: this.spec.id, displayName: this.spec.displayName, description: this.spec.description };
  }

  getSessionStore(): import('./AgentAdapterTypes').AgentSessionStore {
    return this.spec.sessionStore;
  }

  get isBusy(): boolean {
    return this.running;
  }

  async prompt(text: string, images?: AgentImageAttachments, runIdPrefix?: string, parent?: AgentParentRun,
    options?: AgentPromptOptions): Promise<AgentRunResult> {
    if (this.beforePrompt !== undefined) this.beforePrompt();
    let hasUris = images !== undefined && images.uris !== undefined && images.uris.length > 0;
    let hasDataUrls = images !== undefined && images.dataUrls !== undefined && images.dataUrls.length > 0;
    if (hasUris && hasDataUrls) {
      throw new Error('图片附件 uris 与 dataUrls 不能同时提供。');
    }
    const originals = images?.originalPaths ?? [];
    if (originals.length > 0 && (!hasDataUrls || hasUris || originals.length !== images?.dataUrls?.length)) {
      throw new Error('原图引用必须与当前图片载荷一一对应。');
    }
    if (images !== undefined) {
      let uriValues = images.uris === undefined ? [] : images.uris;
      let dataValues = images.dataUrls === undefined ? [] : images.dataUrls;
      for (let i = 0; i < uriValues.length; i++) {
        if (uriValues[i].trim().length === 0) {
          throw new Error('图片路径不能为空。');
        }
      }
      for (let i = 0; i < dataValues.length; i++) {
        if (dataValues[i].trim().length === 0) {
          throw new Error('图片 data URL 不能为空。');
        }
      }
    }
    if (this.running) {
      throw new Error('该智能体正在处理其他任务，请稍候。');
    }
    this.running = true;
    this.cancelRequested = false;
    this.lastIterations = 0;
    this.lastToolCallCount = 0;
    let runId = (runIdPrefix === undefined ? 'runtime-' : runIdPrefix) + this.now().toString() + '-' +
      (++RuntimeAgentTarget.nextRunSequence).toString();
    let scope = this.scopeFactory.create({
      agentId: this.spec.id,
      userId: parent === undefined ? 'local-user' : parent.userId,
      namespaceUserId: 'agent-user:' + this.spec.id,
      sessionId: 'agent-session:' + this.spec.id,
      runId: runId, parentRunId: parent === undefined ? undefined : parent.runId,
      traceId: parent === undefined ? undefined : parent.traceId
    });
    let imagePaths: string[] = [];
    let imagesTransferred: boolean = false;
    try {
      this.emit(makeAgentStart(this.spec.id, runId, this.now(), text, '',
        this.runtimeSpec.model, this.runtimeSpec.tools.map((tool): string => tool.definition.name)));
      await this.runtime.retryResourceCleanup();
      if (this.cancelRequested) throw new Error('Agent run cancelled.');
      let dataUrls: string[] = images === undefined || images.dataUrls === undefined ? [] : images.dataUrls.slice();
      const sourceUris = hasUris ? images?.uris ?? [] : originals;
      if (sourceUris.length > 0) {
        imagePaths = await this.spec.sessionStore.adoptImages(sourceUris);
        for (let i = 0; i < imagePaths.length && !hasDataUrls; i++) {
          if (this.cancelRequested) throw new Error('Agent run cancelled.');
          dataUrls.push(await AgentImageEncoder.encodeUri(imagePaths[i]));
        }
      }
      if (this.cancelRequested) throw new Error('Agent run cancelled.');
      imagesTransferred = true;
      // 子智能体分析图片之前同样读取每张照片的拍摄时间，写进它本轮收到的消息。
      let promptText = text;
      if (this.photoTime !== undefined && imagePaths.length > 0) {
        const times: (string | null)[] = [];
        for (let i = 0; i < imagePaths.length; i++) times.push(await this.photoTime.takenAt(imagePaths[i]));
        const note = chatPhotoTimeNote(times);
        if (note.length > 0) promptText = note + '\n' + text;
      }
      if (this.cancelRequested) throw new Error('Agent run cancelled.');
      let result = await this.runtime.prompt({ text: promptText, scope: scope,
        imageDataUrls: dataUrls, imagePaths: imagePaths,
        withoutHistory: options !== undefined && options.withoutHistory === true }, this.runtimeSpec);
      if (this.cancelRequested) throw new Error('Agent run cancelled.');
      const content = result.content;
      this.emit(makeAgentEnd(this.spec.id, runId, new Date().getTime(), content,
        result.finishReason, result.iterations, result.toolCallCount, result.finishReason === 'limit'));
      return {
        runId: runId,
        agentId: this.spec.id,
        content: content,
        finishReason: result.finishReason,
        iterations: result.iterations,
        toolCallCount: result.toolCallCount,
        reachedLimit: result.finishReason === 'limit',
        toolFacts: (result.toolFacts ?? []).map((fact): AgentToolFact => ({ toolName: fact.toolName, toolCallId: fact.toolCallId,
          success: fact.success, content: fact.content }))
      };
    } catch (error) {
      let message = (error as Error).message;
      if (this.cancelRequested) {
        this.emit({ kind: 'run_cancelled', agentId: this.spec.id, runId: runId, at: this.now() });
        this.emit(makeAgentEnd(this.spec.id, runId, this.now(), '', 'cancelled',
          this.lastIterations, this.lastToolCallCount, false));
      } else {
        this.emit(makeAgentError(this.spec.id, runId, this.now(), message));
        this.emit(makeAgentEnd(this.spec.id, runId, this.now(), '', 'error',
          this.lastIterations, this.lastToolCallCount, false));
      }
      throw error as Error;
    } finally {
      try {
        if (!imagesTransferred && imagePaths.length > 0 && this.spec.sessionStore.discardAdoptedImages !== undefined) {
          await this.spec.sessionStore.discardAdoptedImages(imagePaths);
        }
      } finally {
        try { if (this.flushEvents !== undefined) await this.flushEvents(); }
        finally { this.running = false; }
      }
    }
  }

  private emitRuntimeEvent(event: RuntimeEvent): void {
    if (event.iteration > this.lastIterations) {
      this.lastIterations = event.iteration;
    }
    if (event.kind === 'tool_start') {
      this.lastToolCallCount += 1;
    }
    if (event.kind === 'message_update') {
      const projected = makeMessageUpdate(this.spec.id, event.scope.runId, this.now(), event.content ?? '');
      this.copyEnvelope(projected, event);
      this.emit(projected);
    } else if (event.kind === 'turn_start') {
      let projected = makeTurnStart(this.spec.id, event.scope.runId, this.now());
      this.copyEnvelope(projected, event);
      this.emit(projected);
    } else if (event.kind === 'turn_end') {
      let projected = makeTurnEnd(this.spec.id, event.scope.runId, this.now(), event.content === undefined ? '' : event.content);
      this.copyEnvelope(projected, event);
      this.emit(projected);
    } else if (event.kind === 'tool_start') {
      let projected = makeToolStart(this.spec.id, event.scope.runId, this.now(),
        event.toolCallId === undefined ? '' : event.toolCallId, event.toolName === undefined ? '' : event.toolName,
        event.argumentsText === undefined ? '' : event.argumentsText);
      this.copyEnvelope(projected, event);
      this.emit(projected);
    } else if (event.kind === 'tool_end') {
      let projected = makeToolEnd(this.spec.id, event.scope.runId, this.now(),
        event.toolCallId === undefined ? '' : event.toolCallId, event.toolName === undefined ? '' : event.toolName,
        event.argumentsText === undefined ? '' : event.argumentsText, event.success === true,
        event.terminal === true, event.content === undefined ? '' : event.content,
        event.durationMs === undefined ? 0 : event.durationMs);
      this.copyEnvelope(projected, event);
      this.emit(projected);
    }
  }

  private copyEnvelope(target: AgentEvent, source: RuntimeEvent): void {
    target.eventId = source.eventId;
    target.seq = source.seq;
    target.schemaVersion = source.schemaVersion;
    target.payloadVersion = source.payloadVersion;
    target.traceId = source.traceId;
    target.spanId = source.spanId;
    target.parentRunId = source.parentRunId;
  }

  private emit(event: AgentEvent): void {
    let snapshot = this.listeners.slice();
    for (let i = 0; i < snapshot.length; i++) {
      try { snapshot[i](event); } catch (_error) { }
    }
  }

  abort(): void {
    if (this.running) {
      this.cancelRequested = true;
      this.runtime.cancel();
      return;
    }
  }

  async settleCleanup(): Promise<boolean> {
    if (this.running) return false;
    if (this.runtime.hasPendingCleanup()) {
      try { await this.runtime.retryResourceCleanup(); } catch (_error) { return false; }
    }
    return !this.running && !this.runtime.hasPendingCleanup();
  }

  private now(): number {
    return this.clock === undefined ? new Date().getTime() : this.clock.now();
  }
}
