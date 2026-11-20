import { ChatVoiceOrchestrator, ChatVoiceOrchestratorHost } from '../../pages/chat/ChatVoiceOrchestrator';
import { VoiceSessionSnapshot } from '../../pages/chat/VoiceInteractionTypes';

export class MainVoiceService {
  private orchestrator: ChatVoiceOrchestrator | null = null;

  getOrCreate(host: ChatVoiceOrchestratorHost): ChatVoiceOrchestrator {
    if (this.orchestrator === null) this.orchestrator = new ChatVoiceOrchestrator(host);
    return this.orchestrator;
  }

  current(): ChatVoiceOrchestrator | null { return this.orchestrator; }
  snapshot(): VoiceSessionSnapshot | null {
    return this.orchestrator === null ? null : this.orchestrator.snapshot();
  }
}
