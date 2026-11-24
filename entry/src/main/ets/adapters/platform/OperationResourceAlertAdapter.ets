import { hilog } from '@kit.PerformanceAnalysisKit';
import { ManagedResourceAlertPort, ManagedResourceCloseReport } from '../../agent-core/runtime/OperationLifecycle';
import { appLogOperation } from '../../utils/AppLogger';

export class OperationResourceAlertAdapter implements ManagedResourceAlertPort {
  resourceLeak(operationId: string, traceId: string, activeCount: number, report: ManagedResourceCloseReport): void {
    appLogOperation('OperationLifecycle', operationId, 'failed', traceId);
    hilog.error(0x0000, 'MobiInfra', '%{public}s', 'resource_leak active=' + activeCount.toString() +
      ' failures=' + report.failures.toString());
  }
}
