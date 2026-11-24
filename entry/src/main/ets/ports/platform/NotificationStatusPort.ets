export interface NotificationStatusPort {
  isEnabled(): Promise<boolean>;
}
