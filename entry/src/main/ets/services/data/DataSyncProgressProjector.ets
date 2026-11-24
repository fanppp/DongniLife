import { DataManagerProgress } from '../../datamanager/DataManagerTypes';
import { DataSyncProgressPort, DataSyncProgressSnapshot } from '../../ports/data/DataSyncProgressPort';
export { DataSyncProgressSnapshot } from '../../ports/data/DataSyncProgressPort';

export class DataSyncProgressProjector implements DataSyncProgressPort {
  project(progress: DataManagerProgress, start: number = 0, span: number = 100,
    operationId: string = ''): DataSyncProgressSnapshot {
    let local = Math.max(0, Math.min(100, progress.percent));
    return { operationId: operationId, stage: progress.stage, message: progress.message,
      percent: Math.max(0, Math.min(100, start + local * span / 100)),
      current: progress.current, total: progress.total };
  }
}
