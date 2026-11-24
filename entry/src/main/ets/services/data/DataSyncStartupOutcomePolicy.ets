import { StartupOutcomeSnapshot, StartupSyncOutcomeInput, StartupSyncOutcomePort } from '../../ports/data/DataSyncOutcomePort';
export { StartupOutcomeSnapshot } from '../../ports/data/DataSyncOutcomePort';

export class DataSyncStartupOutcomePolicy implements StartupSyncOutcomePort {
  project(result: StartupSyncOutcomeInput, retry: boolean, enabled: boolean): StartupOutcomeSnapshot {
    let failed = result.failed.length > 0;
    let stage = failed ? '部分来源未完成' : !enabled ? '本次处理已结束' :
      result.updated.length > 0 ? (retry ? '重试完成' : '已自动更新') : '已是最新';
    let message = failed ? result.failed.map((source: string): string => this.label(source)).join('、') +
      '未完成，已保存成功步骤。可点击重试；重新打开应用不会反复执行本轮失败任务。' :
      '已检查开启的邮件、日历和聊天来源；其他采集内容仍需手动同步。';
    return { failed, stage, message, percent: failed ? -1 : 100 };
  }

  private label(source: string): string {
    if (source === 'mail') return '邮件';
    if (source === 'calendar') return '日历';
    return '聊天';
  }
}
