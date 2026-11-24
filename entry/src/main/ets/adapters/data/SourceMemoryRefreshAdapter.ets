import { SourceMemoryRefreshPort } from '../../ports/data/SourceMemoryRefreshPort';
import { DataManagerModelConfig, DataManagerProgress } from '../../domain/data/SyncTypes';
import { MainDataManagerService } from '../../services/data/MainDataManagerService';

export class SourceMemoryRefreshAdapter extends SourceMemoryRefreshPort {
  private readonly data: MainDataManagerService;
  constructor(data: MainDataManagerService) { super(); this.data = data; }
  async refresh(config: DataManagerModelConfig, includeChat: boolean, includeCalendar: boolean,
    onProgress: (progress: DataManagerProgress) => void, canContinue: () => boolean): Promise<void> {
    await this.data.refreshSourceMemory(config, includeChat, includeCalendar, onProgress, canContinue);
  }
}
