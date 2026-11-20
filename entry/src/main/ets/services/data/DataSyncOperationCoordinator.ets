export type DataSyncOperationKind = 'manual' | 'collection' | 'startup' | 'startup-retry' | 'mail' | 'calendar';

export class DataSyncOperationCoordinator {
  private busy: boolean = false;
  private epoch: number = 0;

  begin(): number | null {
    if (this.busy) return null;
    this.busy = true;
    this.epoch += 1;
    return this.epoch;
  }

  end(): void { this.busy = false; }
  isBusy(): boolean { return this.busy; }
  currentEpoch(): number { return this.epoch; }
}
