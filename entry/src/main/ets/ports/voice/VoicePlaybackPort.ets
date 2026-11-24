export interface AudioPlaybackCallbacks {
  onStarted?: () => void;
  onCompleted?: () => void;
  onError?: (message: string) => void;
}

export interface PcmStreamPlaybackCallbacks {
  onStarted?: () => void;
  onCompleted?: () => void;
  onError?: (message: string) => void;
}

export interface VoiceFilePlaybackPort {
  playFile(path: string, callbacks?: AudioPlaybackCallbacks): Promise<void>;
  pause(): Promise<void>;
  resume(): Promise<void>;
  stop(): Promise<void>;
}

export interface VoicePcmPlaybackPort {
  start(callbacks?: PcmStreamPlaybackCallbacks): Promise<void>;
  appendChunk(chunk: Uint8Array): void;
  markEnded(): void;
  pause(): Promise<void>;
  resume(): Promise<void>;
  stop(): Promise<void>;
}
