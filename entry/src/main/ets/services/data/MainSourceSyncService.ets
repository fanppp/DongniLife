import { CalendarSourcePort } from '../../ports/data/CalendarSourcePort';
import { CalendarMemoryStore } from '../../utils/calendar/CalendarMemoryStore';
import { MailService } from '../../utils/mail/MailService';
import { MailStore } from '../../utils/mail/MailStore';
import { DataManagerModelConfig } from '../../datamanager/DataManagerTypes';
import { DataManagerProgress } from '../../datamanager/DataManagerTypes';
import { StartupSourceSync } from '../../utils/StartupSourceSync';
import { StartupSyncPort } from '../../ports/data/StartupSyncPort';
import { CloudModelPort } from '../../ports/model/CloudModelPort';
import { ManagedCancellationToken, ManagedOperation, ManagedResource, ManagedResourceLease,
  ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';
import { MAIL_SOCKET_CLOSE_FAILED } from '../../utils/mail/MailImapClient';
import { SyncCancelledError } from '../../domain/data/SyncCancelledError';
import { SourceSyncPort, SourceSyncResult, SourceSyncBatchResult, SourceSyncConfiguration,
  MailSyncConfiguration } from '../../ports/data/SourceSyncPort';


class MailWorkResource implements ManagedResource {
  work: Promise<void> | null = null;
  async close(): Promise<void> {
    if (this.work !== null) {
      try { await this.work; } catch (error) {
        if ((error as Error).message === MAIL_SOCKET_CLOSE_FAILED) throw error as Error;
      }
    }
  }
}

class ParentMailResource implements ManagedResource {
  private readonly operation: ManagedOperation<void>;
  private readonly parent: ManagedResourceRegistry;
  private lease: ManagedResourceLease | null = null;
  constructor(operation: ManagedOperation<void>, parent: ManagedResourceRegistry) {
    this.operation = operation; this.parent = parent;
  }
  setLease(lease: ManagedResourceLease): void { this.lease = lease; }
  async close(): Promise<void> {
    await this.operation.abort('cancelled');
    await this.operation.whenTerminal();
    if (this.operation.resources.activeCount() > 0) {
      this.operation.resources.onActiveCountAtMost(0, (): void => {
        if (this.lease !== null) this.parent.confirmClosed(this.lease);
      });
      throw new Error('mail resources remain active');
    }
  }
}

export class MainSourceSyncService implements SourceSyncPort {
  private readonly createMailClient: () => CloudModelPort;
  private readonly createMailOperation: (() => ManagedOperation<void>) | null;
  private readonly calendar: CalendarSourcePort | null;
  private mailOperation: ManagedOperation<void> | null = null;
  constructor(createMailClient: () => CloudModelPort, createMailOperation: (() => ManagedOperation<void>) | null = null,
    calendar: CalendarSourcePort | null = null) {
    this.createMailClient = createMailClient;
    this.createMailOperation = createMailOperation;
    this.calendar = calendar;
  }
  private requireCalendar(): CalendarSourcePort {
    if (this.calendar === null) throw new Error('Calendar source is not configured');
    return this.calendar;
  }
  cancelMail(): void { if (this.mailOperation !== null) this.mailOperation.abort('disposed'); }
  async recoverMailConnection(): Promise<void> { await MailService.recoverConnection(); }
  startupScheduler(filesDir: string): StartupSyncPort { return new StartupSourceSync(filesDir); }
  calendarEnabled(filesDir: string): boolean { return new CalendarMemoryStore(filesDir).settings().enabled; }
  mailConfiguration(filesDir: string): MailSyncConfiguration {
    let settings = new MailStore(filesDir).settings();
    return { enabled: settings.enabled, aiAllowed: settings.aiAllowed };
  }
  prepareCalendarConsent(filesDir: string): boolean {
    let store = new CalendarMemoryStore(filesDir);
    if (!store.shouldOfferConsent()) return false;
    store.markConfigured();
    return true;
  }
  setCalendarConsentReminder(filesDir: string, skip: boolean): void {
    let store = new CalendarMemoryStore(filesDir);
    let choice = store.consentChoice();
    choice.skipReminder = skip;
    store.saveConsentChoice(choice);
  }
  enableCalendar(filesDir: string): void {
    let store = new CalendarMemoryStore(filesDir);
    let settings = store.settings();
    settings.enabled = true;
    store.saveSettings(settings);
    store.markConfigured();
  }
  sourceConfiguration(filesDir: string, collectionOnly: boolean): SourceSyncConfiguration {
    if (collectionOnly) return { calendarEnabled: false, calendarError: '', mailEnabled: false };
    let calendar = new CalendarMemoryStore(filesDir);
    let calendarEnabled = calendar.settings().enabled;
    return { calendarEnabled: calendarEnabled, calendarError: calendarEnabled ? calendar.snapshot().error : '',
      mailEnabled: new MailStore(filesDir).settings().enabled };
  }
  recordCachedCalendarSync(filesDir: string): void {
    let readAt = Date.parse(new CalendarMemoryStore(filesDir).snapshot().syncedAt);
    if (Number.isFinite(readAt)) new StartupSourceSync(filesDir).markSynced('calendar', readAt);
  }
  async readiness(filesDir: string, canContinue?: () => boolean): Promise<boolean[]> {
    return await Promise.all([
      this.requireCalendar().canAutoRefresh(canContinue).catch((): boolean => false),
      MailService.canAutoRefresh(filesDir).catch((): boolean => false)
    ]);
  }
  isMailBusy(): boolean { return MailService.isBusy(); }
  async requestCalendarAccess(): Promise<void> {
    await this.requireCalendar().requestAccess();
  }

  private async refreshCalendar(onProgress: (progress: DataManagerProgress) => void, canContinue?: () => boolean): Promise<void> {
    await this.requireCalendar().refresh(onProgress, canContinue);
  }

  private async refreshMail(filesDir: string, config: DataManagerModelConfig,
    onMessage: (message: string) => void, onProgress: (progress: DataManagerProgress) => void,
    cancellation?: ManagedCancellationToken, parentResources?: ManagedResourceRegistry): Promise<void> {
    if (this.createMailOperation === null) {
      await MailService.refresh(filesDir, config, this.createMailClient, onMessage, onProgress, cancellation);
      return;
    }
    if (this.mailOperation !== null) throw new Error('邮箱正在同步，请稍候');
    let operation = this.createMailOperation();
    let resource = new MailWorkResource();
    let lease = operation.resources.register('network', resource);
    if (parentResources !== undefined) {
      let parentResource = new ParentMailResource(operation, parentResources);
      try { parentResource.setLease(parentResources.register('child', parentResource)); }
      catch (error) { operation.abort('cancelled'); throw error as Error; }
    }
    this.mailOperation = operation;
    let unsubscribe = cancellation === undefined ? (): void => {} :
      cancellation.subscribe((): void => { operation.abort('cancelled'); });
    try {
      if (operation.start()) {
        let work = MailService.refresh(filesDir, config, this.createMailClient, onMessage, onProgress, operation.cancellation,
          (): void => { operation.resources.confirmClosed(lease); });
        resource.work = work;
        work.then((): void => { operation.finishSuccess(undefined); },
          (error: Error): void => { operation.finishFailure(error); });
      }
      await operation.result;
    } catch (error) {
      if (operation.cancellation.cancelled && operation.cancellation.reason !== 'timeout') {
        throw new SyncCancelledError();
      }
      throw error as Error;
    } finally {
      unsubscribe();
      if (this.mailOperation === operation) this.mailOperation = null;
    }
  }

  async executeMail(filesDir: string, config: DataManagerModelConfig,
    onMessage: (message: string) => void, onProgress: (progress: DataManagerProgress) => void,
    cancellation?: ManagedCancellationToken, canContinue?: () => boolean,
    parentResources?: ManagedResourceRegistry): Promise<SourceSyncResult> {
    let active = (): boolean => (cancellation === undefined || !cancellation.cancelled) &&
      (canContinue === undefined || canContinue());
    if (!active()) throw new SyncCancelledError();
    let scheduler = new StartupSourceSync(filesDir);
    scheduler.markAttempted('mail');
    try {
      if (!active()) throw new SyncCancelledError();
      await this.refreshMail(filesDir, config, (message: string): void => { if (active()) onMessage(message); },
        (progress: DataManagerProgress): void => { if (active()) onProgress(progress); }, cancellation, parentResources);
      if (!active()) throw new SyncCancelledError();
      new StartupSourceSync(filesDir).markSynced('mail');
      return { ok: true, error: '' };
    } catch (e) {
      if (!active() || e instanceof SyncCancelledError) {
        throw new SyncCancelledError();
      }
      let error = (e as Error).message;
      scheduler.markFailed('mail');
      return { ok: false, error };
    }
  }

  async executeCalendarRead(filesDir: string,
    onProgress: (progress: DataManagerProgress) => void, canContinue?: () => boolean): Promise<SourceSyncResult> {
    if (canContinue !== undefined && !canContinue()) throw new SyncCancelledError();
    let scheduler = new StartupSourceSync(filesDir);
    scheduler.markAttempted('calendar');
    try {
      await this.refreshCalendar(onProgress, canContinue);
      if (canContinue !== undefined && !canContinue()) throw new SyncCancelledError();
      new StartupSourceSync(filesDir).markSynced('calendar');
      return { ok: true, error: '' };
    } catch (e) {
      if (e instanceof SyncCancelledError || (canContinue !== undefined && !canContinue())) throw new SyncCancelledError();
      let error = (e as Error).message;
      scheduler.markFailed('calendar');
      return { ok: false, error };
    }
  }

  async executeConfiguredSources(filesDir: string, config: DataManagerModelConfig,
    readCalendar: boolean, calendarEnabled: boolean, mailEnabled: boolean,
    onStage: (stage: string) => void, onMessage: (message: string) => void,
    onProgress: (progress: DataManagerProgress) => void,
    cancellation?: ManagedCancellationToken, canContinue?: () => boolean,
    parentResources?: ManagedResourceRegistry): Promise<SourceSyncBatchResult> {
    if ((cancellation !== undefined && cancellation.cancelled) || (canContinue !== undefined && !canContinue())) {
      throw new SyncCancelledError();
    }
    let calendarError = '';
    let mailError = '';
    if (readCalendar && calendarEnabled) {
      onStage('更新日历');
      let calendar = await this.executeCalendarRead(filesDir, onProgress,
        (): boolean => (cancellation === undefined || !cancellation.cancelled) &&
          (canContinue === undefined || canContinue()));
      calendarError = calendar.error;
    }
    if ((cancellation !== undefined && cancellation.cancelled) || (canContinue !== undefined && !canContinue())) {
      throw new SyncCancelledError();
    }
    if (mailEnabled) {
      onStage('更新邮件');
      let mail = await this.executeMail(filesDir, config, onMessage, onProgress, cancellation, canContinue, parentResources);
      mailError = mail.error;
    }
    return { calendarError, mailError };
  }
}
