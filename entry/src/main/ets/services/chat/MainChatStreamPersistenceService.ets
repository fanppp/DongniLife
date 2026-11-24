import { ChatStreamDisplayPacer, ChatStreamDisplaySnapshot, CHAT_STREAM_DISPLAY_TICK_MS,
  createEmptyChatStreamDisplaySnapshot } from '../../domain/chat/ChatStreamDisplayPacer';
import { ChatStreamUpdateFlushState, chatStreamUpdateDelayMs, chatStreamUpdateStateAfterFlush,
  shouldFlushChatStreamUpdate } from '../../domain/chat/ChatStreamUpdatePolicy';
import { ChatStreamPersistencePort } from '../../ports/chat/ChatStreamPersistencePort';
import { WallClockPort } from '../../ports/platform/WallClockPort';
import { ManagedScheduledTask, ManagedScheduler } from '../../agent-core/runtime/OperationLifecycle';

export type StreamFlushHandler = (sessionId: string, messageId: string, content: string, trace: string[]) => void;
export type StreamDisplayHandler = (snapshot: ChatStreamDisplaySnapshot) => void;

export class MainChatStreamPersistenceService extends ChatStreamPersistencePort {
  private pacer: ChatStreamDisplayPacer = new ChatStreamDisplayPacer();
  private flushState: ChatStreamUpdateFlushState = chatStreamUpdateStateAfterFlush(0, 0, false);
  private flushTimer: ManagedScheduledTask | null = null;
  private displayTimer: ManagedScheduledTask | null = null;
  private readonly clock: WallClockPort;
  private readonly scheduler: ManagedScheduler;
  private generation: number = 0;
  private publication: number = 0;
  private flushGeneration: number = 0;
  private disposed: boolean = false;
  private pendingSessionId: string = '';
  private pendingMessageId: string = '';
  private pendingContent: string = '';
  private pendingTrace: string[] = [];
  private onFlush: StreamFlushHandler;
  private onDisplay: StreamDisplayHandler;

  constructor(onFlush: StreamFlushHandler, onDisplay: StreamDisplayHandler,
    clock: WallClockPort, scheduler: ManagedScheduler) {
    super();
    this.onFlush = onFlush;
    this.onDisplay = onDisplay;
    this.clock = clock;
    this.scheduler = scheduler;
  }

  reset(): void {
    if (this.disposed) return;
    this.clearFlushTimer();
    this.clearDisplayTimer();
    this.pendingSessionId = '';
    this.pendingMessageId = '';
    this.pendingContent = '';
    this.pendingTrace = [];
    this.flushState = chatStreamUpdateStateAfterFlush(0, 0, false);
    this.generation += 1;
    this.pacer.reset();
    this.onDisplay(createEmptyChatStreamDisplaySnapshot());
  }

  schedule(sessionId: string, messageId: string, content: string, trace: string[]): void {
    if (this.disposed) return;
    let generation = this.generation;
    let publication = ++this.publication;
    this.onDisplay(this.pacer.setTarget(sessionId, messageId, content, trace));
    if (this.disposed || generation !== this.generation || publication !== this.publication) return;
    this.scheduleDisplay();
    this.pendingSessionId = sessionId;
    this.pendingMessageId = messageId;
    this.pendingContent = content;
    this.pendingTrace = trace.slice();
    let now = this.clock.nowMs();
    let state: ChatStreamUpdateFlushState = {
      lastFlushAt: this.flushState.lastFlushAt,
      lastFlushedLength: this.flushState.lastFlushedLength,
      timerScheduled: this.flushTimer !== null
    };
    if (shouldFlushChatStreamUpdate(now, content.length, state)) { this.flush(); return; }
    if (this.flushTimer !== null) return;
    let flushGeneration = this.flushGeneration;
    this.flushTimer = this.scheduler.schedule(chatStreamUpdateDelayMs(now, state), (): void => {
      if (flushGeneration !== this.flushGeneration) return;
      this.flushTimer = null;
      this.flush();
    });
  }

  finish(sessionId: string, messageId: string, content: string, trace: string[]): void {
    if (this.disposed) return;
    let generation = this.generation;
    let publication = ++this.publication;
    this.clearPending();
    this.flushState = chatStreamUpdateStateAfterFlush(this.clock.nowMs(), content.length, false);
    this.onDisplay(this.pacer.beginFinish(sessionId, messageId, content, trace));
    if (this.disposed || generation !== this.generation || publication !== this.publication) return;
    this.scheduleDisplay();
    this.onFlush(sessionId, messageId, content, trace);
  }

  clearPendingPersistence(): void { this.publication++; this.clearPending(); }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    try {
      if (this.flushTimer !== null) this.flush();
    } finally {
      this.clearPending();
      this.generation += 1;
      this.clearDisplayTimer();
      this.pacer.reset();
    }
  }

  private flush(): void {
    if (this.pendingSessionId.length === 0 || this.pendingMessageId.length === 0) {
      this.clearFlushTimer();
      return;
    }
    this.clearFlushTimer();
    let sessionId = this.pendingSessionId;
    let messageId = this.pendingMessageId;
    let content = this.pendingContent;
    let trace = this.pendingTrace.slice();
    this.flushState = chatStreamUpdateStateAfterFlush(this.clock.nowMs(), content.length, false);
    this.onFlush(sessionId, messageId, content, trace);
  }

  private clearPending(): void {
    this.clearFlushTimer();
    this.pendingSessionId = '';
    this.pendingMessageId = '';
    this.pendingContent = '';
    this.pendingTrace = [];
  }

  private scheduleDisplay(): void {
    if (this.displayTimer !== null || !this.pacer.shouldScheduleFrame()) return;
    let generation = this.generation;
    this.displayTimer = this.scheduler.schedule(CHAT_STREAM_DISPLAY_TICK_MS, (): void => {
      if (generation !== this.generation) return;
      this.displayTimer = null;
      this.onDisplay(this.pacer.advanceFrame());
      this.scheduleDisplay();
    });
  }

  private clearFlushTimer(): void {
    this.flushGeneration++;
    if (this.flushTimer !== null) { this.flushTimer.cancel(); this.flushTimer = null; }
  }
  private clearDisplayTimer(): void { if (this.displayTimer !== null) { this.displayTimer.cancel(); this.displayTimer = null; } }
}
