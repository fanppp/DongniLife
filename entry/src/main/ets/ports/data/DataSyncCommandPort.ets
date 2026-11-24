export type DataSyncOperationKind = 'manual' | 'collection' | 'startup' | 'startup-retry' | 'mail' | 'calendar';

export interface DataSyncRetryPlan {
  mode: DataSyncOperationKind;
  readCalendar: boolean;
  collectionOnly: boolean;
}

export interface DataSyncCommandHandlers {
  refresh: (plan: DataSyncRetryPlan) => Promise<void>;
  mail: () => Promise<void>;
  calendar: () => Promise<void>;
  startup: () => Promise<void>;
}

export interface DataSyncCommandPort {
  retry(kind: DataSyncOperationKind, handlers: DataSyncCommandHandlers): Promise<void>;
}
