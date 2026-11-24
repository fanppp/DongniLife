import { SourceSyncPort } from '../../ports/data/SourceSyncPort';
import { DataManagerModelConfig, DataManagerProgress } from '../../domain/data/SyncTypes';
import { SyncCancelledError } from '../../domain/data/SyncCancelledError';
import { ConfiguredSourceSyncOutcome, ConfiguredSourceSyncPort } from '../../ports/data/ManualMemorySyncPort';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';

export class ConfiguredSourceSyncUseCase extends ConfiguredSourceSyncPort {
  private readonly sources: SourceSyncPort;
  constructor(sources: SourceSyncPort) { super(); this.sources = sources; }

  async run(filesDir: string, config: DataManagerModelConfig, readCalendar: boolean, collectionOnly: boolean,
    onStage: (stage: string) => void, onMessage: (message: string) => void,
    onProgress: (progress: DataManagerProgress) => void, canContinue: () => boolean,
    cancellation?: ManagedCancellationToken, parentResources?: ManagedResourceRegistry): Promise<ConfiguredSourceSyncOutcome> {
    if (!canContinue()) throw new SyncCancelledError();
    let configured = this.sources.sourceConfiguration(filesDir, collectionOnly);
    let result = await this.sources.executeConfiguredSources(filesDir, config, readCalendar,
      configured.calendarEnabled, configured.mailEnabled, onStage, onMessage, onProgress, cancellation, canContinue, parentResources);
    if (!canContinue()) throw new SyncCancelledError();
    let calendarError = readCalendar ? result.calendarError : configured.calendarError;
    if (!readCalendar && configured.calendarEnabled && calendarError.length === 0) {
      this.sources.recordCachedCalendarSync(filesDir);
    }
    return { calendarEnabled: configured.calendarEnabled, mailEnabled: configured.mailEnabled,
      calendarError: calendarError, mailError: result.mailError };
  }
}
