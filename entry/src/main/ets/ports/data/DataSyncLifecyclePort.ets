import { DataSyncOperationKind } from './DataSyncCommandPort';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';

export interface DataSyncLifecycleCallbacks {
  clearActivities: () => void;
  stopProgressTimer: () => void;
  startProgressTimer: () => void;
  refreshActivities: () => void;
  setRunning: (running: boolean) => void;
  setStartupRunning: (running: boolean) => void;
  resetProgress: (title: string, message: string) => void;
}

export interface DataSyncLifecyclePort {
  begin(kind: DataSyncOperationKind, title: string, message: string, callbacks: DataSyncLifecycleCallbacks): number | null;
  end(epoch: number, callbacks: DataSyncLifecycleCallbacks, failure?: Error): boolean;
  currentOperationId(): string;
  isActive(epoch: number): boolean;
  cancelCurrent?(): void;
  cancellation?(epoch: number): ManagedCancellationToken | null;
  resources?(epoch: number): ManagedResourceRegistry | null;
  settlePrevious?(): Promise<boolean>;
}
