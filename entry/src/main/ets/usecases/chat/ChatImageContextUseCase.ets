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
    urls = normalizeChatImageAttachments(urls);
    if (urls.length === 0) return { messages: messages, imageDataUrls: urls };
    let target = -1;
    for (let i = messages.length - 1; i >= 0; i--) {
      if (messages[i].role === 'user') { target = i; break; }
    }
    if (target < 0) return { messages: messages, imageDataUrls: urls };
    let next = messages.slice();
    next[target] = { role: 'user', content: chatCloudUserContentWithImages(current.content, urls) };
    return { messages: next, imageDataUrls: urls };
  }
}
