import { ChatSessionController, ChatSessionViewState } from '../../pages/chat/ChatSessionController';
import { ChatMessage } from '../../pages/chat/ChatSessionTypes';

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
}
