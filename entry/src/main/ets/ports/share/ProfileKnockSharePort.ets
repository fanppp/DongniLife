import { ProfileShareEnvelope } from '../../domain/share/ProfileShareTypes';

export interface ProfileShareReceivedEvent {
  profileText: string;
  rawText: string;
  title: string;
  sourceUri: string;
  source: string;
  generatedAt: string;
  receivedAt: string;
}

export interface ProfileKnockShareCallbacks {
  buildLocalProfile: () => ProfileShareEnvelope;
  onProfileReceived: (event: ProfileShareReceivedEvent) => Promise<void>;
  onLog: (message: string) => void;
}

export interface ProfileKnockSharePort {
  initialize(filesDir: string, callbacks: ProfileKnockShareCallbacks): Promise<void>;
  dispose(): void;
  settleCleanup(): Promise<boolean>;
}
