import { ChatMessage, ChatSessionRecord } from '../../domain/chat/ChatSessionTypes';
import { CloudChatContextPreparation } from '../../domain/chat/ChatPageViewModelTypes';
import { ChatContextCompositionPort, ChatImagePreparationPort, ChatImageContextResult, ChatPreparationPort,
  ChatRequestPreparationCallbacks } from '../../ports/chat/ChatTurnPort';

export class ChatRequestPreparationUseCase implements ChatPreparationPort {
  private readonly composer: ChatContextCompositionPort;
  private readonly images: ChatImagePreparationPort;
  constructor(composer: ChatContextCompositionPort, images: ChatImagePreparationPort) {
    this.composer = composer;
    this.images = images;
  }
  async prepare(session: ChatSessionRecord, message: ChatMessage,
    callbacks: ChatRequestPreparationCallbacks): Promise<ChatImageContextResult> {
    let context = await this.composer.compose(session, message);
    callbacks.requireActive();
    if (context.summaryUpdated) callbacks.onSummary(context.summary, context.summaryUntilMessageId, context.summaryMessageCount);
    callbacks.requireActive();
    if (context.noticeNeeded) callbacks.onNotice();
    callbacks.requireActive();
    if (context.usingCompressedContext) callbacks.onCompression(this.compressionLog(context));
    callbacks.requireActive();
    let result = await this.images.prepare(context.messages, message, callbacks.requireActive);
    callbacks.requireActive();
    return result;
  }
  private compressionLog(context: CloudChatContextPreparation): string {
    let prefix = 'ReAct 云端聊天复用已有压缩上下文';
    if (context.compressionAction === 'created') prefix = 'ReAct 云端聊天上下文已自动压缩';
    else if (context.compressionAction === 'updated') prefix = 'ReAct 云端聊天上下文已增量压缩';
    return prefix + '，压缩前估算 tokens：' + String(context.originalEstimatedTokens) +
      '，压缩后估算 tokens：' + String(context.estimatedTokens) + '，保留历史轮数：' +
      String(context.retainedRounds) + '，当前请求在末尾：' + (context.currentRequestAtTail ? '是' : '否') +
      '，压缩后仍超预算：' + (context.overBudgetAfterCompression ? '是' : '否');
  }
}
