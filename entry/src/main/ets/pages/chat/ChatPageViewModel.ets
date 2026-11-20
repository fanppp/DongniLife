import { ChatMessage, ChatSessionRecord, CloudChatContextPreparation } from './ChatPageViewModelTypes';

export interface ChatPageViewState {
  activeSessionId: string;
  messages: ChatMessage[];
  isThinking: boolean;
  streamedContent: string;
  streamedThinking: string;
  toolTraceLines: string[];
}

export class ChatPageViewModel {
  private contextPort: (activeSession: ChatSessionRecord, currentUserMessage: ChatMessage) =>
    Promise<CloudChatContextPreparation>;
  private state: ChatPageViewState;

  constructor(contextPort: (activeSession: ChatSessionRecord, currentUserMessage: ChatMessage) =>
    Promise<CloudChatContextPreparation>) {
    this.contextPort = contextPort;
    this.state = { activeSessionId: '', messages: [], isThinking: false,
      streamedContent: '', streamedThinking: '', toolTraceLines: [] };
  }

  setSession(sessionId: string, messages: ChatMessage[]): void {
    this.state.activeSessionId = sessionId;
    this.state.messages = messages.slice();
  }

  beginRun(): void {
    this.state.isThinking = true;
    this.state.streamedContent = '';
    this.state.streamedThinking = '';
    this.state.toolTraceLines = [];
  }

  endRun(): void { this.state.isThinking = false; }

  async prepareContext(activeSession: ChatSessionRecord, currentUserMessage: ChatMessage):
    Promise<CloudChatContextPreparation> {
    return this.contextPort(activeSession, currentUserMessage);
  }

  appendStreamContent(content: string): void { this.state.streamedContent += content; }
  appendThinking(content: string): void { this.state.streamedThinking += content; }
  appendToolTrace(line: string): void { this.state.toolTraceLines.push(line); }
  snapshot(): ChatPageViewState {
    return { activeSessionId: this.state.activeSessionId, messages: this.state.messages.slice(),
      isThinking: this.state.isThinking, streamedContent: this.state.streamedContent,
      streamedThinking: this.state.streamedThinking, toolTraceLines: this.state.toolTraceLines.slice() };
  }
}
