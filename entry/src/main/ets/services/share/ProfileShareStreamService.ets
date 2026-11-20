import { MainChatStreamPersistenceService } from '../chat/MainChatStreamPersistenceService';
import { ChatStreamDisplaySnapshot } from '../../pages/chat/ChatStreamDisplayPacer';

export class ProfileShareStreamService {
  private readonly stream: MainChatStreamPersistenceService;
  constructor(onFlush: (sessionId: string, messageId: string, content: string) => void,
    onDisplay: (snapshot: ChatStreamDisplaySnapshot) => void) {
    this.stream = new MainChatStreamPersistenceService(
      (sessionId: string, messageId: string, content: string, trace: string[]): void =>
        onFlush(sessionId, messageId, content), onDisplay);
  }
  reset(): void { this.stream.reset(); }
  schedule(sessionId: string, messageId: string, content: string): void {
    this.stream.schedule(sessionId, messageId, content, []);
  }
  finish(sessionId: string, messageId: string, content: string): void {
    this.stream.finish(sessionId, messageId, content, []);
  }
}
