import { SyncReminderPort } from '../../ports/data/SyncReminderPort';

export interface SyncReminderInput {
  collectionRequest: string;
  suppressed: boolean;
  refreshing: boolean;
  onboarding: boolean;
  firstOpenedAt: string;
}

export interface SyncReminderResult {
  firstOpenedAt: string;
  show: boolean;
  error: Error | null;
}
export interface SyncReminderViewSnapshot {
  visible: boolean;
  dontRemindAgain: boolean;
}

export class SyncReminderViewModel {
  private readonly port: SyncReminderPort;
  private shown: boolean = false;
  private visible: boolean = false;
  private dontRemindAgain: boolean = false;
  constructor(port: SyncReminderPort) { this.port = port; }

  viewSnapshot(): SyncReminderViewSnapshot {
    return { visible: this.visible, dontRemindAgain: this.dontRemindAgain };
  }
  toggleSuppression(): SyncReminderViewSnapshot {
    this.dontRemindAgain = !this.dontRemindAgain;
    return this.viewSnapshot();
  }
  dismiss(): SyncReminderViewSnapshot {
    this.visible = false;
    return this.viewSnapshot();
  }

  evaluate(input: SyncReminderInput): SyncReminderResult {
    let firstOpenedAt = input.firstOpenedAt;
    if (input.collectionRequest.length > 0 || this.port.hasActiveBatch() || this.shown || input.suppressed ||
      input.refreshing || input.onboarding || !this.port.isReady()) {
      return { firstOpenedAt: firstOpenedAt, show: false, error: null };
    }
    if (firstOpenedAt.length === 0) firstOpenedAt = this.port.nowIso();
    try {
      let show = this.port.shouldRemind(this.port.nowMs(), firstOpenedAt);
      if (show) { this.shown = true; this.visible = true; this.dontRemindAgain = false; }
      return { firstOpenedAt: firstOpenedAt, show: show, error: null };
    } catch (error) {
      return { firstOpenedAt: firstOpenedAt, show: false, error: error as Error };
    }
  }
}
