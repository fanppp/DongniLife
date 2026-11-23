import { ChatVoiceOrchestratorHost } from '../../pages/chat/ChatVoiceOrchestrator';
import { ChatVoiceTtsConfig } from '../../pages/chat/ChatVoiceOrchestrator';

export class VoiceConfigPort {
  readonly readTtsConfig: () => ChatVoiceTtsConfig;
  constructor(readTtsConfig: () => ChatVoiceTtsConfig) { this.readTtsConfig = readTtsConfig; }
}

export class VoiceHostPort {
  readonly contract: ChatVoiceOrchestratorHost;
  readonly config: VoiceConfigPort;
  constructor(contract: ChatVoiceOrchestratorHost, config: VoiceConfigPort) {
    this.contract = contract;
    this.config = config;
  }
}
