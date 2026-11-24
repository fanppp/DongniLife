import { ChatSessionPort } from '../../ports/chat/ChatSessionPort';
import { ChatSessionViewState } from '../../domain/chat/ChatSessionViewState';
import { ChatMessage, ChatSessionRecord } from '../../domain/chat/ChatSessionTypes';
import { ChatSessionController } from './ChatSessionController';
import { ChatSessionStorage } from '../../utils/ChatSessionStorage';
import { ChatVoiceMetadata } from '../../domain/chat/VoiceInteractionTypes';

export class ChatSessionAdapter implements ChatSessionPort {
  emptyState(mode: string): ChatSessionViewState { return ChatSessionController.emptyState(mode); }
  init(dir: string, mode: string): ChatSessionViewState { return ChatSessionController.init(dir, mode); }
  ensureActive(dir: string, state: ChatSessionViewState, mode: string): ChatSessionViewState { return ChatSessionController.ensureActive(dir, state, mode); }
  appendMessage(dir: string, state: ChatSessionViewState, mode: string, message: ChatMessage): ChatSessionViewState { return ChatSessionController.appendMessage(dir, state, mode, message); }
  updateMessageContent(dir: string, state: ChatSessionViewState, id: string, content: string, trace: string[]): ChatSessionViewState { return ChatSessionController.updateMessageContent(dir, state, id, content, trace); }
  updateMessageContentInSession(dir: string, state: ChatSessionViewState, session: string, id: string, content: string, trace: string[]): ChatSessionViewState { return ChatSessionController.updateMessageContentInSession(dir, state, session, id, content, trace); }
  updateContextSummaryInSession(dir: string, state: ChatSessionViewState, session: string, summary: string, at: number, until: string, count: number): ChatSessionViewState { return ChatSessionController.updateContextSummaryInSession(dir, state, session, summary, at, until, count); }
  updateMessageVoiceMetadataInSession(dir: string, state: ChatSessionViewState, session: string,
    id: string, voice?: ChatVoiceMetadata): ChatSessionViewState {
    return ChatSessionController.updateMessageVoiceMetadataInSession(dir, state, session, id, voice);
  }
  appendMessageToSession(dir: string, state: ChatSessionViewState, session: string, message: ChatMessage): ChatSessionViewState { return ChatSessionController.appendMessageToSession(dir, state, session, message); }
  appendTaskTraceLineToSession(dir: string, state: ChatSessionViewState, session: string, line: string, id: string): ChatSessionViewState { return ChatSessionController.appendTaskTraceLineToSession(dir, state, session, line, id); }
  attachTaskResultImage(dir: string, state: ChatSessionViewState, session: string, path: string): ChatSessionViewState { return ChatSessionController.attachTaskResultImage(dir, state, session, path); }
  createSession(dir: string, state: ChatSessionViewState, mode: string): ChatSessionViewState { return ChatSessionController.createSession(dir, state, mode); }
  selectSession(dir: string, state: ChatSessionViewState, id: string): ChatSessionViewState { return ChatSessionController.selectSession(dir, state, id); }
  switchMode(dir: string, state: ChatSessionViewState, mode: string): ChatSessionViewState { return ChatSessionController.switchMode(dir, state, mode); }
  deleteSession(dir: string, state: ChatSessionViewState, id: string, mode: string): ChatSessionViewState { return ChatSessionController.deleteSession(dir, state, id, mode); }
  renameSession(dir: string, state: ChatSessionViewState, id: string, title: string): ChatSessionViewState { return ChatSessionController.renameSession(dir, state, id, title); }
  toggleSessionPinned(dir: string, state: ChatSessionViewState, id: string): ChatSessionViewState { return ChatSessionController.toggleSessionPinned(dir, state, id); }
  toggleTaskTrace(dir: string, state: ChatSessionViewState, id: string): ChatSessionViewState { return ChatSessionController.toggleTaskTrace(dir, state, id); }
  toggleThinking(dir: string, state: ChatSessionViewState, id: string): ChatSessionViewState { return ChatSessionController.toggleThinking(dir, state, id); }
  loadSession(dir: string, sessionId: string): ChatSessionRecord | null { return ChatSessionStorage.loadSession(dir, sessionId); }
  adoptImage(dir: string, sessionId: string, path: string): string { return ChatSessionStorage.adoptImageForSession(dir, sessionId, path); }
}
