export interface SyncFailureCause { message?: string; code?: number | string; }
export function syncFailureMessage(stage: string, cause: SyncFailureCause): string {
  if (typeof cause.message === 'string' && cause.message.trim()) return stage + '失败：' + cause.message;
  if (cause.code !== undefined) return stage + '失败（错误码 ' + String(cause.code) + '）';
  return stage + '失败，请重试';
}
