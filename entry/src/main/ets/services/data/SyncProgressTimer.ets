import { PeriodicSchedulerPort, PeriodicTimerHandle } from '../../ports/platform/PeriodicSchedulerPort';
import { WallClockPort } from '../../ports/platform/WallClockPort';

export class SyncProgressTimer {
  private readonly scheduler: PeriodicSchedulerPort;
  private readonly clock: WallClockPort;
  private timer: PeriodicTimerHandle | null = null;
  private generation: number = 0;
  private started: number = 0;

  constructor(scheduler: PeriodicSchedulerPort, clock: WallClockPort) {
    this.scheduler = scheduler;
    this.clock = clock;
  }

  get startedAt(): number { return this.started; }

  start(reset: boolean, onTick: (elapsedSeconds: number) => void): void {
    if (reset) this.started = this.clock.nowMs();
    if (this.timer !== null) return;
    let generation = ++this.generation;
    this.timer = this.scheduler.every(1000, (): void => {
      if (generation !== this.generation || this.timer === null) return;
      onTick(Math.floor((this.clock.nowMs() - this.started) / 1000));
    });
  }

  stop(): void {
    this.generation++;
    if (this.timer === null) return;
    let timer = this.timer;
    this.timer = null;
    timer.cancel();
  }
}
