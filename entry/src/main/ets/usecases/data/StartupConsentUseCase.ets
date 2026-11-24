import { StartupConsentPort } from '../../ports/data/StartupConsentPort';

export class StartupConsentUseCase {
  private readonly port: StartupConsentPort;
  constructor(port: StartupConsentPort) { this.port = port; }
  async run(isCurrent: () => boolean): Promise<void> {
    if (!isCurrent()) return;
    if (this.port.prepareCalendarConsent()) {
      try { await this.port.offerCalendarConsent(); }
      catch (_error) { if (isCurrent()) this.port.reportCalendarFailure(); }
    }
    if (!isCurrent()) return;
    if (this.port.shouldOfferReminder()) {
      let enabled = this.port.reminderEnabled();
      let notificationsEnabled = enabled ? await this.port.notificationsEnabled() : false;
      if (!isCurrent()) return;
      this.port.markReminderPrompted();
      if (!enabled || !notificationsEnabled) {
        try {
          let accepted = await this.port.offerReminder();
          if (accepted && isCurrent()) await this.port.enableReminder();
        } catch (_error) { if (isCurrent()) this.port.reportReminderFailure(); }
      }
    }
    if (isCurrent()) await this.port.syncSources();
  }
}
