export const COLLECTION_REMINDER_REQUEST_KEY: string = 'collectionReminderRequest';

export interface CollectionReminderTime { hour: number; minute: number; }

export interface CollectionReminderPort {
  shouldOfferStartupConsent(): boolean;
  isEnabled(): boolean;
  time(): CollectionReminderTime;
  markStartupConsentPrompted(): void;
  enable(): Promise<void>;
  hasPendingIntent(request: string): boolean;
  clearRequest(request: string): void;
}
