import { util } from '@kit.ArkTS';
import fs from '@ohos.file.fs';
import { VoiceTtsAssetPort } from '../../ports/voice/VoiceTtsAssetPort';
import { ChatSessionStorage } from '../../utils/ChatSessionStorage';
import { buildPcm16WavBytes, concatPcmChunks } from '../../utils/voice/PcmWav';

export class VoiceTtsAssetAdapter implements VoiceTtsAssetPort {
  private prepare(filesDir: string, sessionId: string, messageId: string): string {
    if (!ChatSessionStorage.sessionExists(filesDir, sessionId)) return '';
    ChatSessionStorage.ensureSessionAssetsDir(filesDir, sessionId);
    if (!ChatSessionStorage.sessionExists(filesDir, sessionId)) {
      ChatSessionStorage.deleteSessionAssetsDir(filesDir, sessionId);
      return '';
    }
    return ChatSessionStorage.sessionAssetPath(filesDir, sessionId, messageId + '-tts.wav');
  }

  private write(filesDir: string, sessionId: string, path: string, bytes: Uint8Array): string {
    let file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try { fs.writeSync(file.fd, bytes.buffer); } finally { fs.closeSync(file); }
    if (ChatSessionStorage.sessionExists(filesDir, sessionId)) return 'file://' + path;
    try { if (ChatSessionStorage.pathExists(path)) fs.unlinkSync(path); } catch (_error) {}
    ChatSessionStorage.deleteSessionAssetsDir(filesDir, sessionId);
    return '';
  }

  saveBase64(filesDir: string, sessionId: string, messageId: string, audio: string): string {
    let path = this.prepare(filesDir, sessionId, messageId);
    if (path.length === 0) return '';
    return this.write(filesDir, sessionId, path, new util.Base64Helper().decodeSync(audio));
  }

  savePcm(filesDir: string, sessionId: string, messageId: string, chunks: Uint8Array[]): string {
    let path = this.prepare(filesDir, sessionId, messageId);
    if (path.length === 0) return '';
    let bytes = buildPcm16WavBytes(concatPcmChunks(chunks), { sampleRate: 24000, channels: 1 });
    return this.write(filesDir, sessionId, path, bytes);
  }
}
