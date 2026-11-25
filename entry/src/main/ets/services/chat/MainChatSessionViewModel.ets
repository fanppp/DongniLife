import { ChatSessionViewState } from '../../domain/chat/ChatSessionViewState';
import { ChatSessionPort } from '../../ports/chat/ChatSessionPort';
import { ChatMessage, ChatSessionRecord, ChatSessionSummary, createChatMessage, CHAT_MESSAGE_KIND_CHAT,
  CHAT_MESSAGE_KIND_TASK_RESULT, normalizeChatMode } from '../../domain/chat/ChatSessionTypes';
import { CHAT_IMAGE_ATTACHMENT_ONLY_PROMPT, normalizeChatImageAttachments } from '../../domain/chat/ChatImagePolicy';
import { ChatVoiceMetadata } from '../../domain/chat/VoiceInteractionTypes';
import { copyChatMessage, copyChatSessionRecord, copyChatSessionSummary } from '../../domain/chat/ChatSessionSnapshot';
import { ChatMessageIdPort } from '../../ports/chat/ChatMessageIdPort';
import { WallClockPort } from '../../ports/platform/WallClockPort';
import { ChatSessionCommandPort, ChatUserMessageResult } from '../../ports/chat/ChatSessionCommandPort';

export interface ChatSessionCommandResult {
  state: ChatSessionViewState;
  status: string;
}
export interface ChatNamedSessionResult {
  state: ChatSessionViewState;
  session: ChatSessionRecord | null;
}

/** Stateful session facade for the main chat UI. */
export class MainChatSessionViewModel implements ChatSessionCommandPort {
  private filesDir: string;
  private mode: string;
  private state: ChatSessionViewState;
  private readonly port: ChatSessionPort;
  private readonly messageIds: ChatMessageIdPort;
  private readonly clock: WallClockPort;

  constructor(filesDir: string, mode: string, port: ChatSessionPort, messageIds: ChatMessageIdPort, clock: WallClockPort) {
    this.filesDir = filesDir;
    this.mode = mode;
    this.port = port;
    this.messageIds = messageIds;
    this.clock = clock;
    this.state = this.port.emptyState(mode);
  }

  nextMessageId(prefix: string = 'msg'): string {
    return prefix + '-' + this.messageIds.nextId();
  }
  nowMs(): number { return this.clock.nowMs(); }

  recordTaskCompletion(sessionId: string, log: string): ChatSessionViewState | null {
    if (sessionId.length === 0 || log.indexOf('Task completed') < 0) return null;
    let message = createChatMessage(this.nextMessageId('task-result'), 'task', CHAT_MESSAGE_KIND_TASK_RESULT,
      '任务执行完成。', this.clock.nowMs());
    return this.appendToSession(sessionId, message);
  }

  initialize(): ChatSessionViewState {
    this.state = this.port.init(this.filesDir, this.mode);
    return this.snapshot();
  }

  snapshot(): ChatSessionViewState {
    this.mode = this.state.mode;
    let active = this.state.activeSession;
    return { sessions: this.state.sessions.map((session: ChatSessionSummary): ChatSessionSummary => copyChatSessionSummary(session)),
      activeSessionId: this.state.activeSessionId,
      activeMessages: this.state.activeMessages.map((message: ChatMessage): ChatMessage => copyChatMessage(message)),
      mode: this.state.mode, activeSession: active === null ? null : copyChatSessionRecord(active) };
  }

  ensureActive(): ChatSessionViewState {
    this.state = this.port.ensureActive(this.filesDir, this.state, this.mode);
    return this.snapshot();
  }

  append(message: ChatMessage): ChatSessionViewState {
    this.state = this.port.appendMessage(this.filesDir, this.state, this.mode, message);
    return this.snapshot();
  }

  updateMessage(messageId: string, content: string, trace: string[] = []): ChatSessionViewState {
    this.state = this.port.updateMessageContent(this.filesDir, this.state, messageId, content, trace);
    return this.snapshot();
  }

  updateMessageInSession(sessionId: string, messageId: string, content: string,
    trace: string[] = []): ChatSessionViewState {
    this.state = this.port.updateMessageContentInSession(this.filesDir, this.state,
      sessionId, messageId, content, trace);
    return this.snapshot();
  }

  updateContextSummary(sessionId: string, summary: string, updatedAt: number,
    untilMessageId: string, count: number): ChatSessionViewState {
    this.state = this.port.updateContextSummaryInSession(this.filesDir, this.state,
      sessionId, summary, updatedAt, untilMessageId, count);
    return this.snapshot();
  }

