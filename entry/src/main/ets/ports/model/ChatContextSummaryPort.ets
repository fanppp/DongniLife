import { ChatSummarySourceMessage } from './ChatSummaryPort';

export interface ChatContextSummaryPort {
  summarize(previousSummary: string, messages: ChatSummarySourceMessage[]): Promise<string>;
}
