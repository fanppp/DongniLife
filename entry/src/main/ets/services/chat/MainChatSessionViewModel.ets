import { ChatSessionController, ChatSessionViewState } from '../../pages/chat/ChatSessionController';
import { ChatMessage } from '../../pages/chat/ChatSessionTypes';
import { ChatSessionRecord } from '../../pages/chat/ChatSessionTypes';
import { ChatSessionStorage } from '../../utils/ChatSessionStorage';

/** Stateful session facade for the main chat UI. Persistence remains in ChatSessionController. */
export class MainChatSessionViewModel {
  private filesDir: string;
  private mode: string;
  private state: ChatSessionViewState;

  constructor(filesDir: string, mode: string) {
    this.filesDir = filesDir;
    this.mode = mode;
    this.state = ChatSessionController.emptyState(mode);
  }

  initialize(): ChatSessionViewState {
    this.state = ChatSessionController.init(this.filesDir, this.mode);
    return this.snapshot();
  }

  snapshot(): ChatSessionViewState {
    return { sessions: this.state.sessions.slice(), activeSessionId: this.state.activeSessionId,
      activeMessages: this.state.activeMessages.slice(), mode: this.state.mode,
      activeSession: this.state.activeSession };
  }

  ensureActive(): ChatSessionViewState {
    this.state = ChatSessionController.ensureActive(this.filesDir, this.state, this.mode);
    return this.snapshot();
  }

  append(message: ChatMessage): ChatSessionViewState {
    this.state = ChatSessionController.appendMessage(this.filesDir, this.state, this.mode, message);
    return this.snapshot();
  }

  updateMessage(messageId: string, content: string, trace: string[] = []): ChatSessionViewState {
    this.state = ChatSessionController.updateMessageContent(this.filesDir, this.state, messageId, content, trace);
    return this.snapshot();
  }

  updateMessageInSession(sessionId: string, messageId: string, content: string,
    trace: string[] = []): ChatSessionViewState {
    this.state = ChatSessionController.updateMessageContentInSession(this.filesDir, this.state,
      sessionId, messageId, content, trace);
    return this.snapshot();
  }

  updateContextSummary(sessionId: string, summary: string, updatedAt: number,
    untilMessageId: string, count: number): ChatSessionViewState {
    this.state = ChatSessionController.updateContextSummaryInSession(this.filesDir, this.state,
      sessionId, summary, updatedAt, untilMessageId, count);
    return this.snapshot();
  }

  appendToSession(sessionId: string, message: ChatMessage): ChatSessionViewState {
    this.state = ChatSessionController.appendMessageToSession(this.filesDir, this.state, sessionId, message);
    return this.snapshot();
  }

  applyTaskTrace(sessionId: string, line: string, messageId: string): ChatSessionViewState {
    this.state = ChatSessionController.appendTaskTraceLineToSession(this.filesDir, this.state, sessionId, line, messageId);
    return this.snapshot();
  }

  attachTaskImage(sessionId: string, imagePath: string): ChatSessionViewState {
    this.state = ChatSessionController.attachTaskResultImage(this.filesDir, this.state, sessionId, imagePath);
    return this.snapshot();
  }

  create(mode: string): ChatSessionViewState { this.state = ChatSessionController.createSession(this.filesDir, this.state, mode); return this.snapshot(); }
  select(sessionId: string): ChatSessionViewState { this.state = ChatSessionController.selectSession(this.filesDir, this.state, sessionId); return this.snapshot(); }
  switchMode(mode: string): ChatSessionViewState { this.state = ChatSessionController.switchMode(this.filesDir, this.state, mode); return this.snapshot(); }
  delete(sessionId: string, mode: string): ChatSessionViewState { this.state = ChatSessionController.deleteSession(this.filesDir, this.state, sessionId, mode); return this.snapshot(); }
  rename(sessionId: string, title: string): ChatSessionViewState { this.state = ChatSessionController.renameSession(this.filesDir, this.state, sessionId, title); return this.snapshot(); }
  togglePinned(sessionId: string): ChatSessionViewState { this.state = ChatSessionController.toggleSessionPinned(this.filesDir, this.state, sessionId); return this.snapshot(); }
  toggleTrace(messageId: string): ChatSessionViewState { this.state = ChatSessionController.toggleTaskTrace(this.filesDir, this.state, messageId); return this.snapshot(); }
  toggleThinking(messageId: string): ChatSessionViewState { this.state = ChatSessionController.toggleThinking(this.filesDir, this.state, messageId); return this.snapshot(); }

  loadSession(sessionId: string): ChatSessionRecord | null {
    return ChatSessionStorage.loadSession(this.filesDir, sessionId);
  }

  adoptImages(sessionId: string, paths: string[]): string[] {
    return paths.map((path: string): string => ChatSessionStorage.adoptImageForSession(this.filesDir, sessionId, path));
  }
}
