import { DataManagerModelConfig, DataManagerProgress } from '../../domain/data/SyncTypes';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';
import { StartupSyncPort } from './StartupSyncPort';
import { SourceReadinessPort, SyncRecoveryPort } from './SourceReadinessPort';

export interface SourceSyncResult { ok: boolean; error: string; }
export interface SourceSyncBatchResult { calendarError: string; mailError: string; }
export interface SourceSyncConfiguration { calendarEnabled: boolean; calendarError: string; mailEnabled: boolean; }
export interface MailSyncConfiguration { enabled: boolean; aiAllowed: boolean; }

export interface SourceSyncPort extends SourceReadinessPort, SyncRecoveryPort {
  cancelMail(): void;
  startupScheduler(filesDir: string): StartupSyncPort;
  calendarEnabled(filesDir: string): boolean;
  mailConfiguration(filesDir: string): MailSyncConfiguration;
  prepareCalendarConsent(filesDir: string): boolean;
  setCalendarConsentReminder(filesDir: string, skip: boolean): void;
  enableCalendar(filesDir: string): void;
  sourceConfiguration(filesDir: string, collectionOnly: boolean): SourceSyncConfiguration;
  recordCachedCalendarSync(filesDir: string): void;
  isMailBusy(): boolean;
  requestCalendarAccess(): Promise<void>;
  executeMail(filesDir: string, config: DataManagerModelConfig, onMessage: (message: string) => void,
    onProgress: (progress: DataManagerProgress) => void, cancellation?: ManagedCancellationToken,
    canContinue?: () => boolean, parentResources?: ManagedResourceRegistry): Promise<SourceSyncResult>;
  executeCalendarRead(filesDir: string,
    onProgress: (progress: DataManagerProgress) => void, canContinue?: () => boolean): Promise<SourceSyncResult>;
  executeConfiguredSources(filesDir: string, config: DataManagerModelConfig,
    readCalendar: boolean, calendarEnabled: boolean, mailEnabled: boolean, onStage: (stage: string) => void,
    onMessage: (message: string) => void, onProgress: (progress: DataManagerProgress) => void,
    cancellation?: ManagedCancellationToken, canContinue?: () => boolean,
    parentResources?: ManagedResourceRegistry): Promise<SourceSyncBatchResult>;
}
