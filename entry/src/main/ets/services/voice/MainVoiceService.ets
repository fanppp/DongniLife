import { VoiceSessionSnapshot } from '../../domain/chat/VoiceInteractionTypes';
import { VoiceHostPort } from '../../ports/voice/VoiceHostPort';
import { MainVoicePort, VoiceViewSnapshot } from '../../ports/voice/MainVoicePort';
import { VoiceSessionPort } from '../../ports/voice/VoiceSessionPort';

export class MainVoiceService extends MainVoicePort {
  private orchestrator: VoiceSessionPort | null = null;
  private ownerId: string = '';
  private draining: VoiceSessionPort[] = [];
  private pendingCleanup: Promise<boolean> | null = null;
  private readonly createSession: (host: VoiceHostPort) => VoiceSessionPort;

  constructor(createSession: (host: VoiceHostPort) => VoiceSessionPort) {
    super();
    this.createSession = createSession;
  }

  private getOrCreate(host: VoiceHostPort): VoiceSessionPort {
    if (this.orchestrator === null) this.orchestrator = this.createSession(host);
    return this.orchestrator;
  }
  private getOrCreateFromPort(port: VoiceHostPort): VoiceSessionPort {
    let contract = port.contract;
    contract.ttsConfig = port.config.readTtsConfig;
    return this.getOrCreate(port);
  }

  acquire(ownerId: string, port: VoiceHostPort): VoiceSessionPort | null {
    if (ownerId.trim().length === 0) return null;
    if (this.draining.length > 0 || this.pendingCleanup !== null) {
      this.settleCleanup().catch((_error: Error): void => {});
      return null;
    }
    if (this.ownerId.length > 0 && this.ownerId !== ownerId) return null;
    let orchestrator = this.getOrCreateFromPort(port);
    this.ownerId = ownerId;
    return orchestrator;
  }

  release(ownerId: string): boolean {
    if (this.ownerId !== ownerId) return false;
    this.dispose();
    return true;
  }

  current(): VoiceSessionPort | null { return this.orchestrator; }
  snapshot(): VoiceSessionSnapshot | null {
    return this.orchestrator === null ? null : this.orchestrator.snapshot();
  }
  viewSnapshot(): VoiceViewSnapshot | null {
    let snapshot = this.snapshot();
    if (snapshot === null) return null;
    return {
      status: snapshot.status,
      transcript: snapshot.partialTranscript.length > 0 ? snapshot.partialTranscript : snapshot.finalTranscript,
      activeMessageId: snapshot.status === 'speaking' || snapshot.status === 'paused' || snapshot.status === 'synthesizing' ?
        snapshot.activeMessageId : ''
    };
  }

  dispose(): void {
    if (this.orchestrator !== null) {
      let previous = this.orchestrator;
      if (this.draining.indexOf(previous) < 0) this.draining.push(previous);
      try {
        previous.dispose();
        this.orchestrator = null;
        this.ownerId = '';
      }
      finally {
        this.settleCleanup().catch((_error: Error): void => {});
      }
    }
    this.ownerId = '';
  }

  settleCleanup(): Promise<boolean> {
    if (this.pendingCleanup !== null) return this.pendingCleanup;
    if (this.draining.length === 0) return Promise.resolve(true);
    let pending = this.settleDraining().finally((): void => {
      if (this.pendingCleanup === pending) this.pendingCleanup = null;
    });
    this.pendingCleanup = pending;
    return pending;
  }

  private async settleDraining(): Promise<boolean> {
    let pending = this.draining.slice();
    for (let i = 0; i < pending.length; i++) {
      let cleaned = false;
      try { cleaned = await pending[i].settleCleanup(); } catch (_error) {}
      if (cleaned) {
        this.draining = this.draining.filter((item: VoiceSessionPort): boolean => item !== pending[i]);
        if (this.orchestrator === pending[i]) { this.orchestrator = null; this.ownerId = ''; }
      }
    }
    return this.draining.length === 0;
  }
}
