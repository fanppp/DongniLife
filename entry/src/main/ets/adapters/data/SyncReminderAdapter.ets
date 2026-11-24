import { MainDataLifecyclePort } from '../../ports/data/MainDataLifecyclePort';
import { SyncReminderPort } from '../../ports/data/SyncReminderPort';
import { nowIsoLocal } from '../../datamanager/DataManagerUtils';

export class SyncReminderAdapter implements SyncReminderPort {
  private readonly data: MainDataLifecyclePort;
  constructor(data: MainDataLifecyclePort) { this.data = data; }
  isReady(): boolean { return this.data.isReady(); }
  hasActiveBatch(): boolean { return AppStorage.get<boolean>('collectionReminderActiveBatch') === true; }
  nowMs(): number { return Date.now(); }
  nowIso(): string { return nowIsoLocal(); }
  shouldRemind(now: number, firstOpenedAt: string): boolean {
    return this.data.shouldRemindToSync(now, firstOpenedAt);
  }
}
