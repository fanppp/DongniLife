import { DataManagerModelConfig, DataManagerProgress } from '../../domain/data/SyncTypes';
import { SyncCancelledError } from '../../domain/data/SyncCancelledError';
import { SourceSyncPort } from '../../ports/data/SourceSyncPort';
import { SourceMemoryRefreshPort } from '../../ports/data/SourceMemoryRefreshPort';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';

export interface SingleSourceSyncBindings {
  filesDir: string;
  cancellation?: ManagedCancellationToken;
  parentResources?: ManagedResourceRegistry;
  config: () => DataManagerModelConfig;
  canContinue: () => boolean;
  onProgress: (progress: DataManagerProgress) => void;
}

export class SingleSourceSyncUseCase {
  private readonly sources: SourceSyncPort;
  private readonly memory: SourceMemoryRefreshPort;
  constructor(sources: SourceSyncPort, memory: SourceMemoryRefreshPort) {
    this.sources = sources;
    this.memory = memory;
  }

  async mail(bindings: SingleSourceSyncBindings): Promise<void> {
    this.check(bindings);
    let config = bindings.config();
    this.check(bindings);
    let result = await this.sources.executeMail(bindings.filesDir, config, (_message: string): void => {},
      (progress: DataManagerProgress): void => { if (bindings.canContinue()) bindings.onProgress(progress); },
      bindings.cancellation, bindings.canContinue, bindings.parentResources);
    this.check(bindings);
    if (!result.ok) throw new Error(result.error);
  }

  async calendar(readCalendar: boolean, bindings: SingleSourceSyncBindings): Promise<void> {
    this.check(bindings);
    let onProgress = (progress: DataManagerProgress): void => {
      if (bindings.canContinue()) bindings.onProgress(progress);
    };
    if (readCalendar) {
      let result = await this.sources.executeCalendarRead(bindings.filesDir, onProgress, bindings.canContinue);
      this.check(bindings);
      if (!result.ok) throw new Error(result.error);
    }
    let config = bindings.config();
    this.check(bindings);
    await this.memory.refresh(config, false, true, onProgress, bindings.canContinue);
    this.check(bindings);
  }

  private check(bindings: SingleSourceSyncBindings): void {
    if (!bindings.canContinue()) throw new SyncCancelledError();
  }
}
