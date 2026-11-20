import { common } from '@kit.AbilityKit';
import { CalendarMemoryService } from '../../utils/calendar/CalendarMemoryService';
import { MailService } from '../../utils/mail/MailService';
import { DataManagerModelConfig } from '../../datamanager/DataManagerTypes';
import { DataManagerProgress } from '../../datamanager/DataManagerTypes';
import { StartupSourceSync } from '../../utils/StartupSourceSync';

export interface SourceSyncResult { ok: boolean; error: string; }
export interface SourceSyncBatchResult { calendarError: string; mailError: string; }

export class MainSourceSyncService {
  async readiness(context: common.Context, filesDir: string): Promise<boolean[]> {
    return await Promise.all([
      CalendarMemoryService.canAutoRefresh(context).catch((): boolean => false),
      MailService.canAutoRefresh(filesDir).catch((): boolean => false)
    ]);
  }
  isMailBusy(): boolean { return MailService.isBusy(); }
  async requestCalendarAccess(context: common.UIAbilityContext): Promise<void> {
    await CalendarMemoryService.requestAccess(context);
  }

  private async refreshCalendar(context: common.Context, onProgress: (progress: DataManagerProgress) => void): Promise<void> {
    await CalendarMemoryService.refresh(context, onProgress);
  }

  private async refreshMail(filesDir: string, config: DataManagerModelConfig,
    onMessage: (message: string) => void, onProgress: (progress: DataManagerProgress) => void): Promise<void> {
    await MailService.refresh(filesDir, config, onMessage, onProgress);
  }

  async executeMail(filesDir: string, config: DataManagerModelConfig,
    onMessage: (message: string) => void, onProgress: (progress: DataManagerProgress) => void): Promise<SourceSyncResult> {
    let scheduler = new StartupSourceSync(filesDir);
    scheduler.markAttempted('mail');
    try {
      await this.refreshMail(filesDir, config, onMessage, onProgress);
      new StartupSourceSync(filesDir).markSynced('mail');
      return { ok: true, error: '' };
    } catch (e) {
      let error = (e as Error).message;
      scheduler.markFailed('mail');
      return { ok: false, error };
    }
  }

  async executeCalendarRead(context: common.Context, filesDir: string,
    onProgress: (progress: DataManagerProgress) => void): Promise<SourceSyncResult> {
    let scheduler = new StartupSourceSync(filesDir);
    scheduler.markAttempted('calendar');
    try {
      await this.refreshCalendar(context, onProgress);
      new StartupSourceSync(filesDir).markSynced('calendar');
      return { ok: true, error: '' };
    } catch (e) {
      let error = (e as Error).message;
      scheduler.markFailed('calendar');
      return { ok: false, error };
    }
  }

  async executeConfiguredSources(context: common.Context, filesDir: string, config: DataManagerModelConfig,
    readCalendar: boolean, calendarEnabled: boolean, mailEnabled: boolean,
    onStage: (stage: string) => void, onMessage: (message: string) => void,
    onProgress: (progress: DataManagerProgress) => void): Promise<SourceSyncBatchResult> {
    let calendarError = '';
    let mailError = '';
    if (readCalendar && calendarEnabled) {
      onStage('更新日历');
      let calendar = await this.executeCalendarRead(context, filesDir, onProgress);
      calendarError = calendar.error;
    }
    if (mailEnabled) {
      onStage('更新邮件');
      let mail = await this.executeMail(filesDir, config, onMessage, onProgress);
      mailError = mail.error;
    }
    return { calendarError, mailError };
  }
}
