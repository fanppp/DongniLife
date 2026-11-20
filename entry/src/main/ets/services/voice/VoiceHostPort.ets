import { ChatVoiceOrchestratorHost } from '../../pages/chat/ChatVoiceOrchestrator';

export class VoiceHostPort {
  readonly contract: ChatVoiceOrchestratorHost;
  constructor(contract: ChatVoiceOrchestratorHost) { this.contract = contract; }
}
