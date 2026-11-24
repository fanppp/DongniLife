import { DataManagerModelConfig, DataManagerProgress, RefreshSummary } from '../../domain/data/SyncTypes';

export abstract class MemoryRefreshPort {
  abstract hasDataToSync(): boolean;
  abstract recordSuccessfulMemoryCheck(): void;
  abstract refresh(config: DataManagerModelConfig, onProgress: (progress: DataManagerProgress) => void,
    fullCheck: boolean, canContinue: () => boolean): Promise<RefreshSummary>;
}
