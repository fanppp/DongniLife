import { ChatStreamPersistencePort } from '../../ports/chat/ChatStreamPersistencePort';
import { ProfileShareStreamPort } from '../../ports/share/ProfileShareAnalysisPort';

export class ProfileShareStreamService extends ProfileShareStreamPort {
  private readonly stream: ChatStreamPersistencePort;
  private sessionId: string = '';
  private messageId: string = '';
  private content: string = '';
  constructor(stream: ChatStreamPersistencePort) {
    super();
    this.stream = stream;
  }
  reset(): void {
    this.sessionId = '';
    this.messageId = '';
    this.content = '';
    this.stream.reset();
  }
  begin(sessionId: string, messageId: string): void {
    this.reset();
    this.sessionId = sessionId;
    this.messageId = messageId;
  }
  schedule(sessionId: string, messageId: string, content: string): void {
    if (sessionId !== this.sessionId || messageId !== this.messageId) return;
    this.content = content;
    this.stream.schedule(sessionId, messageId, content, []);
  }
  finish(sessionId: string, messageId: string, content: string): void {
    if (sessionId !== this.sessionId || messageId !== this.messageId) return;
    this.sessionId = '';
    this.messageId = '';
    this.content = '';
    this.stream.finish(sessionId, messageId, content, []);
  }
  cancel(): void {
    if (this.sessionId.length > 0 && this.messageId.length > 0) {
      let content = this.content.trim().length > 0 ? this.content + '\n\n[已取消]' : '[已取消] 同频报告生成已取消。';
      this.stream.finish(this.sessionId, this.messageId, content, []);
    }
    this.reset();
  }
  dispose(): void {
    try { this.cancel(); } finally { this.stream.dispose(); }
  }
}
