import { DataSyncOperationKind, DataSyncRetryPlan } from '../../ports/data/DataSyncCommandPort';
export { DataSyncRetryPlan } from '../../ports/data/DataSyncCommandPort';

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
