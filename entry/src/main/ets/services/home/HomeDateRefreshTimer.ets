import { PeriodicSchedulerPort, PeriodicTimerHandle } from '../../ports/platform/PeriodicSchedulerPort';
import { HomeDateRefreshPort } from '../../ports/home/HomeDateRefreshPort';

export class HomeDateRefreshTimer implements HomeDateRefreshPort {
  private readonly scheduler: PeriodicSchedulerPort;
  private timer: PeriodicTimerHandle | null = null;
  private generation: number = 0;

  constructor(scheduler: PeriodicSchedulerPort) { this.scheduler = scheduler; }

  start(callback: () => void): void {
    if (this.timer !== null) return;
    let generation = ++this.generation;
    this.timer = this.scheduler.every(60000, (): void => {
      if (generation === this.generation && this.timer !== null) callback();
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
