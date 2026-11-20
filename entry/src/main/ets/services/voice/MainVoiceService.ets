import { ChatVoiceOrchestrator, ChatVoiceOrchestratorHost } from '../../pages/chat/ChatVoiceOrchestrator';

export class MainVoiceService {
  private orchestrator: ChatVoiceOrchestrator | null = null;

  getOrCreate(host: ChatVoiceOrchestratorHost): ChatVoiceOrchestrator {
    if (this.orchestrator === null) this.orchestrator = new ChatVoiceOrchestrator(host);
    return this.orchestrator;
  }

  current(): ChatVoiceOrchestrator | null { return this.orchestrator; }
}
