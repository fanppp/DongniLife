import { promptAction } from '@kit.ArkUI';
import { AppTheme } from './AppTheme';

export class PageDialogService {
  private static async choose(title: string, message: string, cancel: string, confirm: string,
    cancelColor: string, confirmColor: string, propagateFailure: boolean = false): Promise<boolean> {
    try {
      let result = await promptAction.showDialog({ title: title, message: message,
        buttons: [{ text: cancel, color: AppTheme.dialogText(cancelColor) },
          { text: confirm, color: AppTheme.dialogText(confirmColor) }] });
      return result.index === 1;
    } catch (error) {
      if (propagateFailure) throw error as Error;
      return false;
    }
  }
  static async confirmDelete(title: string): Promise<boolean> {
    return PageDialogService.choose('删除会话', '将删除“' + title + '”及其对应文件，此操作不可恢复。',
      '取消', '删除', '#666666', '#FF4D4F');
  }
  static async approveAgentResponse(message: string): Promise<boolean> {
    return PageDialogService.choose('云端模型返回确认', message, '拒绝', '同意', '#ff0000', '#00cc00');
  }
  /** 手机 GUI 任务执行前的用户确认；弹窗被关闭时抛错，由调用方按"用户取消"处理。 */
  static async confirmPhoneGuiTask(task: string, maxSteps: number): Promise<boolean> {
    return PageDialogService.choose('确认手机 GUI 任务',
      '任务：' + task + '\n最大步骤：' + maxSteps.toString() +
        '\n\n确认后 App 将操作手机上的对应应用。请先确认任务内容与停止点（如下单、支付前是否停下）。',
      '拒绝', '执行', '#ff0000', '#00cc00', true);
  }
  static async confirmAvatarRegeneration(): Promise<boolean> {
    return PageDialogService.choose('画像未变化',
      '当前画像内容与上次生成数字分身时一致，继续生成可能会得到相似结果。是否仍要重新生成？',
      '取消', '继续生成', '#666666', '#8066FF');
  }
  static async offerCollectionReminder(time: string): Promise<boolean> {
    return PageDialogService.choose('开启每日采集提醒？',
      '每天 ' + time + ' 提醒你收集手机足迹。点击通知并解锁后开始采集，锁屏时不会自动操控手机。\n' +
      '暂不开启后不再自动询问，可在“任务 → 采集提醒”开启。',
      '暂不开启', '开启提醒', '#7C8496', '#6372D8', true);
  }
}
