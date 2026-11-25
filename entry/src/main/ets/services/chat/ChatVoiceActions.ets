import { MainVoiceViewModel } from '../../services/voice/MainVoiceViewModel';
import { VoiceViewSnapshot } from '../../ports/voice/MainVoicePort';

export interface ChatVoiceActionBindings {
  ensureLogin: () => boolean;
  notifyFailure: (error: Error) => void;
}

export class ChatVoiceActions {
  private readonly voice: MainVoiceViewModel;
  private readonly bindings: ChatVoiceActionBindings;
  constructor(voice: MainVoiceViewModel, bindings: ChatVoiceActionBindings) {
    this.voice = voice;
    this.bindings = bindings;
  }
  release(): void { this.voice.release(); }
  snapshot(): VoiceViewSnapshot | null { return this.voice.snapshot(); }
  async toggle(): Promise<void> {
    if (!this.bindings.ensureLogin()) return;
    try { await this.voice.toggleInput(); } catch (error) { this.bindings.notifyFailure(error as Error); }
  }
  async stop(): Promise<void> {
    try { await this.voice.stopInput(); } catch (error) { this.bindings.notifyFailure(error as Error); }
  }
  async play(messageId: string, text: string): Promise<void> {
    if (!this.bindings.ensureLogin()) return;
    try { await this.voice.play(messageId, text); } catch (error) { this.bindings.notifyFailure(error as Error); }
  }
  async replay(messageId: string, text: string): Promise<void> {
    if (!this.bindings.ensureLogin()) return;
    try { await this.voice.replay(messageId, text); } catch (error) { this.bindings.notifyFailure(error as Error); }
  }
}
