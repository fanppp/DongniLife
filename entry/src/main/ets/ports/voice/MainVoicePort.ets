import { VoiceInteractionStatus } from '../../domain/chat/VoiceInteractionTypes';
import { VoiceHostPort } from './VoiceHostPort';
import { VoiceSessionPort } from './VoiceSessionPort';

export interface VoiceViewSnapshot { status: VoiceInteractionStatus; transcript: string; activeMessageId: string; }

export abstract class MainVoicePort {
  abstract acquire(ownerId: string, port: VoiceHostPort): VoiceSessionPort | null;
  abstract release(ownerId: string): boolean;
  abstract viewSnapshot(): VoiceViewSnapshot | null;
  abstract dispose(): void;
  abstract settleCleanup(): Promise<boolean>;
}
