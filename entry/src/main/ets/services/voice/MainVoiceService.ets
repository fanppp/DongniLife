import { ChatVoiceOrchestrator, ChatVoiceOrchestratorHost } from '../../pages/chat/ChatVoiceOrchestrator';
import { VoiceInteractionStatus, VoiceSessionSnapshot } from '../../pages/chat/VoiceInteractionTypes';
import { VoiceConfigPort, VoiceHostPort } from './VoiceHostPort';

export interface VoiceViewSnapshot { status: VoiceInteractionStatus; transcript: string; activeMessageId: string; }

export class MainVoiceService {
  private orchestrator: ChatVoiceOrchestrator | null = null;
  private ownerId: string = '';

  getOrCreate(host: ChatVoiceOrchestratorHost): ChatVoiceOrchestrator {
    if (this.orchestrator === null) this.orchestrator = new ChatVoiceOrchestrator(host);
    return this.orchestrator;
  }
  getOrCreateFromPort(port: VoiceHostPort): ChatVoiceOrchestrator {
    let contract = port.contract;
    contract.ttsConfig = port.config.readTtsConfig;
    return this.getOrCreate(contract);
  }

  acquire(ownerId: string, port: VoiceHostPort): ChatVoiceOrchestrator | null {
    if (ownerId.trim().length === 0) return null;
    if (this.ownerId.length > 0 && this.ownerId !== ownerId) return null;
    this.ownerId = ownerId;
    return this.getOrCreateFromPort(port);
  }

  release(ownerId: string): boolean {
    if (this.ownerId !== ownerId) return false;
    this.dispose();
    return true;
  }

  current(): ChatVoiceOrchestrator | null { return this.orchestrator; }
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
      this.orchestrator.dispose();
      this.orchestrator = null;
    }
    this.ownerId = '';
  }
}
