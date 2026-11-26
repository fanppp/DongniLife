import type { DuplicateRecordCancellation, DuplicateRecordRequest } from '../../domain/records/DuplicateRecordModels';

type DuplicateRecordPresenter = (request: DuplicateRecordRequest, decide: (confirmed: boolean) => void) => () => void;

interface DuplicateRecordHostRegistration {
  present: DuplicateRecordPresenter;
}

interface PendingDuplicateRecord {
  request: DuplicateRecordRequest;
  host: DuplicateRecordHostRegistration;
  cancellation?: DuplicateRecordCancellation;
  resolve: (confirmed: boolean) => void;
  unsubscribe?: () => void;
  dismiss?: () => void;
}

export class DuplicateRecordConfirmation {
  private hosts: DuplicateRecordHostRegistration[] = [];
  private queue: PendingDuplicateRecord[] = [];
  private active: PendingDuplicateRecord | undefined;

  subscribe(handler: DuplicateRecordPresenter): () => void {
    const previous = this.hosts[this.hosts.length - 1];
    const host: DuplicateRecordHostRegistration = { present: handler };
    this.hosts.push(host);
    if (previous !== undefined) { this.cancelHost(previous); }
    return (): void => {
      this.hosts = this.hosts.filter((entry: DuplicateRecordHostRegistration): boolean => entry !== host);
      this.cancelHost(host);
    };
  }

  request(request: DuplicateRecordRequest, cancellation?: DuplicateRecordCancellation): Promise<boolean> {
    const host = this.hosts[this.hosts.length - 1];
    if (host === undefined || cancellation?.isCancelled === true) { return Promise.resolve(false); }
    return new Promise<boolean>((resolve): void => {
      const item: PendingDuplicateRecord = { request, host, cancellation, resolve };
      this.queue.push(item);
      const unsubscribe = cancellation?.onCancel((): void => this.finish(item, false));
      if (this.queue.indexOf(item) < 0) { unsubscribe?.(); }
      else { item.unsubscribe = unsubscribe; }
      this.presentNext();
    });
  }

  cancelAll(): void {
    this.cancelMatching((_item: PendingDuplicateRecord): boolean => true);
  }

  private cancelHost(host: DuplicateRecordHostRegistration): void {
    this.cancelMatching((item: PendingDuplicateRecord): boolean => item.host === host);
  }

  private cancelMatching(predicate: (item: PendingDuplicateRecord) => boolean): void {
    const queued = this.queue.filter(predicate);
    this.queue = this.queue.filter((item: PendingDuplicateRecord): boolean => !predicate(item));
    queued.forEach((item: PendingDuplicateRecord): void => this.settle(item, false));
    if (this.active !== undefined && predicate(this.active)) { this.finish(this.active, false); }
  }

  private presentNext(): void {
    if (this.active !== undefined) { return; }
    const item = this.queue.shift();
    if (item === undefined) { return; }
    this.active = item;
    try {
      const dismiss = item.host.present(item.request, (confirmed: boolean): void => this.finish(item, confirmed));
      if (this.active === item) { item.dismiss = dismiss; }
      else { dismiss(); }
    } catch (_err) {
      this.finish(item, false);
    }
  }

  private finish(item: PendingDuplicateRecord, confirmed: boolean): void {
    if (this.active === item) {
      this.active = undefined;
    } else {
      const index = this.queue.indexOf(item);
      if (index < 0) { return; }
      this.queue.splice(index, 1);
    }
    this.settle(item, confirmed && item.cancellation?.isCancelled !== true);
    this.presentNext();
  }

  private settle(item: PendingDuplicateRecord, confirmed: boolean): void {
    try { item.unsubscribe?.(); } catch (_error) {}
    try { item.dismiss?.(); } catch (_error) {}
    item.resolve(confirmed);
  }
}

export const duplicateRecordConfirmation = new DuplicateRecordConfirmation();
