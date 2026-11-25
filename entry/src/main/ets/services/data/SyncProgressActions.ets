import { SyncProgressTimer } from './SyncProgressTimer';
import { MainDataLifecyclePort } from '../../ports/data/MainDataLifecyclePort';
import { ModelStreamActivity } from '../../domain/data/ModelStreamActivity';

export interface SyncProgressActionBindings {
  publishElapsed: (seconds: number) => void;
  publishActivities: (activities: ModelStreamActivity[]) => void;
}

export class SyncProgressActions {
  private readonly timer: SyncProgressTimer;
  private readonly data: MainDataLifecyclePort;
  private readonly bindings: SyncProgressActionBindings;
  constructor(timer: SyncProgressTimer, data: MainDataLifecyclePort, bindings: SyncProgressActionBindings) {
    this.timer = timer; this.data = data; this.bindings = bindings;
  }
  start(reset: boolean): void {
    this.timer.start(reset, (seconds: number): void => {
      this.bindings.publishElapsed(seconds);
      this.refreshActivities();
    });
  }
  refreshActivities(): void { this.bindings.publishActivities(this.data.modelActivities(this.timer.startedAt)); }
  stop(): void { this.timer.stop(); }
}
