export interface SyncReminderPort {
  isReady(): boolean;
  hasActiveBatch(): boolean;
  nowMs(): number;
  nowIso(): string;
  shouldRemind(now: number, firstOpenedAt: string): boolean;
}
