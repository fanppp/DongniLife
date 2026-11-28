import { ChatMessage, chatMessageImagePaths } from '../../domain/chat/ChatSessionTypes';
import { CloudChatMessage } from '../../ports/model/CloudModelPort';
import { ImageEncodingPort } from '../../ports/platform/ImageEncodingPort';
import { normalizeChatImageAttachments, chatCloudUserContentWithImages, CHAT_CLOUD_IMAGE_MAX_COUNT } from '../../domain/chat/ChatImagePolicy';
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
    // 云端每请求只携带最新的 CHAT_CLOUD_IMAGE_MAX_COUNT 张；其余附件仍归档在会话里，
    // 只是不进本轮模型请求（工具上下文与归档用全量 originalPaths）。
    const originalPaths = urls.map((url: string): string => {
      const index = encodedUrls.findIndex((encoded: string): boolean => encoded.trim() === url);
      if (index < 0) throw new Error('图片与原图引用不匹配');
      return paths[index];
    });
    const sentUrls = urls.length > CHAT_CLOUD_IMAGE_MAX_COUNT ?
      urls.slice(urls.length - CHAT_CLOUD_IMAGE_MAX_COUNT) : urls.slice();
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
