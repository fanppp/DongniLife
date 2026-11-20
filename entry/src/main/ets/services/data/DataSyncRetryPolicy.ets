import { DataSyncOperationKind } from './DataSyncOperationCoordinator';

export interface DataSyncRetryPlan {
  mode: DataSyncOperationKind;
  readCalendar: boolean;
  collectionOnly: boolean;
}

export class DataSyncRetryPolicy {
  plan(kind: DataSyncOperationKind): DataSyncRetryPlan {
    if (kind === 'mail') return { mode: kind, readCalendar: false, collectionOnly: false };
    if (kind === 'calendar') return { mode: kind, readCalendar: true, collectionOnly: false };
    if (kind === 'startup' || kind === 'startup-retry') {
      return { mode: kind, readCalendar: true, collectionOnly: false };
    }
    return { mode: kind, readCalendar: kind !== 'collection', collectionOnly: kind === 'collection' };
  }
}
