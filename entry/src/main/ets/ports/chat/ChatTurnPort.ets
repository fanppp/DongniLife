import { ChatMessage, ChatSessionRecord } from '../../domain/chat/ChatSessionTypes';
import { CloudChatMessage } from '../model/CloudModelPort';
import { CloudChatContextPreparation } from '../../domain/chat/ChatPageViewModelTypes';

export interface ChatImageContextResult { messages: CloudChatMessage[]; imageDataUrls: string[]; imagePaths?: string[]; }
export interface ChatContextCompositionPort {
  compose(session: ChatSessionRecord, message: ChatMessage): Promise<CloudChatContextPreparation>;
}
export interface ChatImagePreparationPort {
  prepare(messages: CloudChatMessage[], message: ChatMessage, requireActive: () => void): Promise<ChatImageContextResult>;
}
export interface ChatRequestPreparationCallbacks {
  requireActive: () => void;
  onSummary: (summary: string, untilMessageId: string, count: number) => void;
  onNotice: () => void;
  onCompression: (message: string) => void;
}
export interface ChatPreparationPort {
  prepare(session: ChatSessionRecord, message: ChatMessage,
    callbacks: ChatRequestPreparationCallbacks): Promise<ChatImageContextResult>;
}
export interface MainChatStreamFailureCallbacks {
  append: (content: string) => void;
  update: (content: string, trace: string[]) => void;
  log: (message: string) => void;
}
export interface MainChatTurnCallbacks extends MainChatStreamFailureCallbacks {
  loadSession: () => ChatSessionRecord | null;
  onSummary: (summary: string, untilMessageId: string, count: number) => void;
  onNotice: () => void;
}
export interface ChatTurnPort {
  runTurn(preparation: ChatPreparationPort, userMessage: ChatMessage, task: string,
    thinkingEnabled: boolean, callbacks: MainChatTurnCallbacks): Promise<void>;
}
