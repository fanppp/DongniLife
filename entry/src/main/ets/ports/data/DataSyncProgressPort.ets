import { DataManagerProgress } from '../../domain/data/SyncTypes';

export interface DataSyncProgressSnapshot {
  operationId: string;
  stage: string;
  message: string;
  percent: number;
  current: number;
  total: number;
}

export interface DataSyncProgressPort {
  project(progress: DataManagerProgress, start: number, span: number, operationId: string): DataSyncProgressSnapshot;
}
