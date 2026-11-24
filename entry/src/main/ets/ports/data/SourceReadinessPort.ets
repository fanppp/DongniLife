export interface SourceReadinessPort {
  readiness(filesDir: string, canContinue?: () => boolean): Promise<boolean[]>;
}

export interface SyncRecoveryPort {
  recoverMailConnection(): Promise<void>;
}

export interface SourceReadinessSnapshot {
  generation: number;
  calendar: boolean;
  mail: boolean;
}

export type QuickSyncSource = 'calendar' | 'mail';

export interface QuickSyncBindings {
  isVisible: () => boolean;
  onPending: (source: string) => void;
  onReadiness: (snapshot: SourceReadinessSnapshot) => void;
  onUnavailable: (source: QuickSyncSource) => void;
  run: (source: QuickSyncSource) => Promise<void>;
}
