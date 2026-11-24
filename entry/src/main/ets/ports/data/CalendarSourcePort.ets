import { DataManagerProgress } from '../../domain/data/SyncTypes';

export interface CalendarSourcePort {
  canAutoRefresh(canContinue?: () => boolean): Promise<boolean>;
  requestAccess(): Promise<void>;
  refresh(onProgress: (progress: DataManagerProgress) => void, canContinue?: () => boolean): Promise<void>;
}
