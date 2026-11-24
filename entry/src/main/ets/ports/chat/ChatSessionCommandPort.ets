import { ChatMessage, ChatSessionRecord } from '../../domain/chat/ChatSessionTypes';
import { ChatSessionViewState } from '../../domain/chat/ChatSessionViewState';
import { ChatVoiceMetadata } from '../../domain/chat/VoiceInteractionTypes';

export interface ChatUserMessageResult {
  state: ChatSessionViewState;
  status: string;
  task: string;
  message: ChatMessage;
}

export interface ChatSessionCommandPort {
  ensureActive(): ChatSessionViewState;
  nextMessageId(prefix?: string): string;
  nowMs(): number;
  prepareUserMessage(sessionId: string, input: string, imageUris: string[], nextId: () => string,
    now: () => number, voice?: ChatVoiceMetadata): ChatUserMessageResult;
  loadSession(sessionId: string): ChatSessionRecord | null;
  updateContextSummary(sessionId: string, summary: string, updatedAt: number,
    untilMessageId: string, count: number): ChatSessionViewState;
  appendToSession(sessionId: string, message: ChatMessage): ChatSessionViewState;
  updateMessageInSession(sessionId: string, messageId: string, content: string, trace?: string[]): ChatSessionViewState;
}
