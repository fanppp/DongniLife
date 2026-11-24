import { common } from '@kit.AbilityKit';
import { DataManagerProgress } from '../../datamanager/DataManagerTypes';
import { CalendarSourcePort } from '../../ports/data/CalendarSourcePort';
import { CalendarMemoryService } from '../../utils/calendar/CalendarMemoryService';
import { ManagedResourceAlertPort } from '../../agent-core/runtime/OperationLifecycle';

export class CalendarSourceAdapter implements CalendarSourcePort {
  private readonly context: () => common.UIAbilityContext;
  private readonly alerts: ManagedResourceAlertPort | null;
  constructor(context: () => common.UIAbilityContext, alerts: ManagedResourceAlertPort | null = null) {
    this.context = context; this.alerts = alerts;
  }
  canAutoRefresh(canContinue?: () => boolean): Promise<boolean> {
    return CalendarMemoryService.canAutoRefresh(this.context(), canContinue, this.alerts);
  }
  requestAccess(): Promise<void> { return CalendarMemoryService.requestAccess(this.context()); }
  async refresh(onProgress: (progress: DataManagerProgress) => void, canContinue?: () => boolean): Promise<void> {
    await CalendarMemoryService.refresh(this.context(), onProgress, canContinue, this.alerts);
  }
}
