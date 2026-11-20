import { common } from '@kit.AbilityKit';
import { CalendarMemoryService } from '../../utils/calendar/CalendarMemoryService';
import { MailService } from '../../utils/mail/MailService';
import { DataManagerModelConfig } from '../../datamanager/DataManagerTypes';
import { DataManagerProgress } from '../../datamanager/DataManagerTypes';

export class MainSourceSyncService {
  async refreshCalendar(context: common.Context, onProgress: (progress: DataManagerProgress) => void): Promise<void> {
    await CalendarMemoryService.refresh(context, onProgress);
  }

  async refreshMail(filesDir: string, config: DataManagerModelConfig,
    onMessage: (message: string) => void, onProgress: (progress: DataManagerProgress) => void): Promise<void> {
    await MailService.refresh(filesDir, config, onMessage, onProgress);
  }
}
