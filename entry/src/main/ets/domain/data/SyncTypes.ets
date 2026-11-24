export interface DataManagerModelConfig {
  baseUrl: string;
  apiKey: string;
  model?: string;
  enabled: boolean;
}

export interface DataManagerProgress {
  stage: string;
  message: string;
  current: number;
  total: number;
  percent: number;
}

export type DataManagerProgressCallback = (progress: DataManagerProgress) => void;

export interface RefreshSummary {
  failedEventCount?: number;
  dailyEntryCount: number;
  consolidatedRecordCount: number;
  eventCount: number;
  profileClaimCount: number;
  updatedAt: string;
  message: string;
  skipped: boolean;
}
