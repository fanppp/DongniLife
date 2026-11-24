export interface ModelStreamActivity {
  id: string;
  label: string;
  kind: string;
  attempt: number;
  phase: string;
  startedAt: number;
  elapsedSeconds: number;
  idleSeconds: number;
  receivedBytes: number;
  contentChars: number;
  reasoningChars: number;
  responseCode: number;
  preview: string;
  repeating: boolean;
  buffered: boolean;
  finishReason: string;
}
