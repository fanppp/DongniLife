import { DataSyncOperationKind } from './DataSyncOperationCoordinator';
import { DataSyncRetryPlan, DataSyncRetryPolicy } from './DataSyncRetryPolicy';

export class DataSyncConfigPort {
  readonly readRetryPolicy: () => DataSyncRetryPolicy;
  constructor(readRetryPolicy: () => DataSyncRetryPolicy) { this.readRetryPolicy = readRetryPolicy; }
}

export interface DataSyncCommandHandlers {
  refresh: (plan: DataSyncRetryPlan) => Promise<void>;
  mail: () => Promise<void>;
  calendar: () => Promise<void>;
  startup: () => Promise<void>;
}

/** Routes user retry commands without coupling the page to operation details. */
export class DataSyncCommandService {
  private readonly policy: DataSyncRetryPolicy;
  constructor(policy?: DataSyncRetryPolicy) {
    this.policy = policy === undefined ? new DataSyncRetryPolicy() : policy;
  }

  static fromConfigPort(config: DataSyncConfigPort): DataSyncCommandService {
    return new DataSyncCommandService(config.readRetryPolicy());
  }

  async retry(kind: DataSyncOperationKind, handlers: DataSyncCommandHandlers): Promise<void> {
    let plan = this.policy.plan(kind);
    if (kind === 'mail') { await handlers.mail(); return; }
    if (kind === 'calendar') { await handlers.calendar(); return; }
    if (kind === 'startup' || kind === 'startup-retry') { await handlers.startup(); return; }
    await handlers.refresh(plan);
  }
}
