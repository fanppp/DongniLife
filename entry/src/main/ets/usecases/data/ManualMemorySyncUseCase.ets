import { SyncCancelledError } from '../../domain/data/SyncCancelledError';
import { DataSyncOutcomePort } from '../../ports/data/DataSyncOutcomePort';
import { SyncMetricsFactoryPort, SyncMetricsPort } from '../../ports/data/SyncMetricsPort';
import { ConfiguredSourceSyncPort, MemorySyncStagePort, ManualMemorySyncPort, ManualMemorySyncCallbacks,
  ManualMemorySyncResult } from '../../ports/data/ManualMemorySyncPort';

export class ManualMemorySyncUseCase extends ManualMemorySyncPort {
  private readonly sources: ConfiguredSourceSyncPort;
  private readonly memory: MemorySyncStagePort;
  private readonly outcome: DataSyncOutcomePort;
  private readonly metricsFactory: SyncMetricsFactoryPort | null;
  constructor(sources: ConfiguredSourceSyncPort, memory: MemorySyncStagePort, outcome: DataSyncOutcomePort,
    metricsFactory: SyncMetricsFactoryPort | null = null) {
    super(); this.sources = sources; this.memory = memory; this.outcome = outcome; this.metricsFactory = metricsFactory;
  }

  async run(filesDir: string, readCalendar: boolean, collectionOnly: boolean, fullCheck: boolean,
    callbacks: ManualMemorySyncCallbacks): Promise<ManualMemorySyncResult> {
    let metrics: SyncMetricsPort | null = null;
    if (this.metricsFactory !== null) { try { metrics = this.metricsFactory.create(); } catch (_error) {} }
    let success = false;
    try {
      let result = await this.runWork(filesDir, readCalendar, collectionOnly, fullCheck, callbacks, metrics);
      success = result.status !== 'login_required' && result.sourceError.length === 0;
      return result;
    } finally {
      if (metrics !== null) { try { metrics.finish(success); } catch (_error) {} }
    }
  }

  private async runWork(filesDir: string, readCalendar: boolean, collectionOnly: boolean, fullCheck: boolean,
    callbacks: ManualMemorySyncCallbacks, metrics: SyncMetricsPort | null): Promise<ManualMemorySyncResult> {
    let onStage = (stage: string): void => {
      if (!callbacks.canContinue()) return;
      if (metrics !== null) { try { metrics.mark(stage); } catch (_error) {} }
      callbacks.onStage(stage);
    };
    if (!callbacks.canContinue()) throw new SyncCancelledError();
    let sources = await this.sources.run(filesDir, callbacks.config(), readCalendar, collectionOnly,
      onStage, callbacks.onMessage, callbacks.onProgress, callbacks.canContinue, callbacks.cancellation, callbacks.parentResources);
    if (!callbacks.canContinue()) throw new SyncCancelledError();
    callbacks.onSourcesRead(sources.calendarError);
    if (!callbacks.canContinue()) throw new SyncCancelledError();
    let sourceError = this.outcome.sourceError(sources.calendarError, sources.mailError);
    let login = callbacks.ensureLogin();
    if (!callbacks.canContinue()) throw new SyncCancelledError();
    let result: ManualMemorySyncResult = { status: 'login_required', sourceError: sourceError,
      calendarEnabled: sources.calendarEnabled, mailEnabled: sources.mailEnabled, summary: null };
    if (!login) return result;
    if (!fullCheck && !this.memory.hasDataToSync()) {
      if (sourceError.length === 0) this.memory.recordSuccessfulMemoryCheck();
      result.status = 'no_data';
      return result;
    }
    onStage('个人记忆');
    if (!callbacks.canContinue()) throw new SyncCancelledError();
    result.summary = await this.memory.run(filesDir, callbacks.config(), fullCheck, callbacks.onProgress,
      callbacks.canContinue);
    if (!callbacks.canContinue()) throw new SyncCancelledError();
    result.status = 'refreshed';
    return result;
  }
}
