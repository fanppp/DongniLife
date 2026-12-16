import type { TravelPlanPageView, TravelPlanStepPageView } from '../../domain/travel/TravelJourneyView';
import type { TravelPlanPort } from '../../ports/travel/TravelPlanPort';

// 攻略页的 ViewModel：读取攻略、确认草稿、标记步骤、修改标题，并把结果整理成页面状态。
// 只依赖端口，不接触存储、地图或平台 API；失败的修改保留原因，界面据此提示。

export interface TravelPlanPageState {
  loaded: boolean;
  busy: boolean;
  /** 需要提示用户的原因，例如版本已更新或攻略不存在。 */
  message: string;
  page: TravelPlanPageView | null;
}

const PLAN_NOT_FOUND_MESSAGE: string = '找不到这份攻略，它可能已被移除';
const ACTION_FAILED_PREFIX: string = '失败：';

/** 页面首次读取之前的状态。 */
export function emptyTravelPlanPageState(): TravelPlanPageState {
  const state: TravelPlanPageState = { loaded: false, busy: false, message: '', page: null };
  return state;
}

export class TravelPlanViewModel {
  private readonly port: TravelPlanPort;
  private readonly openMapLink: (keyword: string, city: string) => Promise<void>;
  private planId: string = '';
  private current: TravelPlanPageState = emptyTravelPlanPageState();

  constructor(port: TravelPlanPort, openMapLink: (keyword: string, city: string) => Promise<void>) {
    this.port = port;
    this.openMapLink = openMapLink;
  }

  state(): TravelPlanPageState {
    return this.current;
  }

  async load(planId: string): Promise<void> {
    this.planId = planId;
    await this.perform('', (): Promise<void> => Promise.resolve());
  }

  /** 确认草稿或修订草稿生效；版本已更新时保留服务给出的原因。 */
  confirm(): Promise<void> {
    return this.perform('确认攻略', async (): Promise<void> => {
      const error = await this.port.confirm(this.planId, this.revision());
      if (error.length > 0) throw new Error(error);
    });
  }

  setStepFlag(stepId: string, flag: string, value: boolean): Promise<void> {
    return this.perform('更新步骤', async (): Promise<void> => {
      const error = this.port.setStepFlag(this.planId, this.revision(), stepId, flag, value);
      if (error.length > 0) throw new Error(error);
    });
  }

  previewUndo(): Promise<void> {
    return this.perform('预览撤回', async (): Promise<void> => {
      const error = await this.port.previewUndo(this.planId, this.revision());
      if (error.length > 0) throw new Error(error);
    });
  }

  cancel(remove = false): Promise<void> {
    return this.perform(remove ? '删除攻略' : '取消行程', async (): Promise<void> => {
      const error = await this.port.cancel(this.planId, this.revision(), remove);
      if (error.length > 0) throw new Error(error);
    }, remove ? '攻略已删除' : '行程已取消');
  }

  setStepCompleted(stepId: string, completed: boolean): Promise<void> {
    return this.perform('更新步骤', async (): Promise<void> => {
      const error = this.port.setStepCompleted(this.planId, this.revision(), stepId, completed);
      if (error.length > 0) throw new Error(error);
    });
  }

  rename(title: string): Promise<void> {
    return this.perform('修改标题', async (): Promise<void> => {
      const error = this.port.rename(this.planId, this.revision(), title);
      if (error.length > 0) throw new Error(error);
    });
  }

  /** 回到旅游助手调整这份攻略；对话打开后由助手定位攻略。 */
  requestAdjustment(): void {
    this.port.requestAdjustment(this.planId);
  }

  openMap(step: TravelPlanStepPageView): Promise<void> {
    return this.openMapLink(step.mapKeyword, step.mapCity);
  }

  activeVisit(stepId: string): TravelPlanStepPageView | undefined {
    const page = this.current.page?.pendingRevision ? this.port.load(this.planId, false) : this.current.page;
    if (page?.status !== 'confirmed' || stepId.length === 0) return undefined;
    for (const day of page.days) {
      const visit = day.steps.find((step: TravelPlanStepPageView): boolean => step.id === stepId);
      if (visit !== undefined) return visit;
    }
    return undefined;
  }

  private revision(): number {
    return this.current.page?.revision ?? 0;
  }

  /** 重新读取攻略；读取不到时保留提示，页面上不再显示旧内容。 */
  private refresh(): void {
    const page = this.port.load(this.planId);
    this.current = { loaded: true, busy: false, message: page === null ? PLAN_NOT_FOUND_MESSAGE : '', page: page };
  }

  /** 执行一项修改：先同步进入忙碌状态，结束后重新读取攻略；失败时保留原因。 */
  private async perform(label: string, action: () => Promise<void>, success = ''): Promise<void> {
    this.current = { loaded: this.current.loaded, busy: true, message: this.current.message, page: this.current.page };
    const pending = action();
    try {
      await pending;
    } catch (error) {
      this.current = { loaded: this.current.loaded, busy: false, message: label + ACTION_FAILED_PREFIX + (error as Error).message,
        page: this.current.page };
      return;
    }
    this.refresh();
    if (success.length > 0) this.current.message = success;
  }
}
