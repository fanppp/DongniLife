import { PeriodicSchedulerPort, PeriodicTimerHandle } from '../../ports/platform/PeriodicSchedulerPort';

class SystemPeriodicTimer implements PeriodicTimerHandle {
  private timerId: number;
  constructor(timerId: number) { this.timerId = timerId; }
  cancel(): void {
    if (this.timerId === -1) return;
    clearInterval(this.timerId);
    this.timerId = -1;
  }
}

export class SystemPeriodicScheduler implements PeriodicSchedulerPort {
  every(delayMs: number, callback: () => void): PeriodicTimerHandle {
    return new SystemPeriodicTimer(setInterval(callback, delayMs));
  }
}
