import { DataSyncOperationCoordinator, DataSyncOperationKind } from './DataSyncOperationCoordinator';

export interface DataSyncLifecycleCallbacks {
  clearActivities: () => void;
  stopProgressTimer: () => void;
  startProgressTimer: () => void;
  refreshActivities: () => void;
  setRunning: (running: boolean) => void;
  setStartupRunning: (running: boolean) => void;
  resetProgress: (title: string, message: string) => void;
}

export class DataSyncLifecycleService {
  private readonly coordinator: DataSyncOperationCoordinator;
  constructor(coordinator?: DataSyncOperationCoordinator) {
    this.coordinator = coordinator === undefined ? new DataSyncOperationCoordinator() : coordinator;
  }

  begin(kind: DataSyncOperationKind, title: string, message: string, callbacks: DataSyncLifecycleCallbacks): number | null {
    let epoch = this.coordinator.begin(kind);
    if (epoch === null) return null;
    callbacks.clearActivities(); callbacks.stopProgressTimer();
    callbacks.setStartupRunning(kind === 'startup' || kind === 'startup-retry');
    callbacks.setRunning(true); callbacks.resetProgress(title, message); callbacks.startProgressTimer();
    return epoch;
  }

  end(callbacks: DataSyncLifecycleCallbacks): void {
    callbacks.refreshActivities(); callbacks.stopProgressTimer();
    callbacks.setStartupRunning(false); callbacks.setRunning(false); this.coordinator.end();
  }

  currentKind(): DataSyncOperationKind { return this.coordinator.currentKind(); }
  currentOperationId(): string { return this.coordinator.currentOperationId(); }
}
