import { ChatMessage, ChatSessionRecord, ChatSessionSummary } from './ChatSessionTypes';

export interface ChatSessionViewState {
  sessions: ChatSessionSummary[];
  activeSessionId: string;
  activeMessages: ChatMessage[];
  mode: string;
  activeSession: ChatSessionRecord | null;
}
