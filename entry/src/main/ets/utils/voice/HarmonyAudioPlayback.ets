import { media } from '@kit.MediaKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppLogger } from '../AppLogger';
import { AudioPlaybackCallbacks, VoiceFilePlaybackPort } from '../../ports/voice/VoicePlaybackPort';
export { AudioPlaybackCallbacks } from '../../ports/voice/VoicePlaybackPort';

export class HarmonyAudioPlayback implements VoiceFilePlaybackPort {
  private avPlayer: media.AVPlayer | null = null;
  private openedFile: fileIo.File | null = null;
  private lifecycleSerial: number = 0;
  private pendingStarts: Promise<void>[] = [];
  private pendingReleases: Promise<void>[] = [];
  private failedPlayers: media.AVPlayer[] = [];
  private failedFiles: fileIo.File[] = [];

  private static stripFileUri(path: string): string {
    let text = path.trim();
    if (text.indexOf('file://') === 0) {
      return text.substring('file://'.length);
    }
    return text;
  }

  async playFile(path: string, callbacks: AudioPlaybackCallbacks = {}): Promise<void> {
    let serial = ++this.lifecycleSerial;
    let work = this.startFile(path, callbacks, serial);
    this.pendingStarts.push(work);
    try { await work; }
    finally { this.pendingStarts = this.pendingStarts.filter((item: Promise<void>): boolean => item !== work); }
  }

  private async startFile(path: string, callbacks: AudioPlaybackCallbacks, serial: number): Promise<void> {
    let releases = this.pendingReleases.slice();
    releases.push(this.releaseTracked());
    await this.waitCleanup(releases);
    if (serial !== this.lifecycleSerial) return;
    let sourcePath = HarmonyAudioPlayback.stripFileUri(path);
    if (sourcePath.length === 0) {
      callbacks.onError?.('语音文件路径为空');
      return;
    }
    let file = await fileIo.open(sourcePath, fileIo.OpenMode.READ_ONLY);
    if (serial !== this.lifecycleSerial) {
      await this.closeFile(file);
      return;
    }
    this.openedFile = file;
    let player: media.AVPlayer;
    try {
      player = await media.createAVPlayer();
    } catch (error) {
      if (this.openedFile === file) {
        this.openedFile = null;
        await this.closeFile(file);
      }
      throw error as Error;
    }
    if (serial !== this.lifecycleSerial) {
      await this.releasePlayer(player);
      return;
    }
    this.avPlayer = player;
    player.on('stateChange', async (state: string, _reason: media.StateChangeReason) => {
      if (this.avPlayer !== player) {
        return;
      }
      if (state === 'initialized') {
        try {
          await player.prepare();
        } catch (e) {
          if (this.avPlayer !== player) {
            return;
          }
          let err = e as BusinessError;
          callbacks.onError?.('准备语音播放失败：' + err.message);
        }
        return;
      }
      if (state === 'prepared') {
        try {
          await player.play();
          if (this.avPlayer !== player) {
            return;
          }
          callbacks.onStarted?.();
        } catch (e) {
          if (this.avPlayer !== player) {
            return;
          }
          let err = e as BusinessError;
          callbacks.onError?.('启动语音播放失败：' + err.message);
        }
        return;
      }
      if (state === 'completed') {
        if (this.avPlayer !== player) {
          return;
        }
        callbacks.onCompleted?.();
        await this.stop();
      }
    });
    player.on('error', (err: BusinessError) => {
      if (this.avPlayer !== player) {
        return;
      }
      callbacks.onError?.('语音播放失败：' + err.message);
    });
    player.url = 'fd://' + String(file.fd);
  }

  async pause(): Promise<void> {
    let player = this.avPlayer;
    if (player === null) {
      return;
    }
    try {
      await player.pause();
    } catch (e) {
      AppLogger.warnCause('Voice.Audio', 'pause player failed', e as Error);
    }
  }

  async resume(): Promise<void> {
    let player = this.avPlayer;
    if (player === null) {
      return;
    }
    try {
      await player.play();
    } catch (e) {
      AppLogger.warnCause('Voice.Audio', 'resume player failed', e as Error);
    }
  }

  async stop(): Promise<void> {
    this.lifecycleSerial++;
    let pending = this.pendingStarts.slice();
    let releases = this.pendingReleases.slice();
    for (let i = 0; i < releases.length; i++) pending.push(releases[i]);
    pending.push(this.releaseTracked());
    await this.waitCleanup(pending);
  }

  private async waitCleanup(work: Promise<void>[]): Promise<void> {
    let outcomes: Promise<boolean>[] = work.map((item: Promise<void>): Promise<boolean> =>
      item.then((): boolean => true, (_error: Error): boolean => false));
    let results = await Promise.all(outcomes);
    if (results.some((result: boolean): boolean => !result)) throw new Error('voice_audio_cleanup_failed');
  }

  private async releaseTracked(): Promise<void> {
    let work = this.releaseCurrent();
    this.pendingReleases.push(work);
    try { await work; }
    finally { this.pendingReleases = this.pendingReleases.filter((item: Promise<void>): boolean => item !== work); }
  }

  private async releaseCurrent(): Promise<void> {
    let player = this.avPlayer;
    this.avPlayer = null;
    let file = this.openedFile;
    this.openedFile = null;
    let players = this.failedPlayers;
    let files = this.failedFiles;
    this.failedPlayers = [];
    this.failedFiles = [];
    if (player !== null) players.push(player);
    if (file !== null) files.push(file);
    let failed = false;
    for (let i = 0; i < players.length; i++) {
      try { await players[i].stop(); } catch (_error) {}
      try { await this.releasePlayer(players[i]); } catch (_error) { failed = true; }
    }
    for (let i = 0; i < files.length; i++) {
      try { await this.closeFile(files[i]); } catch (_error) { failed = true; }
    }
    if (failed) throw new Error('voice_audio_cleanup_failed');
  }

  private async releasePlayer(player: media.AVPlayer): Promise<void> {
    try { await player.release(); }
    catch (error) {
      this.failedPlayers.push(player);
      AppLogger.warnCause('Voice.Audio', 'release player failed', error as Error);
      throw new Error('voice_audio_cleanup_failed');
    }
  }

  private async closeFile(file: fileIo.File): Promise<void> {
    try { await fileIo.close(file); }
    catch (_error) {
      this.failedFiles.push(file);
      throw new Error('voice_audio_cleanup_failed');
    }
  }
}
