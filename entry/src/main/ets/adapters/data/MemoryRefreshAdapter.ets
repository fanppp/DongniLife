import { MemoryRefreshPort } from '../../ports/data/MemoryRefreshPort';
import { DataManagerModelConfig, DataManagerProgress, RefreshSummary } from '../../domain/data/SyncTypes';
import { MainDataManagerService } from '../../services/data/MainDataManagerService';

export class MemoryRefreshAdapter extends MemoryRefreshPort {
  private readonly data: MainDataManagerService;
  constructor(data: MainDataManagerService) { super(); this.data = data; }
  hasDataToSync(): boolean { return this.data.hasDataToSync(); }
  recordSuccessfulMemoryCheck(): void { this.data.recordSuccessfulMemoryCheck(); }
  refresh(config: DataManagerModelConfig, onProgress: (progress: DataManagerProgress) => void,
    fullCheck: boolean, canContinue: () => boolean): Promise<RefreshSummary> {
    return this.data.refresh(config, onProgress, fullCheck, canContinue);
  }
}