  updateVoiceMetadata(sessionId: string, messageId: string, voice?: ChatVoiceMetadata): ChatSessionViewState {
    this.state = this.port.updateMessageVoiceMetadataInSession(this.filesDir, this.state, sessionId, messageId, voice);
    return this.snapshot();
  }

  appendToSession(sessionId: string, message: ChatMessage): ChatSessionViewState {
    this.state = this.port.appendMessageToSession(this.filesDir, this.state, sessionId, message);
    return this.snapshot();
  }

  appendToSessionChecked(sessionId: string, message: ChatMessage): ChatSessionCommandResult {
    let state = this.appendToSession(sessionId, message);
    let stored = this.port.loadSession(this.filesDir, sessionId);
    if (stored !== null) {
      for (let i = 0; i < stored.messages.length; i++) {
        if (stored.messages[i].id === message.id) return { state: state, status: 'appended' };
      }
    }
    return { state: state, status: 'failed' };
  }

  prepareUserMessage(sessionId: string, input: string, imageUris: string[], nextId: () => string,
    now: () => number, voice?: ChatVoiceMetadata): ChatUserMessageResult {
    let normalized = normalizeChatImageAttachments(imageUris);
    let task = input.trim();
    if (task.length === 0 && normalized.length > 0) task = CHAT_IMAGE_ATTACHMENT_ONLY_PROMPT;
    let adopted = this.adoptImages(sessionId, normalized);
    let first = adopted.length > 0 ? adopted[0] : '';
    let message = createChatMessage(nextId(), 'user', CHAT_MESSAGE_KIND_CHAT, task, now(), [], first, adopted, voice);
    let result = this.appendToSessionChecked(sessionId, message);
    return { state: result.state, status: result.status, task: task, message: message };
  }

  applyTaskTrace(sessionId: string, line: string, messageId: string): ChatSessionViewState {
    this.state = this.port.appendTaskTraceLineToSession(this.filesDir, this.state, sessionId, line, messageId);
    return this.snapshot();
  }

  attachTaskImage(sessionId: string, imagePath: string): ChatSessionViewState {
    this.state = this.port.attachTaskResultImage(this.filesDir, this.state, sessionId, imagePath);
    return this.snapshot();
  }

  create(mode: string): ChatSessionViewState { this.state = this.port.createSession(this.filesDir, this.state, mode); return this.snapshot(); }
  createChecked(mode: string, isBusy: () => boolean): ChatSessionCommandResult {
    if (isBusy()) return { state: this.snapshot(), status: 'busy' };
    let previous = this.state.sessions.map((session: ChatSessionSummary): string => session.id);
    let previousActiveId = this.state.activeSessionId;
    let state = this.create(mode);
    let created = state.activeSession !== null && state.activeSession.id.length > 0 &&
      state.activeSession.id === state.activeSessionId && state.activeSession.id !== previousActiveId &&
      previous.indexOf(state.activeSession.id) < 0;
    return { state: state, status: created ? 'created' : 'failed' };
  }
  createNamed(mode: string, title: string): ChatNamedSessionResult {
    let result = this.createChecked(mode, (): boolean => false);
    let created = result.state;
    if (result.status !== 'created' || created.activeSession === null) return { state: created, session: null };
    let session = created.activeSession;
    let renamed = this.rename(session.id, title);
    if (renamed.activeSession !== null && renamed.activeSession.id === session.id) session = renamed.activeSession;
    return { state: renamed, session: session };
  }
  select(sessionId: string): ChatSessionViewState { this.state = this.port.selectSession(this.filesDir, this.state, sessionId); return this.snapshot(); }
  switchMode(mode: string): ChatSessionViewState { this.state = this.port.switchMode(this.filesDir, this.state, mode); return this.snapshot(); }
  delete(sessionId: string, mode: string): ChatSessionViewState { this.state = this.port.deleteSession(this.filesDir, this.state, sessionId, mode); return this.snapshot(); }
  rename(sessionId: string, title: string): ChatSessionViewState { this.state = this.port.renameSession(this.filesDir, this.state, sessionId, title); return this.snapshot(); }
  togglePinned(sessionId: string): ChatSessionViewState { this.state = this.port.toggleSessionPinned(this.filesDir, this.state, sessionId); return this.snapshot(); }
  toggleTrace(messageId: string): ChatSessionViewState { this.state = this.port.toggleTaskTrace(this.filesDir, this.state, messageId); return this.snapshot(); }
  toggleThinking(messageId: string): ChatSessionViewState { this.state = this.port.toggleThinking(this.filesDir, this.state, messageId); return this.snapshot(); }

