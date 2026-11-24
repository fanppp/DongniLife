import { ChatMessage, ChatSessionRecord } from '../../domain/chat/ChatSessionTypes';
import { ChatSessionViewState } from '../../domain/chat/ChatSessionViewState';
import { ChatVoiceMetadata } from '../../domain/chat/VoiceInteractionTypes';

export interface ChatSessionPort {
  emptyState(mode: string): ChatSessionViewState;
  init(filesDir: string, mode: string): ChatSessionViewState;
  ensureActive(filesDir: string, state: ChatSessionViewState, mode: string): ChatSessionViewState;
  appendMessage(filesDir: string, state: ChatSessionViewState, mode: string, message: ChatMessage): ChatSessionViewState;
  updateMessageContent(filesDir: string, state: ChatSessionViewState, id: string, content: string, trace: string[]): ChatSessionViewState;
  updateMessageContentInSession(filesDir: string, state: ChatSessionViewState, sessionId: string, id: string, content: string, trace: string[]): ChatSessionViewState;
  updateContextSummaryInSession(filesDir: string, state: ChatSessionViewState, sessionId: string, summary: string, updatedAt: number, untilId: string, count: number): ChatSessionViewState;
  updateMessageVoiceMetadataInSession(filesDir: string, state: ChatSessionViewState, sessionId: string,
    id: string, voice?: ChatVoiceMetadata): ChatSessionViewState;
  appendMessageToSession(filesDir: string, state: ChatSessionViewState, sessionId: string, message: ChatMessage): ChatSessionViewState;
  appendTaskTraceLineToSession(filesDir: string, state: ChatSessionViewState, sessionId: string, line: string, messageId: string): ChatSessionViewState;
  attachTaskResultImage(filesDir: string, state: ChatSessionViewState, sessionId: string, imagePath: string): ChatSessionViewState;
  createSession(filesDir: string, state: ChatSessionViewState, mode: string): ChatSessionViewState;
  selectSession(filesDir: string, state: ChatSessionViewState, id: string): ChatSessionViewState;
  switchMode(filesDir: string, state: ChatSessionViewState, mode: string): ChatSessionViewState;
  deleteSession(filesDir: string, state: ChatSessionViewState, id: string, mode: string): ChatSessionViewState;
  renameSession(filesDir: string, state: ChatSessionViewState, id: string, title: string): ChatSessionViewState;
  toggleSessionPinned(filesDir: string, state: ChatSessionViewState, id: string): ChatSessionViewState;
  toggleTaskTrace(filesDir: string, state: ChatSessionViewState, id: string): ChatSessionViewState;
  toggleThinking(filesDir: string, state: ChatSessionViewState, id: string): ChatSessionViewState;
  loadSession(filesDir: string, sessionId: string): ChatSessionRecord | null;
  adoptImage(filesDir: string, sessionId: string, path: string): string;
}
