import { DataSyncOutcomePort } from '../../ports/data/DataSyncOutcomePort';

export class DataSyncOutcomePolicy implements DataSyncOutcomePort {
  sourceError(calendarError: string, mailError: string): string {
    return [calendarError.length > 0 ? '日历：' + calendarError : '',
      mailError.length > 0 ? '邮件：' + mailError : '']
      .filter((value: string): boolean => value.length > 0).join('；');
  }

  hasErrors(sourceError: string): boolean { return sourceError.length > 0; }
}
