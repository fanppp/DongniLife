import type { TravelPlanPageView } from '../../domain/travel/TravelJourneyView';

/** 需求、任务或攻略发生变化时递增；页面据此重新读取，而不必持有规划服务。 */
export const TRAVEL_PLAN_CHANGE_KEY: string = 'travelPlanChange';

/** 打开攻略页时传递的参数。 */
export interface TravelPlanRouteParams {
  planId?: string;
  stepId?: string;
}

// 攻略页依赖的旅游规划能力：读取攻略、确认草稿、标记步骤、修改标题，以及回到旅游助手继续调整。

export interface TravelPlanPort {
  /** 读取攻略页内容；有待确认的修订时返回修订草稿。攻略不存在时返回 null。 */
  load(planId: string, includePending?: boolean): TravelPlanPageView | null;
  /** 取消行程或删除攻略。返回需要提示用户的原因，成功时为空字符串。 */
  cancel(planId: string, revision: number, remove?: boolean): Promise<string>;
  /** 确认草稿或修订草稿生效。返回需要提示用户的原因，成功时为空字符串。 */
  confirm(planId: string, revision: number): Promise<string>;
  /** 在已生效的攻略里把一步标记为完成或撤销完成。返回需要提示用户的原因，成功时为空字符串。 */
  setStepCompleted(planId: string, revision: number, stepId: string, completed: boolean): string;
  setStepFlag(planId: string, revision: number, stepId: string, flag: string, value: boolean): string;
  previewUndo(planId: string, revision: number): Promise<string>;
  /** 直接保存新的标题。返回需要提示用户的原因，成功时为空字符串。 */
  rename(planId: string, revision: number, title: string): string;
  /** 打开旅游助手来调整这份攻略。 */
  requestAdjustment(planId: string): void;
}
