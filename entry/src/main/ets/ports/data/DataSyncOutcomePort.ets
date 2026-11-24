import { ManualMemorySyncResult } from './ManualMemorySyncPort';

export interface StartupSyncOutcomeInput {
  updated: string[];
  failed: string[];
}

export interface StartupOutcomeSnapshot {
  failed: boolean;
  stage: string;
  message: string;
  percent: number;
}

export interface DataSyncOutcomePort {
  sourceError(calendarError: string, mailError: string): string;
}

export interface StartupSyncOutcomePort {
  project(result: StartupSyncOutcomeInput, retry: boolean, enabled: boolean): StartupOutcomeSnapshot;
}
export interface ManualSyncOutcomeSnapshot {
  stage: string;
  message: string;
  failed: boolean;
  success: boolean;
  percent: number;
  toast: string;
  toastMs: number;
  reload: boolean;
  summaryMessage: string;
}

export interface ManualSyncOutcomePort {
  project(result: ManualMemorySyncResult): ManualSyncOutcomeSnapshot;
}

