import { VoiceSessionSnapshot } from '../../domain/chat/VoiceInteractionTypes';

export abstract class VoiceSessionPort {
  abstract snapshot(): VoiceSessionSnapshot;
  abstract toggleVoiceInput(): Promise<void>;
  abstract stopVoiceInput(): Promise<void>;
  abstract playAssistantMessageVoice(messageId: string, text: string): Promise<void>;
  abstract replayAssistantMessageVoice(messageId: string, text: string): Promise<void>;
  abstract dispose(): void;
  abstract settleCleanup(): Promise<boolean>;
}
