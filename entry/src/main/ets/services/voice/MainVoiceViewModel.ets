import { MainVoicePort, VoiceViewSnapshot } from '../../ports/voice/MainVoicePort';
import { VoiceHostPort } from '../../ports/voice/VoiceHostPort';
import { VoiceSessionPort } from '../../ports/voice/VoiceSessionPort';

export class MainVoiceViewModel {
  private readonly service: MainVoicePort;
  private readonly host: () => VoiceHostPort;
  private readonly ownerId: string;
  constructor(service: MainVoicePort, host: () => VoiceHostPort, ownerId: string) {
    this.service = service;
    this.host = host;
    this.ownerId = ownerId;
  }
  snapshot(): VoiceViewSnapshot | null { return this.service.viewSnapshot(); }
  release(): void { this.service.release(this.ownerId); }
  settleCleanup(): Promise<boolean> { return this.service.settleCleanup(); }
  private session(): VoiceSessionPort {
    let session = this.service.acquire(this.ownerId, this.host());
    if (session === null) throw new Error('Voice service is owned by another page.');
    return session;
  }
  toggleInput(): Promise<void> { return this.session().toggleVoiceInput(); }
  stopInput(): Promise<void> { return this.session().stopVoiceInput(); }
  play(messageId: string, text: string): Promise<void> {
    return this.session().playAssistantMessageVoice(messageId, text);
  }
  replay(messageId: string, text: string): Promise<void> {
    return this.session().replayAssistantMessageVoice(messageId, text);
  }
}
