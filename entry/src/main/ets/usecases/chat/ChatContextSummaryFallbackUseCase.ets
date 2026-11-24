import { ChatMessage } from '../../domain/chat/ChatSessionTypes';
import { buildLocalExtractiveChatSummary } from '../../domain/chat/ChatContextBudget';
import { ChatContextSummaryPort } from '../../ports/model/ChatContextSummaryPort';
import { ChatSummarySourceMessage } from '../../ports/model/ChatSummaryPort';

export class ChatContextSummaryFallbackUseCase {
  private readonly summary: ChatContextSummaryPort;
  private readonly cancelled: () => boolean;
  private readonly warn: (error: Error) => void;

  constructor(summary: ChatContextSummaryPort, cancelled: () => boolean, warn: (error: Error) => void) {
    this.summary = summary;
    this.cancelled = cancelled;
    this.warn = warn;
  }

  async summarize(previous: string, messages: ChatMessage[]): Promise<string> {
    if (this.cancelled()) throw new Error('cancelled');
    if (messages.length === 0 && previous.trim().length > 0) return previous.trim();
    try {
      let sources = messages.map((message: ChatMessage): ChatSummarySourceMessage =>
        ({ role: message.role, content: message.content }));
      let result = await this.summary.summarize(previous, sources);
      if (this.cancelled()) throw new Error('cancelled');
      if (result.length > 0) return result;
    } catch (error) {
      if (this.cancelled()) throw error as Error;
      try { this.warn(error as Error); } catch (_error) {}
    }
    return buildLocalExtractiveChatSummary(previous, messages);
  }
}
