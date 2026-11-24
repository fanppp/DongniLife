import { MemoryRefreshPort } from '../../ports/data/MemoryRefreshPort';
import { SourceSyncPort } from '../../ports/data/SourceSyncPort';
import { DataManagerModelConfig, DataManagerProgress, RefreshSummary } from '../../domain/data/SyncTypes';
import { SyncCancelledError } from '../../domain/data/SyncCancelledError';
import { MemorySyncStagePort } from '../../ports/data/ManualMemorySyncPort';

export class MemoryRefreshUseCase extends MemorySyncStagePort {
  private readonly data: MemoryRefreshPort;
  private readonly sources: SourceSyncPort;
  constructor(data: MemoryRefreshPort, sources: SourceSyncPort) { super(); this.data = data; this.sources = sources; }
  hasDataToSync(): boolean { return this.data.hasDataToSync(); }
  recordSuccessfulMemoryCheck(): void { this.data.recordSuccessfulMemoryCheck(); }

  async run(filesDir: string, config: DataManagerModelConfig, fullCheck: boolean,
    onProgress: (progress: DataManagerProgress) => void, canContinue: () => boolean): Promise<RefreshSummary> {
    if (!canContinue()) throw new SyncCancelledError();
    let scheduler = this.sources.startupScheduler(filesDir);
    scheduler.markAttempted('chat');
    try {
      let result = await this.data.refresh(config, (progress: DataManagerProgress): void => {
        if (canContinue()) onProgress(progress);
      }, fullCheck, canContinue);
      if (!canContinue()) throw new SyncCancelledError();
      scheduler.markSynced('chat');
      return result;
    } catch (error) {
      if (canContinue() && !(error instanceof SyncCancelledError)) scheduler.markFailed('chat');
      throw error as Error;
    }
  }
}
