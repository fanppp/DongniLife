export type StartupSourceKey = 'mail' | 'calendar' | 'chat';
export const STARTUP_SOURCE_SYNC_ENABLED_KEY: string = 'startupSourceSyncEnabled';
export interface StartupSourceSelection { mail: boolean; calendar: boolean; chat: boolean; }
export interface StartupSourceActions {
  mail: () => Promise<void>;
  calendar: () => Promise<void>;
  chat: () => Promise<void>;
}
export interface StartupSyncResult { updated: string[]; failed: string[]; }
export interface StartupSyncProgress {
  source: StartupSourceKey;
  completed: number;
  total: number;
  finished: boolean;
}
export type StartupSyncProgressCallback = (progress: StartupSyncProgress) => void;
export interface StartupSyncPort {
  isEnabled(): boolean;
  setEnabled(enabled: boolean): void;
  markAttempted(source: StartupSourceKey, now?: number): void;
  markSynced(source: StartupSourceKey, now?: number): void;
  markFailed(source: StartupSourceKey, now?: number): void;
  pendingSelection(selection: StartupSourceSelection, now?: number, retryFailed?: boolean): StartupSourceSelection;
  hasDue(selection: StartupSourceSelection, now?: number, retryFailed?: boolean): boolean;
  run(selection: StartupSourceSelection, actions: StartupSourceActions, now?: number,
    progress?: StartupSyncProgressCallback, retryFailed?: boolean, canContinue?: () => boolean): Promise<StartupSyncResult>;
}
