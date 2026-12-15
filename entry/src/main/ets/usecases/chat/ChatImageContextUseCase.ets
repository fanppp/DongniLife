import { ChatMessage, chatMessageImagePaths } from '../../domain/chat/ChatSessionTypes';
import { CloudChatMessage } from '../../ports/model/CloudModelPort';
import { ImageEncodingPort } from '../../ports/platform/ImageEncodingPort';
import { PhotoTimePort } from '../../ports/platform/PhotoTimePort';
import { chatPhotoTimeNote } from '../../domain/chat/ChatPhotoTimeNote';
import { normalizeChatImageAttachments, chatCloudUserContentWithImages } from '../../domain/chat/ChatImagePolicy';
import { ChatImageContextResult, ChatImagePreparationPort } from '../../ports/chat/ChatTurnPort';

export class ChatImageContextUseCase implements ChatImagePreparationPort {
  private readonly encoder: ImageEncodingPort;
  private readonly photoTime: PhotoTimePort | undefined;
  constructor(encoder: ImageEncodingPort, photoTime?: PhotoTimePort) { this.encoder = encoder; this.photoTime = photoTime; }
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
    // 分析图片之前先读取每张照片的拍摄时间，写进发给模型的本轮消息；聊天记录本身不变。
    let note = '';
    if (this.photoTime !== undefined) {
      const times: (string | null)[] = [];
      for (let i = 0; i < originalPaths.length; i++) {
        times.push(await this.photoTime.takenAt(originalPaths[i]));
        requireActive();
      }
      note = chatPhotoTimeNote(times);
    }
    let text = note.length > 0 ? note + '\n' + current.content : current.content;
    let next = messages.slice();
    next[target] = { role: 'user', content: chatCloudUserContentWithImages(text, sentUrls) };
    return { messages: next, imageDataUrls: sentUrls, imagePaths: originalPaths };
  }
}