  private findSession(sessionId: string): ChatSessionSummary | null {
    for (let i = 0; i < this.state.sessions.length; i++) {
      if (this.state.sessions[i].id === sessionId) return this.state.sessions[i];
    }
    return null;
  }

  sessionSummary(sessionId: string): ChatSessionSummary | null {
    let session = this.findSession(sessionId);
    return session === null ? null : copyChatSessionSummary(session);
  }

  selectChecked(sessionId: string, isBusy: () => boolean = (): boolean => false): ChatSessionCommandResult {
    if (isBusy()) return { state: this.snapshot(), status: 'busy' };
    let state = this.select(sessionId);
    return { state: state, status: state.activeSession !== null && state.activeSession.id === sessionId ? 'selected' : 'missing' };
  }

  switchModeChecked(mode: string, isBusy: () => boolean = (): boolean => false): ChatSessionCommandResult {
    if (this.isCurrentMode(mode)) {
      return { state: this.snapshot(), status: 'unchanged' };
    }
    if (isBusy()) return { state: this.snapshot(), status: 'busy' };
    let state = this.switchMode(mode);
    return { state: state, status: state.mode === normalizeChatMode(mode) && state.activeSession !== null &&
      state.activeSessionId.length > 0 && state.activeSession.id === state.activeSessionId ? 'switched' : 'failed' };
  }
  isCurrentMode(mode: string): boolean {
    return this.state.mode === normalizeChatMode(mode) && this.state.activeSession !== null &&
      this.state.activeSessionId.length > 0 && this.state.activeSession.id === this.state.activeSessionId;
  }

  deleteChecked(sessionId: string): ChatSessionCommandResult {
    if (this.findSession(sessionId) === null) return { state: this.snapshot(), status: 'missing' };
    let state = this.delete(sessionId, this.state.mode);
    return { state: state, status: this.findSession(sessionId) === null ? 'deleted' : 'failed' };
  }

  async deleteWithConfirmation(sessionId: string, confirm: (session: ChatSessionSummary) => Promise<boolean>,
    isCurrent: () => boolean, isBusy: () => boolean): Promise<ChatSessionCommandResult> {
    if (isBusy()) return { state: this.snapshot(), status: 'busy' };
    let target = this.sessionSummary(sessionId);
    if (target !== null) {
      let confirmed = await confirm(target);
      if (!confirmed || !isCurrent()) return { state: this.snapshot(), status: 'cancelled' };
      if (isBusy()) return { state: this.snapshot(), status: 'busy' };
    }
    if (!isCurrent()) return { state: this.snapshot(), status: 'cancelled' };
    return this.deleteChecked(sessionId);
  }

  renameChecked(sessionId: string, title: string, isBusy: () => boolean = (): boolean => false): ChatSessionCommandResult {
    if (isBusy()) return { state: this.snapshot(), status: 'busy' };
    let normalized = title.trim();
    if (normalized.length > 40) normalized = normalized.substring(0, 40);
    if (normalized.length === 0) return { state: this.snapshot(), status: 'empty' };
    if (this.findSession(sessionId) === null) return { state: this.snapshot(), status: 'missing' };
    let state = this.rename(sessionId, normalized);
    let saved = this.findSession(sessionId);
    return { state: state, status: saved !== null && saved.customTitle === normalized ? 'renamed' : 'failed' };
  }

  togglePinnedChecked(sessionId: string, isBusy: () => boolean = (): boolean => false): ChatSessionCommandResult {
    if (isBusy()) return { state: this.snapshot(), status: 'busy' };
    let previous = this.findSession(sessionId);
    if (previous === null) return { state: this.snapshot(), status: 'missing' };
    let wasPinned = previous.pinned === true;
    let state = this.togglePinned(sessionId);
    let saved = this.findSession(sessionId);
    if (saved === null || (saved.pinned === true) === wasPinned) return { state: state, status: 'failed' };
    return { state: state, status: wasPinned ? 'unpinned' : 'pinned' };
  }

  loadSession(sessionId: string): ChatSessionRecord | null {
    let session = this.port.loadSession(this.filesDir, sessionId);
    return session === null ? null : copyChatSessionRecord(session);
  }

  adoptImages(sessionId: string, paths: string[]): string[] {
    return paths.map((path: string): string => this.port.adoptImage(this.filesDir, sessionId, path));
  }
}
