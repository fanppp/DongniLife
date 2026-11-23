import { DataSyncProgressSnapshot } from '../data/DataSyncProgressProjector';
import { StartupSyncProgress } from '../../utils/StartupSourceSync';

export interface StartupProgressProjection {
  completed: number;
  total: number;
  percent: number;
  message: string;
  current: number;
  totalItems: number;
}

export class MainDataSyncViewModel {
  project(snapshot: DataSyncProgressSnapshot, messageOverride: string = ''): DataSyncProgressSnapshot {
    return {
      operationId: snapshot.operationId, stage: snapshot.stage,
      message: messageOverride.length > 0 ? messageOverride : snapshot.message,
      percent: snapshot.percent, current: snapshot.current, total: snapshot.total
    };
  }

  startup(progress: StartupSyncProgress, sourceName: string): StartupProgressProjection {
    let total = Math.max(1, progress.total);
    return {
      completed: progress.completed, total: progress.total,
      percent: 100 * progress.completed / total,
      message: progress.finished ? '' : '正在准备' + sourceName + '更新',
      current: 0, totalItems: 0
    };
  }
}
