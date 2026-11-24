import { CollectionReminderPort, CollectionReminderTime } from '../../ports/data/CollectionReminderPort';
import { CollectionReminderService } from '../../utils/CollectionReminderService';

export class CollectionReminderAdapter implements CollectionReminderPort {
  shouldOfferStartupConsent(): boolean { return CollectionReminderService.shouldOfferStartupConsent(); }
  isEnabled(): boolean { return CollectionReminderService.load().enabled; }
  time(): CollectionReminderTime {
    let state = CollectionReminderService.load();
    return { hour: state.hour, minute: state.minute };
  }
  markStartupConsentPrompted(): void { CollectionReminderService.markStartupConsentPrompted(); }
  async enable(): Promise<void> { await CollectionReminderService.setEnabled(true); }
  hasPendingIntent(request: string): boolean { return CollectionReminderService.pendingIntent(request) !== null; }
  clearRequest(request: string): void { CollectionReminderService.clearRequest(request); }
}
