export interface VoiceTtsAssetPort {
  saveBase64(filesDir: string, sessionId: string, messageId: string, audio: string): string;
  savePcm(filesDir: string, sessionId: string, messageId: string, chunks: Uint8Array[]): string;
}
