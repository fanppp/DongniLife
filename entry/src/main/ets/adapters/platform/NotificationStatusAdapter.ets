import { notificationManager } from '@kit.NotificationKit';
import { NotificationStatusPort } from '../../ports/platform/NotificationStatusPort';

export class NotificationStatusAdapter implements NotificationStatusPort {
  async isEnabled(): Promise<boolean> { return await notificationManager.isNotificationEnabled(); }
}
