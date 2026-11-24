import { DataManagerModelConfig, DataManagerProgress, RefreshSummary } from '../../domain/data/SyncTypes';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';

export interface ConfiguredSourceSyncOutcome {
  calendarEnabled: boolean;
  mailEnabled: boolean;
  calendarError: string;
  mailError: string;
}

export abstract class ConfiguredSourceSyncPort {
  abstract run(filesDir: string, config: DataManagerModelConfig, readCalendar: boolean, collectionOnly: boolean,
    onStage: (stage: string) => void, onMessage: (message: string) => void,
    onProgress: (progress: DataManagerProgress) => void, canContinue: () => boolean,
    cancellation?: ManagedCancellationToken, parentResources?: ManagedResourceRegistry): Promise<ConfiguredSourceSyncOutcome>;
}

export abstract class MemorySyncStagePort {
  abstract hasDataToSync(): boolean;
  abstract recordSuccessfulMemoryCheck(): void;
  abstract run(filesDir: string, config: DataManagerModelConfig, fullCheck: boolean,
    onProgress: (progress: DataManagerProgress) => void, canContinue: () => boolean): Promise<RefreshSummary>;
}

export interface ManualMemorySyncCallbacks {
  cancellation?: ManagedCancellationToken;
  parentResources?: ManagedResourceRegistry;
  canContinue: () => boolean;
  config: () => DataManagerModelConfig;
  onStage: (stage: string) => void;
  onMessage: (message: string) => void;
  onProgress: (progress: DataManagerProgress) => void;
  onSourcesRead: (calendarError: string) => void;
  ensureLogin: () => boolean;
}

export interface ManualMemorySyncResult {
  status: 'login_required' | 'no_data' | 'refreshed';
  sourceError: string;
  calendarEnabled: boolean;
  mailEnabled: boolean;
  summary: RefreshSummary | null;
}

export abstract class ManualMemorySyncPort {
  abstract run(filesDir: string, readCalendar: boolean, collectionOnly: boolean, fullCheck: boolean,
    callbacks: ManualMemorySyncCallbacks): Promise<ManualMemorySyncResult>;
}
