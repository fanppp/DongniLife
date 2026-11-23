export type DataSyncOperationKind = 'manual' | 'collection' | 'startup' | 'startup-retry' | 'mail' | 'calendar';

export class DataSyncOperationCoordinator {
  private busy: boolean = false;
  private epoch: number = 0;
  private kind: DataSyncOperationKind = 'manual';
  private operationId: string = '';

  begin(kind: DataSyncOperationKind): number | null {
    if (this.busy) return null;
    this.busy = true;
    this.kind = kind;
    this.epoch += 1;
    this.operationId = kind + '-' + String(this.epoch);
    return this.epoch;
  }

  end(): void { this.busy = false; this.operationId = ''; }
  isBusy(): boolean { return this.busy; }
  currentEpoch(): number { return this.epoch; }
  currentKind(): DataSyncOperationKind { return this.kind; }
  currentOperationId(): string { return this.operationId; }
}
