import { SourceMemoryRefreshPort } from '../../ports/data/SourceMemoryRefreshPort';
import { DataManagerModelConfig, DataManagerProgress } from '../../domain/data/SyncTypes';
import { SyncCancelledError } from '../../domain/data/SyncCancelledError';

export class SourceMemoryRefreshUseCase extends SourceMemoryRefreshPort {
  private readonly data: SourceMemoryRefreshPort;
  constructor(data: SourceMemoryRefreshPort) { super(); this.data = data; }
  async refresh(config: DataManagerModelConfig, includeChat: boolean, includeCalendar: boolean,
    onProgress: (progress: DataManagerProgress) => void, canContinue: () => boolean): Promise<void> {
    if (!canContinue()) throw new SyncCancelledError();
    await this.data.refresh(config, includeChat, includeCalendar, (progress: DataManagerProgress): void => {
      if (canContinue()) onProgress(progress);
    }, canContinue);
    if (!canContinue()) throw new SyncCancelledError();
  }
}
