import { DataManagerProgress } from '../../datamanager/DataManagerTypes';

export interface DataSyncProgressSnapshot {
  stage: string;
  message: string;
  percent: number;
  current: number;
  total: number;
}

export class DataSyncProgressProjector {
  project(progress: DataManagerProgress, start: number = 0, span: number = 100): DataSyncProgressSnapshot {
    let local = Math.max(0, Math.min(100, progress.percent));
    return { stage: progress.stage, message: progress.message,
      percent: Math.max(0, Math.min(100, start + local * span / 100)),
      current: progress.current, total: progress.total };
  }
}
