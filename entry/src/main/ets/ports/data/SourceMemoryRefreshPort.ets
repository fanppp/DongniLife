import { DataManagerModelConfig, DataManagerProgress } from '../../domain/data/SyncTypes';

export abstract class SourceMemoryRefreshPort {
  abstract refresh(config: DataManagerModelConfig, includeChat: boolean, includeCalendar: boolean,
    onProgress: (progress: DataManagerProgress) => void, canContinue: () => boolean): Promise<void>;
}
