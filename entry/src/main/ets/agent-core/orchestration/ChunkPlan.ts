export interface ChunkPlan {
  chunkSize: number;
  maxBuffered: number;
}

export function splitIntoChunks(text: string, plan: ChunkPlan): string[] {
  if (plan.chunkSize <= 0 || plan.maxBuffered <= 0) {
    throw new Error('Chunk plan values must be positive.');
  }
  let chunks: string[] = [];
  for (let offset = 0; offset < text.length; offset += plan.chunkSize) {
    chunks.push(text.substring(offset, Math.min(offset + plan.chunkSize, text.length)));
  }
  return chunks;
}

/** Cooperative producer gate. Producers wait when buffered chunks reach the configured bound. */
export class BackpressureGate {
  private buffered: number = 0;
  private waiters: (() => void)[] = [];
  private maxBuffered: number;

  constructor(maxBuffered: number) {
    if (maxBuffered <= 0) throw new Error('maxBuffered must be positive.');
    this.maxBuffered = maxBuffered;
  }

  get bufferedCount(): number { return this.buffered; }

  async acquire(): Promise<void> {
    if (this.buffered < this.maxBuffered) {
      this.buffered += 1;
      return;
    }
    await new Promise<void>((resolve): void => { this.waiters.push(resolve); });
    this.buffered += 1;
  }

  release(): void {
    if (this.buffered > 0) this.buffered -= 1;
    let next = this.waiters.shift();
    if (next !== undefined) next();
  }
}
