import { TaskAuditEntry, TaskAuditPort } from '../../agent-core/task/TaskManager';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { AppLogger } from '../../utils/AppLogger';
import { stringifyJsonCompat } from '../../utils/JsonCompat';

// 任务级审计落盘：<filesDir>/tasks/audit/<taskId>.json。只含任务来源、目标、起止时间和终止原因，
// 不含截图、密钥或页面内容；写入失败不影响任务结果。
export class TaskAuditAdapter implements TaskAuditPort {
  private readonly filesDir: () => string;

  constructor(filesDir: () => string) {
    this.filesDir = filesDir;
  }

  record(entry: TaskAuditEntry): void {
    try {
      new DataManagerStorage().writeText(this.filesDir() + '/tasks/audit/' + entry.taskId + '.json',
        stringifyJsonCompat(entry as Object, 2));
    } catch (e) {
      AppLogger.warnCause('TaskAudit', 'task audit write failed', e as Error);
    }
  }
}
