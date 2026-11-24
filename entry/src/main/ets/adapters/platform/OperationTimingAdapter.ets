import { systemDateTime } from '@kit.BasicServicesKit';
import { ManagedMonotonicClock, ManagedScheduledTask, ManagedScheduler } from '../../agent-core/runtime/OperationLifecycle';

export class OperationMonotonicClock implements ManagedMonotonicClock {
  monotonicNow(): number { return systemDateTime.getUptime(systemDateTime.TimeType.STARTUP, false); }
}

class OperationScheduledTask implements ManagedScheduledTask {
  private timerId: number;
  constructor(timerId: number) { this.timerId = timerId; }
  cancel(): void {
    if (this.timerId === -1) return;
    clearTimeout(this.timerId);
    this.timerId = -1;
  }
}

export class OperationScheduler implements ManagedScheduler {
  schedule(delayMs: number, callback: () => void): ManagedScheduledTask {
    return new OperationScheduledTask(setTimeout(callback, delayMs));
  }
}
