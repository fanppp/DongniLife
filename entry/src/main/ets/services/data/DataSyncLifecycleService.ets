import { DataSyncOperationKind } from '../../ports/data/DataSyncCommandPort';
import { DataSyncLifecycleCallbacks, DataSyncLifecyclePort } from '../../ports/data/DataSyncLifecyclePort';
import { ManagedCancellationToken, ManagedOperation, ManagedResource, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';
export { DataSyncLifecycleCallbacks } from '../../ports/data/DataSyncLifecyclePort';

class DataSyncWorkResource implements ManagedResource {
  private readonly finished: Promise<void>;
  private complete: () => void = (): void => {};
  constructor() { this.finished = new Promise<void>((resolve: () => void): void => { this.complete = resolve; }); }
  release(): void { this.complete(); }
  async close(): Promise<void> { await this.finished; }
}

export class DataSyncLifecycleService implements DataSyncLifecyclePort {
  private epoch: number = 0;
  private kind: DataSyncOperationKind = 'manual';
  private ending: boolean = false;
  private readonly createOperation: (id: string) => ManagedOperation<void>;
  private operation: ManagedOperation<void> | null = null;
  private retainedOperation: ManagedOperation<void> | null = null;
  private work: DataSyncWorkResource | null = null;
  constructor(createOperation: (id: string) => ManagedOperation<void> =
    (id: string): ManagedOperation<void> => new ManagedOperation<void>(id, id)) {
    this.createOperation = createOperation;
  }

  begin(kind: DataSyncOperationKind, title: string, message: string, callbacks: DataSyncLifecycleCallbacks): number | null {
    if (this.retainedOperation !== null || this.operation !== null || this.ending) return null;
    let epoch = ++this.epoch;
    this.kind = kind;
    try {
      this.operation = this.createOperation(kind + '-' + epoch.toString());
      this.work = new DataSyncWorkResource();
      this.operation.resources.register('provider', this.work);
      if (!this.operation.start()) throw new Error('sync operation could not start');
      callbacks.clearActivities(); callbacks.stopProgressTimer();
      callbacks.setStartupRunning(kind === 'startup' || kind === 'startup-retry');
      callbacks.setRunning(true); callbacks.resetProgress(title, message); callbacks.startProgressTimer();
      return epoch;
    } catch (error) {
      this.ending = true;
      try { this.cleanup(callbacks, false); }
      finally {
        if (this.work !== null) this.work.release();
        this.cancelCurrent();
        if (this.operation !== null) this.retainUntilDrained(this.operation);
        this.work = null; this.operation = null; this.ending = false;
      }
      throw error as Error;
    }
  }

  end(epoch: number, callbacks: DataSyncLifecycleCallbacks, failure?: Error): boolean {
    if (this.operation === null || this.ending || epoch !== this.epoch) return false;
    this.ending = true;
    let error: Error | null = null;
    try { error = this.cleanup(callbacks, true); }
    finally {
      if (this.work !== null) this.work.release();
      if (this.operation !== null) {
        if (error !== null) this.operation.finishFailure(error);
        else if (failure !== undefined) this.operation.finishFailure(failure);
        else this.operation.finishSuccess(undefined);
        this.retainUntilDrained(this.operation);
      }
      this.work = null; this.operation = null; this.ending = false;
    }
    if (error !== null) throw error;
    return true;
  }

  private retainUntilDrained(operation: ManagedOperation<void>): void {
    this.retainedOperation = operation;
    operation.whenTerminal().then((): void => {
      operation.resources.onActiveCountAtMost(0, (): void => {
        if (this.retainedOperation === operation) this.retainedOperation = null;
      });
    });
  }

  async settlePrevious(): Promise<boolean> {
    let operation = this.operation === null ? this.retainedOperation : this.operation;
    if (operation === null) return true;
    await operation.whenTerminal();
    if (operation.resources.activeCount() !== 0) return false;
    if (this.retainedOperation === operation) this.retainedOperation = null;
    return true;
  }

  private cleanup(callbacks: DataSyncLifecycleCallbacks, refresh: boolean): Error | null {
    let firstError: Error | null = null;
    let actions: Array<() => void> = [];
    if (refresh) actions.push((): void => { callbacks.refreshActivities(); });
    actions.push((): void => { callbacks.stopProgressTimer(); });
    actions.push((): void => { callbacks.setStartupRunning(false); });
    actions.push((): void => { callbacks.setRunning(false); });
    for (let i = 0; i < actions.length; i++) {
      try { actions[i](); } catch (error) { if (firstError === null) firstError = error as Error; }
    }
    return firstError;
  }

  currentKind(): DataSyncOperationKind { return this.kind; }
  currentOperationId(): string { return this.operation === null ? '' : this.operation.operationId; }
  cancelCurrent(): void { if (this.operation !== null) this.operation.abort('cancelled'); }
  cancellation(epoch: number): ManagedCancellationToken | null {
    return epoch === this.epoch && this.operation !== null ?
      this.operation.cancellation : null;
  }
  resources(epoch: number): ManagedResourceRegistry | null {
    return epoch === this.epoch && this.operation !== null ?
      this.operation.resources : null;
  }
  isActive(epoch: number): boolean {
    return !this.ending && epoch === this.epoch && this.operation !== null && this.operation.acceptsEvents();
  }
}
