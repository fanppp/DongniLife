import { ChatMessage, ChatSessionRecord } from './ChatSessionTypes';
import { CloudChatMessage } from '../../ports/model/CloudModelPort';

export { ChatMessage, ChatSessionRecord, CloudChatMessage };

export type ChatCloudContextCompressionAction = 'none' | 'created' | 'reused' | 'updated';

export interface CloudChatContextPreparation {
  messages: CloudChatMessage[];
  usingCompressedContext: boolean;
  summaryUpdated: boolean;
  noticeNeeded: boolean;
  compressionAction: ChatCloudContextCompressionAction;
  summary: string;
  summaryUntilMessageId: string;
  summaryMessageCount: number;
  estimatedTokens: number;
  originalEstimatedTokens: number;
  retainedRounds: number;
  currentRequestAtTail: boolean;
  overBudgetAfterCompression: boolean;
}
