import { ManualSyncOutcomePort, ManualSyncOutcomeSnapshot } from '../../ports/data/DataSyncOutcomePort';
import { ManualMemorySyncResult } from '../../ports/data/ManualMemorySyncPort';

export class DataSyncManualOutcomePolicy implements ManualSyncOutcomePort {
  project(result: ManualMemorySyncResult): ManualSyncOutcomeSnapshot {
    let sourceError = result.sourceError;
    let failed = sourceError.length > 0;
    if (result.status === 'login_required') {
      return { stage: failed ? '部分来源未更新' : '等待登录',
        message: sourceError || (result.calendarEnabled || result.mailEnabled ?
          '已读取的内容可在首页查看，登录后可继续同步个人记忆。' : '请登录后同步个人记忆。'),
        failed: failed, success: false, percent: -1, toast: '', toastMs: 0, reload: false, summaryMessage: '' };
    }
    if (result.status === 'no_data') {
      let message = sourceError || (result.mailEnabled ? '近三天邮件已更新，暂无其他待同步数据' : '暂无待同步数据');
      return { stage: failed ? '部分完成' : '完成', message: message, failed: failed, success: !failed,
        percent: 100, toast: message, toastMs: 2000, reload: false, summaryMessage: '' };
    }
    let summary = result.summary;
    if (summary === null) throw new Error('同步结果缺失');
    let skipped = summary.failedEventCount || 0;
    let toast = failed ? '部分来源未更新，请到数据采集中查看并重试' :
      skipped ? '同步完成，本次跳过 ' + skipped.toString() + ' 条失败事件' : summary.skipped ? '已是最新数据' : '同步完成';
    return { stage: failed ? '部分完成' : '完成', message: failed ? '其他记忆已同步；' + sourceError : summary.message,
      failed: failed, success: !failed, percent: 100, toast: toast, toastMs: failed || skipped > 0 ? 3000 : 1800,
      reload: true, summaryMessage: summary.message };
  }
}
