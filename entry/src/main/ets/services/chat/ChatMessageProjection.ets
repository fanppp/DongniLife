import { ChatMessage, chatMessageImagePaths, splitAssistantThinkingContent } from '../../domain/chat/ChatSessionTypes';
import { ChatStreamDisplaySnapshot, createEmptyChatStreamDisplaySnapshot } from '../../domain/chat/ChatStreamDisplayPacer';

function copyDisplaySnapshot(snapshot: ChatStreamDisplaySnapshot): ChatStreamDisplaySnapshot {
  return { sessionId: snapshot.sessionId, messageId: snapshot.messageId, targetContentLength: snapshot.targetContentLength,
    visibleContent: snapshot.visibleContent, visibleTrace: snapshot.visibleTrace.slice(), active: snapshot.active,
    complete: snapshot.complete };
}

export class ChatDisplayViewModel {
  private cloud: ChatStreamDisplaySnapshot = createEmptyChatStreamDisplaySnapshot();
  private share: ChatStreamDisplaySnapshot = createEmptyChatStreamDisplaySnapshot();
  private shareRequestActive: boolean = false;
  private chatBusy: boolean = false;
  private plannerBusy: boolean = false;
  private disposed: boolean = false;

  updateCloud(snapshot: ChatStreamDisplaySnapshot): void { if (!this.disposed) this.cloud = copyDisplaySnapshot(snapshot); }
  updateShare(snapshot: ChatStreamDisplaySnapshot): void { if (!this.disposed) this.share = copyDisplaySnapshot(snapshot); }
  setShareRequestActive(active: boolean): void { if (!this.disposed) this.shareRequestActive = active; }
  setChatBusy(busy: boolean): void { if (!this.disposed) this.chatBusy = busy; }
  setPlannerBusy(busy: boolean): void { if (!this.disposed) this.plannerBusy = busy; }
  isBusy(): boolean { return this.chatBusy || this.plannerBusy; }
  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.cloud = createEmptyChatStreamDisplaySnapshot();
    this.share = createEmptyChatStreamDisplaySnapshot();
    this.shareRequestActive = false;
    this.chatBusy = false;
    this.plannerBusy = false;
  }

  messages(messages: ChatMessage[], sessionId: string, revision: number): ChatMessage[] {
    if ((this.shareRequestActive || this.share.active) && this.share.sessionId === sessionId &&
      this.share.messageId.length > 0) {
      return projectChatMessages(messages, sessionId, this.share, revision, this.shareRequestActive);
    }
    return projectChatMessages(messages, sessionId, this.cloud, revision, false);
  }
}

export function projectChatMessages(messages: ChatMessage[], sessionId: string,
  snapshot: ChatStreamDisplaySnapshot, version: number, requestActive: boolean): ChatMessage[] {
  if (snapshot.sessionId !== sessionId || snapshot.messageId.length === 0) return messages;
  let projected: ChatMessage[] = [];
  let matched = false;
  let parts = splitAssistantThinkingContent(snapshot.visibleContent);
  for (let i = 0; i < messages.length; i++) {
    let message = messages[i];
    if (message.id !== snapshot.messageId) {
      projected.push(message);
      continue;
    }
    matched = true;
    let rendered: ChatMessage = {
      id: message.id, role: message.role, kind: message.kind, content: parts.content,
      thinkingContent: parts.thinkingContent, thinkingCollapsed: message.thinkingCollapsed,
      trace: snapshot.visibleTrace.slice(), collapsed: message.collapsed, createdAt: message.createdAt,
      imagePath: message.imagePath, imagePaths: chatMessageImagePaths(message),
      streamingActive: snapshot.active || requestActive, streamingVersion: version
    };
    if (message.voice !== undefined) rendered.voice = message.voice;
    projected.push(rendered);
  }
  return matched ? projected : messages;
}
