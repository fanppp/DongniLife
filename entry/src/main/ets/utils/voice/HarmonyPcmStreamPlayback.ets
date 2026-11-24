import { audio } from '@kit.AudioKit';
import { AppLogger } from '../AppLogger';
import { PcmStreamPlaybackCallbacks, VoicePcmPlaybackPort } from '../../ports/voice/VoicePlaybackPort';
export { PcmStreamPlaybackCallbacks } from '../../ports/voice/VoicePlaybackPort';

interface QueuedPcmChunk {
  bytes: Uint8Array;
  offset: number;
}

const PCM_SILENCE_DRAIN_LIMIT: number = 8;

// 专门播放 MiMO 流式 TTS 的 24kHz/mono/S16LE PCM chunk；缓存复播继续交给 AVPlayer 文件播放封装。
export class HarmonyPcmStreamPlayback implements VoicePcmPlaybackPort {
  private renderer: audio.AudioRenderer | null = null;
  private callbacks: PcmStreamPlaybackCallbacks = {};
  private queue: QueuedPcmChunk[] = [];
  private ended: boolean = false;
  private started: boolean = false;
  private stopped: boolean = false;
  private completionScheduled: boolean = false;
  private silenceDrainCount: number = 0;
  private lifecycleSerial: number = 0;
  private pendingStarts: Promise<void>[] = [];
  private pendingReleases: Promise<void>[] = [];
  private failedRenderers: audio.AudioRenderer[] = [];

  async start(callbacks: PcmStreamPlaybackCallbacks = {}): Promise<void> {
    let serial = ++this.lifecycleSerial;
    let work = this.startRenderer(callbacks, serial);
    this.pendingStarts.push(work);
    try { await work; }
    finally { this.pendingStarts = this.pendingStarts.filter((item: Promise<void>): boolean => item !== work); }
  }

  private async startRenderer(callbacks: PcmStreamPlaybackCallbacks, serial: number): Promise<void> {
    let releases = this.pendingReleases.slice();
    releases.push(this.releaseTracked());
    await this.waitCleanup(releases);
    if (serial !== this.lifecycleSerial) return;
    this.callbacks = callbacks;
    this.queue = [];
    this.ended = false;
    this.started = false;
    this.stopped = false;
    this.completionScheduled = false;
    this.silenceDrainCount = 0;
    let renderer = await audio.createAudioRenderer({
      streamInfo: {
        samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_24000,
        channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      },
      rendererInfo: {
        usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
        rendererFlags: 0
      }
    });
    if (!this.startStillCurrent(serial)) {
      await this.releaseDetachedRenderer(renderer);
      return;
    }
    this.renderer = renderer;
    renderer.on('writeData', (buffer: ArrayBuffer) => this.fillBuffer(buffer));
    try { await renderer.start(); }
    catch (error) {
      if (this.renderer === renderer) {
        this.renderer = null;
        await this.releaseDetachedRenderer(renderer);
      }
      throw error as Error;
    }
    if (!this.startStillCurrent(serial)) {
      if (this.renderer === renderer) {
        this.renderer = null;
        await this.releaseDetachedRenderer(renderer);
      }
      return;
    }
    this.started = true;
    callbacks.onStarted?.();
  }

  appendChunk(chunk: Uint8Array): void {
    if (this.stopped || chunk.byteLength === 0) {
      return;
    }
    let exact = new Uint8Array(chunk.byteLength);
    for (let index = 0; index < chunk.byteLength; index++) {
      exact[index] = chunk[index];
    }
    this.queue.push({ bytes: exact, offset: 0 });
    this.silenceDrainCount = 0;
  }

  markEnded(): void {
    this.ended = true;
  }

  async pause(): Promise<void> {
    if (this.renderer === null || !this.started || this.stopped) {
      return;
    }
    await this.renderer.pause();
  }

