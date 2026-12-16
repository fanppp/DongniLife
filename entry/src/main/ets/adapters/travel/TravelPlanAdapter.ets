import { TravelChatEntry } from '../../services/travel/TravelChatEntry';
import { TravelPlanningBridge } from '../agent/TravelPlanningBridge';
import { travelPlanPageView } from '../../domain/travel/TravelJourneyView';
import type { TravelPlanPageView } from '../../domain/travel/TravelJourneyView';
import type { TravelPlanningService, TravelSession, TravelView } from '../../domain/travel/TravelPlanningService';
import type { TravelPlanPort } from '../../ports/travel/TravelPlanPort';

// 攻略页接入旅游规划服务。读取和修改都经规划服务完成：版本校验、修订草稿和生效规则都在那里，
// 页面只拿到整理好的展示结构；调整安排回到旅游助手的对话里进行。

/** 攻略页的操作不绑定任何对话，攻略由编号定位。 */
const PLAN_PAGE_SESSION: TravelSession = { sessionId: 'travel-plan-page' };
const SERVICE_UNAVAILABLE_MESSAGE: string = '旅游规划服务尚未初始化，请稍后重试';

export class TravelPlanAdapter implements TravelPlanPort {
  load(planId: string, includePending = true): TravelPlanPageView | null {
    const service = TravelPlanningBridge.current();
    if (service === null) return null;
    const view = service.readPlan(planId, includePending);
    if (view === null || view.plan === undefined) return null;
    return travelPlanPageView(view.plan, view.pendingRevision === true ? view.plan : null);
  }

  async cancel(planId: string, revision: number, remove = false): Promise<string> {
    const service = TravelPlanningBridge.current();
    if (service === null) return SERVICE_UNAVAILABLE_MESSAGE;
    const view = await service.cancelTripPlan(planId, revision, remove);
    return view.ok ? '' : view.message;
  }

  setStepFlag(planId: string, revision: number, stepId: string, flag: string, value: boolean): string {
    return TravelPlanAdapter.report(service => service.setStepFlag(planId, revision, stepId, flag, value));
  }

  async previewUndo(planId: string, revision: number): Promise<string> {
    const service = TravelPlanningBridge.current();
    if (service === null) return SERVICE_UNAVAILABLE_MESSAGE;
    const view = await service.resolveTravelIntent({ action: 'revise', targetId: planId, expectedVersion: revision,
      adjustment: { action: 'undo' } }, PLAN_PAGE_SESSION);
    return view.action === 'draft' ? '' : view.message;
  }

  async confirm(planId: string, revision: number): Promise<string> {
    const service = TravelPlanningBridge.current();
    if (service === null) return SERVICE_UNAVAILABLE_MESSAGE;
    const view = await service.publishTripPlan(planId, revision, PLAN_PAGE_SESSION);
    return view.ok ? '' : view.message;
  }

  setStepCompleted(planId: string, revision: number, stepId: string, completed: boolean): string {
    return TravelPlanAdapter.report(service => service.setStepCompleted(planId, revision, stepId, completed));
  }

  rename(planId: string, revision: number, title: string): string {
    return TravelPlanAdapter.report(service => service.renamePlan(planId, revision, title));
  }

  requestAdjustment(planId: string): void {
    TravelChatEntry.adjustPlan(planId);
  }

  /** 执行一次同步修改并返回需要提示用户的原因；修改成功时为空字符串。 */
  private static report(work: (service: TravelPlanningService) => TravelView): string {
    const service = TravelPlanningBridge.current();
    if (service === null) return SERVICE_UNAVAILABLE_MESSAGE;
    const view = work(service);
    return view.ok ? '' : view.message;
  }
}
