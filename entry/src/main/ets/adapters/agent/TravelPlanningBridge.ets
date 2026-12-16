import { AppLogger } from '../../utils/AppLogger';
import { personalIntelligenceSession } from '../../intelligence/IntelligenceSession';
import { recordOwnerKey } from '../../domain/records/RecordOwnerKey';
import { intelligenceHash } from '../../intelligence/HarmonyIntelligenceKeys';
import type { TravelPlanningService } from '../../domain/travel/TravelPlanningService';

const LOG_MODULE: string = 'TravelPlanning';

/**
 * 旅游规划服务的进程内入口：旅游 Agent 的工具、后续的首页入口都经这里取得同一份服务。
 * 由组合根在创建服务后登记；使用方不直接持有存储或 Harness。
 */
export class TravelPlanningBridge {
  static async showTaskProgress(message: string, ui: UIContext): Promise<boolean> {
    const match = /^查看攻略规划\s+(\S+)$/.exec(message.trim());
    if (match === null) return false;
    const service = TravelPlanningBridge.current();
    if (service === null) {
      ui.showAlertDialog({ title: '攻略进度', message: '旅游规划服务暂不可用' });
      return true;
    }
    await ui.getRouter().pushUrl({ url: 'pages/travel/TravelProgressPage', params: { taskId: match[1] } });
    return true;
  }

  private static service: TravelPlanningService | null = null;
  private static recoveredAccountKey: string = '';

  static register(service: TravelPlanningService | null): void {
    TravelPlanningBridge.service = service;
    TravelPlanningBridge.recoveredAccountKey = '';
  }

  static current(): TravelPlanningService | null {
    return TravelPlanningBridge.service;
  }

  /** 当前账号的数据分区键。账号由宿主会话提供，未登录时抛错，由调用方转为提示。 */
  static accountKey(): string {
    const identity = personalIntelligenceSession.require();
    return intelligenceHash(recordOwnerKey(identity));
  }

  /** 账号首次使用或切换回来时，恢复上次没有完成的规划任务；同一个账号只恢复一次。 */
  static ensureRecovered(): void {
    const service = TravelPlanningBridge.service;
    if (service === null) return;
    let accountKey = '';
    try {
      accountKey = TravelPlanningBridge.accountKey();
    } catch (error) {
      return;
    }
    if (accountKey === TravelPlanningBridge.recoveredAccountKey) return;
    TravelPlanningBridge.recoveredAccountKey = accountKey;
    service.recover().catch((error: Error): void => {
      TravelPlanningBridge.recoveredAccountKey = '';
      AppLogger.warnCause(LOG_MODULE, 'resuming unfinished travel planning failed', error);
    });
  }
}
