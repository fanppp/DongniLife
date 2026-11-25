import { SourceSyncPort, MailSyncConfiguration } from '../../ports/data/SourceSyncPort';

export class SourceSyncPageActions {
  private readonly source: SourceSyncPort;
  constructor(source: SourceSyncPort) { this.source = source; }
  calendarEnabled(filesDir: string): boolean { return this.source.calendarEnabled(filesDir); }
  mailConfiguration(filesDir: string): MailSyncConfiguration { return this.source.mailConfiguration(filesDir); }
  prepareCalendarConsent(filesDir: string): boolean { return this.source.prepareCalendarConsent(filesDir); }
  setCalendarConsentReminder(filesDir: string, skip: boolean): void { this.source.setCalendarConsentReminder(filesDir, skip); }
  requestCalendarAccess(): Promise<void> { return this.source.requestCalendarAccess(); }
  enableCalendar(filesDir: string): void { this.source.enableCalendar(filesDir); }
}
