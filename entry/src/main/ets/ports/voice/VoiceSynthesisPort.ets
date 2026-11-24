export type MimoAudioFormat = 'wav' | 'pcm16';

export interface MimoVoiceConfig {
  baseUrl: string;
  apiKey: string;
  model: string;
  voice: string;
  stylePrompt?: string;
  readTimeoutMs?: number;
}

export interface MimoTtsSynthesisResult {
  audioBase64: string;
  model: string;
  voice: string;
  format: MimoAudioFormat;
}

export interface MimoTtsStreamRequestControl { cancel: () => void; }

export interface MimoTtsStreamCallbacks {
  onPcmChunk?: (chunk: Uint8Array) => void;
  onDone?: () => void;
  onRequest?: (control: MimoTtsStreamRequestControl) => void;
}

export interface MimoTtsStreamResult {
  model: string;
  voice: string;
  format: 'pcm16';
  chunkCount: number;
  byteLength: number;
}

export interface MimoTtsStreamConfig extends MimoVoiceConfig { stylePrompt?: string; }

export interface VoiceSynthesisPort {
  synthesizeSpeech(text: string, config: MimoVoiceConfig,
    onRequest?: (control: MimoTtsStreamRequestControl) => void): Promise<MimoTtsSynthesisResult>;
  synthesizeSpeechStream(text: string, config: MimoTtsStreamConfig,
    callbacks?: MimoTtsStreamCallbacks): Promise<MimoTtsStreamResult>;
  waitTtsCleanup(): Promise<boolean>;
}
