import { NotificationStatusPort } from '../platform/NotificationStatusPort';
import { CollectionReminderPort } from './CollectionReminderPort';

export abstract class StartupConsentPort {
  abstract prepareCalendarConsent(): boolean;
  abstract offerCalendarConsent(): Promise<void>;
  abstract reportCalendarFailure(): void;
  abstract shouldOfferReminder(): boolean;
  abstract reminderEnabled(): boolean;
  abstract notificationsEnabled(): Promise<boolean>;
  abstract markReminderPrompted(): void;
  abstract offerReminder(): Promise<boolean>;
  abstract enableReminder(): Promise<void>;
  abstract reportReminderFailure(): void;
  abstract syncSources(): Promise<void>;
}

export interface StartupConsentCallbacks {
  prepareCalendarConsent: () => boolean;
  offerCalendarConsent: () => Promise<void>;
  reportCalendarFailure: () => void;
  offerReminder: () => Promise<boolean>;
  reportReminderFailure: () => void;
  syncSources: () => Promise<void>;
}

export class StartupConsentBindings extends StartupConsentPort {
  private readonly callbacks: StartupConsentCallbacks;
  private readonly notifications: NotificationStatusPort;
  private readonly reminder: CollectionReminderPort;
  constructor(callbacks: StartupConsentCallbacks, notifications: NotificationStatusPort, reminder: CollectionReminderPort) {
    super(); this.callbacks = callbacks; this.notifications = notifications; this.reminder = reminder;
  }
  prepareCalendarConsent(): boolean { return this.callbacks.prepareCalendarConsent(); }
  offerCalendarConsent(): Promise<void> { return this.callbacks.offerCalendarConsent(); }
  reportCalendarFailure(): void { this.callbacks.reportCalendarFailure(); }
  shouldOfferReminder(): boolean { return this.reminder.shouldOfferStartupConsent(); }
  reminderEnabled(): boolean { return this.reminder.isEnabled(); }
  notificationsEnabled(): Promise<boolean> { return this.notifications.isEnabled(); }
  markReminderPrompted(): void { this.reminder.markStartupConsentPrompted(); }
  offerReminder(): Promise<boolean> { return this.callbacks.offerReminder(); }
  enableReminder(): Promise<void> { return this.reminder.enable(); }
  reportReminderFailure(): void { this.callbacks.reportReminderFailure(); }
  syncSources(): Promise<void> { return this.callbacks.syncSources(); }
}

