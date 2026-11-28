import { ChatMessage, chatMessageImagePaths } from '../../domain/chat/ChatSessionTypes';
import { CloudChatMessage } from '../../ports/model/CloudModelPort';
import { ImageEncodingPort } from '../../ports/platform/ImageEncodingPort';
import { normalizeChatImageAttachments, chatCloudUserContentWithImages } from '../../domain/chat/ChatImagePolicy';
import { ChatImageContextResult, ChatImagePreparationPort } from '../../ports/chat/ChatTurnPort';

export class ChatImageContextUseCase implements ChatImagePreparationPort {
  private readonly encoder: ImageEncodingPort;
  constructor(encoder: ImageEncodingPort) { this.encoder = encoder; }
  async prepare(messages: CloudChatMessage[], current: ChatMessage,
    requireActive: () => void): Promise<ChatImageContextResult> {
    let paths = chatMessageImagePaths(current);
    let urls: string[] = [];
    requireActive();
    for (let i = 0; i < paths.length; i++) {
      let encoded = await this.encoder.encodeUri(paths[i]);
      requireActive();
      urls.push(encoded);
    }
    const encodedUrls = urls.slice();
    urls = normalizeChatImageAttachments(urls);
    // 这里只负责编码 + 组装多模态 parts，不做图片预算裁剪——
    // 预算由 applyCloudImageBudget（唯一实现）在云端 messages 出口统一执行，主/子 Agent 共用。
    const originalPaths = urls.map((url: string): string => {
      const index = encodedUrls.findIndex((encoded: string): boolean => encoded.trim() === url);
      if (index < 0) throw new Error('图片与原图引用不匹配');
      return paths[index];
    });
    const sentUrls = urls.slice();
    if (sentUrls.length === 0) return { messages: messages, imageDataUrls: sentUrls, imagePaths: originalPaths };
    let target = -1;
    for (let i = messages.length - 1; i >= 0; i--) {
      if (messages[i].role === 'user') { target = i; break; }
    }
    if (target < 0) return { messages: messages, imageDataUrls: sentUrls, imagePaths: originalPaths };
    let next = messages.slice();
    next[target] = { role: 'user', content: chatCloudUserContentWithImages(current.content, sentUrls) };
    return { messages: next, imageDataUrls: sentUrls, imagePaths: originalPaths };
  }
}