  async resume(): Promise<void> {
    if (this.renderer === null || !this.started || this.stopped) {
      return;
    }
    await this.renderer.start();
  }

  async stop(): Promise<void> {
    this.lifecycleSerial++;
    this.stopped = true;
    let work = this.pendingStarts.slice();
    let releases = this.pendingReleases.slice();
    for (let i = 0; i < releases.length; i++) work.push(releases[i]);
    let failed = false;
    try { await this.waitCleanup(work); } catch (_error) { failed = true; }
    try { await this.releaseTracked(); } catch (_error) { failed = true; }
    if (failed) throw new Error('voice_pcm_cleanup_failed');
  }

  private async waitCleanup(work: Promise<void>[]): Promise<void> {
    let outcomes: Promise<boolean>[] = work.map((item: Promise<void>): Promise<boolean> =>
      item.then((): boolean => true, (_error: Error): boolean => false));
    let results = await Promise.all(outcomes);
    if (results.some((result: boolean): boolean => !result)) throw new Error('voice_pcm_cleanup_failed');
  }

  private async releaseTracked(): Promise<void> {
    let work = this.releaseCurrentRenderer();
    this.pendingReleases.push(work);
    try { await work; }
    finally { this.pendingReleases = this.pendingReleases.filter((item: Promise<void>): boolean => item !== work); }
  }

  private startStillCurrent(serial: number): boolean {
    return serial === this.lifecycleSerial && !this.stopped;
  }

  private async releaseCurrentRenderer(): Promise<void> {
    let renderer = this.renderer;
    this.renderer = null;
    this.stopped = true;
    this.queue = [];
    let renderers = this.failedRenderers;
    this.failedRenderers = [];
    if (renderer !== null) renderers.push(renderer);
    let failed = false;
    for (let i = 0; i < renderers.length; i++) {
      try { await this.releaseDetachedRenderer(renderers[i]); } catch (_error) { failed = true; }
    }
    if (failed) throw new Error('voice_pcm_cleanup_failed');
  }

  private async releaseDetachedRenderer(renderer: audio.AudioRenderer): Promise<void> {
    try {
      renderer.off('writeData');
    } catch (e) {
    }
    try {
      await renderer.stop();
    } catch (e) {
    }
    try {
      await renderer.release();
    } catch (e) {
      this.failedRenderers.push(renderer);
      AppLogger.warnCause('Voice.PcmPlayback', 'release detached renderer failed', e as Error);
      throw new Error('voice_pcm_cleanup_failed');
    }
  }

  private fillBuffer(buffer: ArrayBuffer): audio.AudioDataCallbackResult {
    let output = new Uint8Array(buffer);
    let written = 0;
    while (written < output.byteLength && this.queue.length > 0) {
      let chunk = this.queue[0];
      let available = chunk.bytes.byteLength - chunk.offset;
      let writable = Math.min(output.byteLength - written, available);
      for (let index = 0; index < writable; index++) {
        output[written + index] = chunk.bytes[chunk.offset + index];
      }
      written += writable;
      chunk.offset += writable;
      if (chunk.offset >= chunk.bytes.byteLength) {
        this.queue.shift();
      }
    }
    for (let index = written; index < output.byteLength; index++) {
      output[index] = 0;
    }
    if (this.ended && this.queue.length === 0) {
      this.silenceDrainCount++;
      if (this.silenceDrainCount >= PCM_SILENCE_DRAIN_LIMIT) {
        this.scheduleCompletion();
      }
    }
    return audio.AudioDataCallbackResult.VALID;
  }

  private scheduleCompletion(): void {
    if (this.completionScheduled || this.stopped) {
      return;
    }
    this.completionScheduled = true;
    setTimeout(() => {
      if (this.stopped) {
        return;
      }
      this.callbacks.onCompleted?.();
      this.stop().catch((e: Error) => {
        AppLogger.warnCause('Voice.PcmPlayback', 'stop after stream completion failed', e);
      });
    }, 0);
  }
}
