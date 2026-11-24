export interface AsrRecognitionCallbacks {
  onStart?: (sessionId: string) => void;
  onPartialTranscript?: (transcript: string) => void;
  onFinalTranscript?: (transcript: string, isLast: boolean) => void;
  onComplete?: (transcript: string) => void;
  onError?: (message: string) => void;
}

export interface HarmonyAsrStartOptions {
  language: string;
  sessionId: string;
}

export interface VoiceRecognitionPort {
  start(callbacks: AsrRecognitionCallbacks, options: HarmonyAsrStartOptions): Promise<void>;
  finish(): void;
  shutdown(): void;
  settleCleanup(): Promise<boolean>;
}
