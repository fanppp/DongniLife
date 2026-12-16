import { TravelPlanningBridge } from '../agent/TravelPlanningBridge';
import { showToastSafely } from '../../utils/PromptSafe';
import type { TravelJourneyView } from '../../domain/travel/TravelJourneyView';
import type { TravelJourneyPort } from '../../ports/home/TravelJourneyPort';
import type { TravelPlanningService, TravelSession, TravelView } from '../../domain/travel/TravelPlanningService';

// 首页旅程区接入旅游规划服务。规划服务由组合根登记在 TravelPlanningBridge，
// 这里只做转发：读取失败或账号不可用时按“没有旅程”处理，不向页面抛错。

/** 首页的操作不绑定任何对话；需求定位由任务编号完成。 */
const HOME_SESSION: TravelSession = { sessionId: 'home' };
const SERVICE_UNAVAILABLE_MESSAGE: string = '旅游规划服务尚未初始化，请稍后重试';

export class TravelJourneyAdapter implements TravelJourneyPort {
  static async reviewWeather(planId: string = '', force: boolean = false): Promise<void> {
    const service = TravelPlanningBridge.current();
    if (!service) return;
    const alerts = await service.reviewWeather(planId, force);
    if (alerts.length) showToastSafely(alerts.join('\n'), 4000);
  }

  async list(): Promise<TravelJourneyView[]> {
    const service = TravelPlanningBridge.current();
    if (service === null) return [];
    // 进入首页时恢复上次没有完成的规划，进度才会继续更新。
    TravelPlanningBridge.ensureRecovered();
    void TravelJourneyAdapter.reviewWeather();
    try {
      return await service.listJourneys();
    } catch (error) {
      return [];
    }
  }

  async cancel(taskId: string): Promise<string> {
    return TravelJourneyAdapter.settle((service: TravelPlanningService): Promise<TravelView> =>
      service.cancelTravelTask(taskId, HOME_SESSION));
  }

  async retry(taskId: string): Promise<string> {
    return TravelJourneyAdapter.settle((service: TravelPlanningService): Promise<TravelView> =>
      service.retryTravelTask(taskId, HOME_SESSION));
  }

  async dismissFailed(taskId: string): Promise<string> {
    return TravelJourneyAdapter.settle((service: TravelPlanningService): Promise<TravelView> =>
      service.dismissFailedJourney(taskId));
  }

  /** 执行一次操作并返回需要提示用户的原因；操作成功时为空字符串。 */
  private static async settle(work: (service: TravelPlanningService) => Promise<TravelView>): Promise<string> {
    const service = TravelPlanningBridge.current();
    if (service === null) return SERVICE_UNAVAILABLE_MESSAGE;
    const view = await work(service);
    return view.ok ? '' : view.message;
  }
}
