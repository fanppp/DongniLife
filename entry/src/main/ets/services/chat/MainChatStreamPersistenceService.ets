import { ChatStreamDisplayPacer, ChatStreamDisplaySnapshot, CHAT_STREAM_DISPLAY_TICK_MS,
  createEmptyChatStreamDisplaySnapshot } from '../../pages/chat/ChatStreamDisplayPacer';
import { ChatStreamUpdateFlushState, chatStreamUpdateDelayMs, chatStreamUpdateStateAfterFlush,
  shouldFlushChatStreamUpdate } from '../../pages/chat/ChatStreamUpdatePolicy';

export type StreamFlushHandler = (sessionId: string, messageId: string, content: string, trace: string[]) => void;
export type StreamDisplayHandler = (snapshot: ChatStreamDisplaySnapshot) => void;

export class MainChatStreamPersistenceService {
  private pacer: ChatStreamDisplayPacer = new ChatStreamDisplayPacer();
  private flushState: ChatStreamUpdateFlushState = chatStreamUpdateStateAfterFlush(0, 0, false);
  private flushTimer: number = -1;
  private displayTimer: number = -1;
  private generation: number = 0;
  private pendingSessionId: string = '';
  private pendingMessageId: string = '';
  private pendingContent: string = '';
  private pendingTrace: string[] = [];
  private onFlush: StreamFlushHandler;
  private onDisplay: StreamDisplayHandler;

  constructor(onFlush: StreamFlushHandler, onDisplay: StreamDisplayHandler) {
    this.onFlush = onFlush;
    this.onDisplay = onDisplay;
  }

  reset(): void {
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
    this.onDisplay(this.pacer.setTarget(sessionId, messageId, content, trace));
    this.scheduleDisplay();
    this.pendingSessionId = sessionId;
    this.pendingMessageId = messageId;
    this.pendingContent = content;
    this.pendingTrace = trace.slice();
    let now = new Date().getTime();
    let state: ChatStreamUpdateFlushState = {
      lastFlushAt: this.flushState.lastFlushAt,
      lastFlushedLength: this.flushState.lastFlushedLength,
      timerScheduled: this.flushTimer !== -1
    };
    if (shouldFlushChatStreamUpdate(now, content.length, state)) { this.flush(); return; }
    if (this.flushTimer !== -1) return;
    this.flushTimer = setTimeout((): void => { this.flushTimer = -1; this.flush(); }, chatStreamUpdateDelayMs(now, state));
  }

  finish(sessionId: string, messageId: string, content: string, trace: string[]): void {
    this.clearPending();
    this.flushState = chatStreamUpdateStateAfterFlush(new Date().getTime(), content.length, false);
    this.onDisplay(this.pacer.beginFinish(sessionId, messageId, content, trace));
    this.scheduleDisplay();
    this.onFlush(sessionId, messageId, content, trace);
  }

  clearPendingPersistence(): void { this.clearPending(); }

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
    this.flushState = chatStreamUpdateStateAfterFlush(new Date().getTime(), content.length, false);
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
    if (this.displayTimer !== -1 || !this.pacer.shouldScheduleFrame()) return;
    let generation = this.generation;
    this.displayTimer = setTimeout((): void => {
      this.displayTimer = -1;
      if (generation !== this.generation) return;
      this.onDisplay(this.pacer.advanceFrame());
      this.scheduleDisplay();
    }, CHAT_STREAM_DISPLAY_TICK_MS);
  }

  private clearFlushTimer(): void { if (this.flushTimer !== -1) { clearTimeout(this.flushTimer); this.flushTimer = -1; } }
  private clearDisplayTimer(): void { if (this.displayTimer !== -1) { clearTimeout(this.displayTimer); this.displayTimer = -1; } }
}
