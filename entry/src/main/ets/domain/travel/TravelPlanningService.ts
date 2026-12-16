// 旅游规划应用服务（docs/superpowers/specs/2026-12-14-travel-planning-design.md §2 至 §7）。
// 主 Agent、旅游 Agent 与首页入口共用这一份服务：模型给出意图、目标描述和字段变更，
// 这里核验账号、对象归属与版本后执行命令。存储、Harness、地图和记忆经端口注入。

import type { PlanningBrief, BriefChanges, BriefCitySegment, BriefFixedItem, TravelPreference } from './PlanningBrief';
import { applyBriefChanges, applyBriefPreferences, briefDateOfDay, briefDayCount, createBrief, nextMissingField } from './PlanningBrief';
import type { TripPlan, TripPlanDay, TripStepInput, TripTransferDetail } from './TripPlan';
import { cloneTripPlan, isEmptyPlannerDraft, prepareTripPlan, tripLocalTime, updateTripStep } from './TripPlan';
import { adjustTrip, protectTripProgress } from './TravelAdjustment';
import type { TravelAdjustment } from './TravelAdjustment';
import type { TravelTaskRecord, TravelTaskEvent, TravelTaskEventType, TravelTaskMode, TravelTaskPhase,
  TravelWaitingInput } from './TravelTask';
import { applyTravelTaskEvent, applyTravelTaskEvents, canCancelTravelTask, canRetryTravelTask, createTravelTask,
  mergeTravelTaskEvents, travelInputFingerprint, travelSubmissionKey, travelTaskActive, travelTaskProgressLabel,
  travelWaitingInputJson, travelWaitingSignature } from './TravelTask';
import type { TravelTargetCandidate, TravelTargetResolution, TravelTargetWant } from './TravelTargeting';
import { resolveTravelTarget } from './TravelTargeting';
import type { TravelWeatherState } from './TravelWeatherReview';
import { collectTravelWeather, updateTravelWeather, withTravelWeather } from './TravelWeatherReview';
import type { TravelGuidePort, TravelMapPort, TravelTaskSignal, TravelCheckpoint, TravelWeatherDay } from './TravelPlanningPipeline';
import { emptyTravelCheckpoint, runTravelPlanning } from './TravelPlanningPipeline';
import type { TravelPlace } from './TripScheduler';
import type { TravelJourneyView } from './TravelJourneyView';
import { travelJourneyViews } from './TravelJourneyView';
import { travelBriefSummaryLines, travelBriefTitle, travelClockText, travelMissingQuestion, travelPhaseProgress,
  travelPlanCostLine, travelPlanLines, travelPreferenceLines } from './TravelText';

// —— 端口：由平台适配器实现，服务本身不接触存储、设备或界面 ——

/** 修订草稿：预览期间原有生效版本继续可见，确认后才替换。 */
export interface TravelPlanDraft {
  planId: string;
  /** 修订所基于的生效版本。 */
  baseRevision: number;
  plan: TripPlan;
  createdAt: string;
}

/** 一次规划保存的需求快照与检查点；等待补充后重新排队时复用。 */
export interface TravelAttemptState {
  brief: PlanningBrief;
  checkpoint: TravelCheckpoint;
}

/** 会话最近展示的需求及版本；文字确认绑定到这里。 */
export interface TravelSessionBinding {
  sessionId: string;
  briefId: string;
  version: number;
  shownAt: string;
}

export interface TravelStorePort {
  loadWeatherReview?(): TravelWeatherState;
  saveWeatherReview?(state: TravelWeatherState): void;
  loadBriefs(): PlanningBrief[];
  saveBrief(brief: PlanningBrief): void;
  loadPlans(): TripPlan[];
  savePlan(plan: TripPlan): void;
  loadPlanDrafts(): TravelPlanDraft[];
  savePlanDraft(draft: TravelPlanDraft): void;
  removePlanDraft(planId: string): void;
  loadTasks(): TravelTaskRecord[];
  saveTask(record: TravelTaskRecord): void;
  appendTaskEvent(event: TravelTaskEvent): void;
  loadTaskEvents(taskId: string, afterSequence: number): TravelTaskEvent[];
  loadAttemptState(taskId: string): TravelAttemptState | null;
  saveAttemptState(taskId: string, state: TravelAttemptState): void;
  loadSessionBinding(sessionId: string): TravelSessionBinding | null;
  saveSessionBinding(binding: TravelSessionBinding): void;
  removeBriefBindings(briefId: string): void;
  listSessionBindings(): TravelSessionBinding[];
}

/** Harness 对一次规划任务最终结局的归类。 */
export type TravelHarnessTermination = 'completed' | 'cancelled_by_user' | 'deadline_exceeded' | 'failed' |
  'login_revoked' | 'app_disposed';

export interface TravelHarnessPort {
  /** 提交一个规划任务并等待它结束；执行器通过 signal 感知 Harness 传来的取消。 */
  submit(taskId: string, sessionId: string, goal: string,
    executor: (signal: TravelTaskSignal) => Promise<void>): Promise<TravelHarnessTermination>;
  /** 请求 Harness 取消正在运行的任务，取消会一路传递到地图请求。 */
  cancel(taskId: string): boolean;
}

export interface TravelPreferenceStatement {
  key: string;
  value: string;
  text: string;
  /** 是否为对已有偏好的纠正；用户的明确纠正优先于旧值。 */
  corrected: boolean;
}

export interface TravelPreferencePort {
  /** 读取已确认的旅行偏好；读取失败时由实现返回空列表，规划继续。 */
  read(): Promise<TravelPreference[]>;
  remember(statement: TravelPreferenceStatement): Promise<void>;
  forget(memoryId: string): Promise<void>;
}

export interface TravelPlanningDeps {
  store: TravelStorePort;
  harness: TravelHarnessPort;
  map: TravelMapPort;
  preferences: TravelPreferencePort;
  /** 攻略参考：请模型列出值得去的地点；省略时只按地图热度和用户兴趣安排。 */
  guide?: TravelGuidePort;
  /** 账号归属，由宿主会话提供；不可用时抛错。 */
  accountKey: () => string;
  now: () => string;
  nextId: (prefix: string) => string;
  /** 攻略确认生效时通知其它模块（例如个人智能闭环）。 */
  onPlanCancelled?: (plan: TripPlan) => Promise<void>;
  onPlanConfirmed?: (plan: TripPlan) => Promise<void>;
  /** 需求、任务或攻略发生变化时通知界面刷新。 */
  onChanged?: () => void;
  /** 等待测试执行器返回结果的时间（毫秒）。正式入口提交后立即返回。 */
  confirmWaitMs?: number;
  /** 命令执行中出现意外错误时通知宿主记录日志；用户看到的是简短说明。 */
  onError?: (error: Error) => void;
}

// —— 返回给 Agent 的视图 ——

export type TravelViewAction = 'ask' | 'confirm' | 'progress' | 'draft' | 'select' | 'result' | 'error';

export interface TravelCardActionView {
  label: string;
  message: string;
  input?: boolean;
  placeholder?: string;
}

export interface TravelCardView {
  title: string;
  text: string;
  actions: TravelCardActionView[];
}

export interface TravelView {
  ok: boolean;
  /** ask：缺项或等待补充；confirm：需求已齐待确认；progress：任务进行中或失败；draft：攻略草稿待确认；select：需要选择对象；result：已完成；error：无法执行。 */
  action: TravelViewAction;
  message: string;
  brief?: PlanningBrief;
  task?: TravelTaskRecord;
  events?: TravelTaskEvent[];
  plan?: TripPlan;
  /** 正在展示的是等待确认的修订草稿。 */
  pendingRevision?: boolean;
  planText?: string[];
  options?: TravelTargetCandidate[];
  /** 核实地点或查看天气时的查询结果。 */
  places?: TravelPlace[];
  weather?: TravelWeatherDay[];
  /** 由服务生成的确认卡，Agent 原样输出即可。 */
  card?: TravelCardView;
}

export type TravelAction = 'create' | 'update' | 'confirm' | 'open' | 'progress' | 'cancel' | 'retry' | 'revise' | 'publish';

/** 模型给出的意图：做什么、针对哪个对象、改哪些字段。引用只作为定位线索。 */
export interface TravelIntent {
  adjustment?: TravelAdjustment;
  action: TravelAction;
  targetId?: string;
  referenced?: boolean;
  mention?: string;
  travelDate?: string;
  companion?: string;
  changes?: BriefChanges;
  expectedVersion?: number;
  startWhenReady?: boolean;
}

export interface TravelSession {
  sessionId: string;
}

interface TaskEventFields {
  attempt?: number;
  phase?: TravelTaskPhase;
  detail?: string;
}

interface StayInput {
  city: string;
  startDate: string;
  endDate: string;
}

/** 规划管线通过的草稿内容：步骤、逐日列表和给用户看的说明。 */
interface PlanDraftOutcome {
  steps: TripStepInput[];
  days: TripPlanDay[];
  notes: string[];
}

// —— 可调参数 ——

/** 确认需求后等待规划结果的时间（毫秒）；超过后先返回进度，稍后可以再查询。 */
const CONFIRM_WAIT_MS: number = 0;
/** 等待规划结果时的查询间隔（毫秒）。 */
const PROGRESS_POLL_MS: number = 500;
/** 卡片上最多并列的选项数，以及按钮文字的最大长度，与卡片协议一致。 */
const MAX_SELECT_OPTIONS: number = 4;
const CARD_LABEL_MAX_LENGTH: number = 8;

/** Harness 归类的失败结局对应的用户可读原因。 */
const HARNESS_FAILURES: Record<string, string> = {
  deadline_exceeded: '规划超过时限，请重试',
  failed: '规划任务异常结束，请重试'
};

/** 只影响个别日期的修改；其余修改需要重算整份攻略。 */
const DAY_SCOPED_CHANGES: string[] = ['dayWindows', 'mustVisit', 'removeMustVisit'];

// —— 卡片里的结构化指令：由服务生成，模型只需原样传给工具 ——

function confirmCommand(brief: PlanningBrief): string {
  return '确认攻略需求 ' + brief.id + ' 版本 ' + brief.version.toString() + '，开始规划';
}

function adjustBriefCommand(brief: PlanningBrief): string {
  return '调整攻略需求 ' + brief.id + '：{input}';
}

function publishCommand(plan: TripPlan): string {
  return '确认攻略 ' + plan.id + ' 版本 ' + plan.revision.toString() + '，正式生效';
}

function reviseCommand(plan: TripPlan): string {
  return '调整攻略 ' + plan.id + '：{input}';
}

function taskCommand(verb: string, task: TravelTaskRecord): string {
  return verb + '攻略规划 ' + task.taskId;
}

interface PendingTravelSelection {
  token: string;
  account: string;
  intent: TravelIntent;
  candidates: TravelTargetCandidate[];
}

function errorView(message: string): TravelView {
  return { ok: false, action: 'error', message: message };
}

function card(title: string, lines: string[], actions: TravelCardActionView[]): TravelCardView {
  return { title: title, text: lines.join('\n'), actions: actions };
}

function inputAction(label: string, message: string): TravelCardActionView {
  return { label: label, message: message, input: true, placeholder: '直接输入要补充或调整的内容' };
}

function changedKeys(changes: BriefChanges): string[] {
  return Object.keys(changes).filter((key: string): boolean => changes[key] !== undefined);
}

function isTitleOnlyChange(changes: BriefChanges): boolean {
  const keys = changedKeys(changes);
  return keys.length === 1 && keys[0] === 'title';
}

function staysOf(cities: BriefCitySegment[]): StayInput[] {
  return cities.map((segment: BriefCitySegment): StayInput => ({ city: segment.city, startDate: segment.startDate,
    endDate: segment.endDate }));
}

/** 修订只重算受影响的日期；城市、日期或全局偏好变化时返回空列表，表示重算整份攻略。 */
export function affectedDatesOf(changes: BriefChanges, brief: PlanningBrief): string[] {
  const keys = changedKeys(changes);
  if (keys.some((key: string): boolean => DAY_SCOPED_CHANGES.indexOf(key) < 0)) return [];
  const dates: string[] = [];
  if (keys.length === 1 && keys[0] === 'dayWindows' && changes.dayWindows !== null && changes.dayWindows !== undefined) {
    for (const window of changes.dayWindows) {
      const date = briefDateOfDay(brief, window.dayIndex);
      if (date.length > 0 && !dates.includes(date)) dates.push(date);
    }
    return dates;
  }
  for (let i = 0; i < brief.dayWindows.length; i++) {
    const date = briefDateOfDay(brief, brief.dayWindows[i].dayIndex);
    if (date.length > 0 && dates.indexOf(date) < 0) dates.push(date);
  }
  for (let i = 0; i < brief.mustVisit.length; i++) {
    // 没有指定日期的必去点可能落在任何一天，需要整份重算。
    if (brief.mustVisit[i].dayIndex === undefined) return [];
    const date = briefDateOfDay(brief, brief.mustVisit[i].dayIndex);
    if (date.length > 0 && dates.indexOf(date) < 0) dates.push(date);
  }
  return dates;
}

export class TravelPlanningService {
  private selections: Map<string, PendingTravelSelection> = new Map();

  async selectTravelTarget(token: string, index: number, session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const pending = this.selections.get(session.sessionId);
      const choice = pending?.candidates[index];
      if (!pending || !choice || pending.account !== this.deps.accountKey() || pending.token !== token) {
        return errorView('选择已失效，请重新说明要操作的旅行');
      }
      this.selections.delete(session.sessionId);
      const current = this.candidates(choice.kind, pending.intent.action === 'publish')
        .find((item: TravelTargetCandidate): boolean => item.id === choice.id);
      if (!current || current.version !== choice.version || current.updatedAt !== choice.updatedAt ||
        current.status !== choice.status) return errorView('这份旅行已变更，请重新选择');
      return this.resolveTravelIntent({ ...pending.intent, targetId: choice.id,
        expectedVersion: pending.intent.expectedVersion ?? choice.version }, session);
    });
  }
  private readonly deps: TravelPlanningDeps;
  /** 等待规划席位的任务，按提交顺序执行。 */
  private queue: string[] = [];
  private runningTaskId: string | null = null;

  constructor(deps: TravelPlanningDeps) {
    this.deps = deps;
  }

  // —— §3 接口 ——

  async resolveTravelIntent(intent: TravelIntent, session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      this.selections.delete(session.sessionId);
      switch (intent.action) {
        case 'create': return this.createBrief(intent.changes, session, intent.startWhenReady);
        case 'update': return this.updateBriefIntent(intent, session);
        case 'confirm': return this.confirm(intent.targetId ?? '', intent.expectedVersion ?? null, session);
        case 'open': return this.open(intent, session);
        case 'progress': return this.progress(intent, session);
        case 'cancel': return this.cancel(intent, session);
        case 'retry': return this.retry(intent, session);
        case 'revise': return this.revise(intent, session);
        default: return this.publish(intent, session);
      }
    });
  }

  async updateBrief(briefId: string, expectedVersion: number, changes: BriefChanges, session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const brief = this.brief(briefId);
      return brief === null ? errorView('没有找到这份旅行需求') : this.applyToUpdate(brief, expectedVersion, changes, session);
    });
  }

  async confirmBrief(briefId: string, expectedVersion: number | null, session: TravelSession): Promise<TravelView> {
    return this.guard((): Promise<TravelView> => this.confirm(briefId, expectedVersion, session));
  }

  async readTravelTask(taskId: string, afterSequence: number, _session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const record = this.task(taskId);
      if (record === null) return errorView('没有找到这个规划任务');
      // 先取持久事件补齐序号，再与任务快照归并，三个入口读到的状态一致。
      const events = mergeTravelTaskEvents(this.deps.store.loadTaskEvents(taskId, afterSequence), [], afterSequence);
      const view = this.taskView(applyTravelTaskEvents(record, events), false);
      view.events = events;
      return view;
    });
  }

  async resumeTravelTask(taskId: string, confirmedBriefVersion: number, session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const record = this.task(taskId);
      const brief = record === null ? null : this.brief(record.briefId);
      if (record === null || brief === null) return errorView('没有找到这个规划任务');
      if (brief.version !== confirmedBriefVersion) return this.presentBrief(brief, session, '需求已更新，请按最新内容确认');
      return this.requeue(record, confirmedBriefVersion);
    });
  }

  async cancelTravelTask(taskId: string, _session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const record = this.task(taskId);
      return record === null ? errorView('没有找到这个规划任务') : this.cancelTask(record);
    });
  }

  async retryTravelTask(taskId: string, _session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const record = this.task(taskId);
      return record === null ? errorView('没有找到这个规划任务') : this.retryTask(record);
    });
  }

  async dismissFailedJourney(taskId: string): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const record = this.task(taskId);
      if (record === null || record.state !== 'failed' || this.plan(record.planId) !== null) {
        return errorView('旅程状态已变更，请刷新后重试');
      }
      record.dismissed = true;
      this.deps.store.saveTask(record);
      this.changed();
      return { ok: true, action: 'result', message: '失败记录已删除' };
    });
  }

  async cancelTripPlan(planId: string, revision: number, remove = false): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const plan = this.plan(planId);
      if (plan === null) return errorView('没有找到这份攻略');
      const draft = this.pendingDraftOf(planId);
      if (plan.status === 'deleted') return errorView('攻略已删除');
      if (plan.status !== 'cancelled' || remove) {
        if ((draft ?? plan).revision !== revision) return errorView('攻略已更新，请刷新后重试');
        const cancelled = cloneTripPlan(plan);
        cancelled.status = remove ? 'deleted' : 'cancelled';
        if (remove) {
          cancelled.steps = [];
          cancelled.days = [];
          cancelled.notes = [];
          cancelled.previousPlan = undefined;
        }
        cancelled.revision = Math.max(plan.revision, draft?.revision ?? 0) + 1;
        this.deps.store.savePlan(cancelled);
      }
      if (draft !== null) this.deps.store.removePlanDraft(planId);
      if (plan.briefId) this.deps.store.removeBriefBindings(plan.briefId);
      for (const task of this.deps.store.loadTasks()) {
        if (task.planId === planId && canCancelTravelTask(task.state)) await this.cancelTask(task);
      }
      this.changed();
      if (plan.status === 'confirmed' && this.deps.onPlanCancelled !== undefined) {
        try {
          await this.deps.onPlanCancelled(plan);
        } catch (error) {
          if (this.deps.onError !== undefined) this.deps.onError(error as Error);
        }
      }
      return { ok: true, action: 'result', message: remove ? '攻略已删除' : '行程已取消' };
    });
  }

  async publishTripPlan(planId: string, expectedRevision: number, session: TravelSession): Promise<TravelView> {
    return this.guard((): Promise<TravelView> => this.publishPlan(planId, expectedRevision, session));
  }

  async openTripForAdjustment(planId: string, session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const plan = this.plan(planId);
      if (plan === null || plan.status === 'deleted') return errorView('没有找到这份攻略');
      const view = this.planView(this.pendingDraftOf(planId) ?? plan, session);
      view.message = '想怎么调整「' + plan.title + '」？';
      view.card = card(plan.title, [view.message], [inputAction('调整安排', reviseCommand(plan))]);
      return view;
    });
  }

  /** 冷启动或账号重新进入时调用：核对遗留的运行中任务，补记结果或从检查点重新排队。 */
  async recover(): Promise<void> {
    try {
      this.deps.accountKey();
    } catch (error) {
      return;
    }
    const tasks = this.deps.store.loadTasks();
    for (let i = 0; i < tasks.length; i++) {
      const record = tasks[i];
      if (record.state === 'running' && record.taskId !== this.runningTaskId) {
        // 草稿写入后进程可能退出：结果键与确认版本对得上就补记成功。
        const saved = this.resultOf(record);
        if (saved !== null) {
          this.commit(record, 'succeeded', { detail: saved.revision.toString() });
        } else {
          this.enqueue(this.commit(record, 'requeued', { attempt: record.attempt + 1 }).taskId);
        }
      } else if (record.state === 'queued') {
        this.enqueue(record.taskId);
      }
    }
  }

  /** 账号切换时停止当前账号的运行并清空队列；任务记录保留，回到该账号后再恢复。 */
  suspend(): void {
    this.queue = [];
    if (this.runningTaskId !== null) this.deps.harness.cancel(this.runningTaskId);
  }

  // —— 首页旅程区与攻略页读取 ——

  /** 首页“我的旅程”：当前账号的需求、规划进度和攻略步骤；账号不可用时返回空列表。 */
  async listJourneys(includeCancelled = false): Promise<TravelJourneyView[]> {
    try {
      this.deps.accountKey();
    } catch (error) {
      return [];
    }
    const drafts = this.deps.store.loadPlanDrafts();
    return travelJourneyViews(this.deps.store.loadBriefs(), this.deps.store.loadTasks(), this.deps.store.loadPlans(),
      (planId: string): TripPlan | null => drafts.find((item: TravelPlanDraft): boolean => item.planId === planId)?.plan ?? null,
      includeCancelled);
  }

  /** 攻略页内容：有待确认的修订时展示修订草稿，否则展示当前版本。攻略不存在或账号不可用时返回 null。 */
  readPlan(planId: string, includePending = true): TravelView | null {
    const view = this.sync((): TravelView => {
      const plan = this.plan(planId);
      if (plan === null || plan.status === 'deleted') return errorView('没有找到这份攻略');
      const draft = !includePending || plan.status === 'cancelled' ? null : this.pendingDraftOf(planId);
      const shown = this.planView(draft ?? plan, null);
      shown.pendingRevision = draft !== null;
      return shown;
    });
    return view.ok ? view : null;
  }

  /** 已生效攻略里的步骤可以标记完成或撤销；版本不一致时提示按最新版本操作。 */
  setStepFlag(planId: string, revision: number, stepId: string, flag: string, value: boolean): TravelView {
    return this.sync((): TravelView => {
      const current = this.plan(planId);
      if (!current || current.status !== 'confirmed' || current.revision !== revision) return errorView('攻略已更新，请刷新');
      const plan = cloneTripPlan(current);
      const step = plan.steps.find((item: TripStepInput): boolean => item.id === stepId);
      if (!step || step.kind !== 'visit' || step.completed || step.bookingState === 'confirmed') return errorView('此步骤不可更改');
      if (flag === 'skip' && !step.locked) step.skipped = value;
      else if (flag === 'lock' && !step.skipped) step.locked = value;
      else return errorView('请先解除当前状态');
      plan.revision++;
      this.deps.store.savePlan(plan);
      this.changed();
      return this.planView(plan, null);
    });
  }

  setStepCompleted(planId: string, revision: number, stepId: string, completed: boolean): TravelView {
    return this.sync((): TravelView => {
      const plan = this.plan(planId);
      if (plan === null) return errorView('没有找到这份攻略');
      try {
        updateTripStep(plan, revision, stepId, completed);
      } catch (error) {
        return errorView((error as Error).message);
      }
      this.deps.store.savePlan(plan);
      this.changed();
      return this.planView(plan, null);
    });
  }

  /** 标题修改直接保存，不生成修订草稿；版本号随之加一。 */
  renamePlan(planId: string, revision: number, title: string): TravelView {
    return this.sync((): TravelView => {
      const current = this.plan(planId);
      if (current === null) return errorView('没有找到这份攻略');
      if (current.status === 'cancelled') return errorView('行程已取消');
      const trimmed = title.trim();
      if (trimmed.length === 0) return errorView('标题不能为空');
      if (current.revision !== revision) return this.planView(current, null, '攻略已更新，请按最新版本操作');
      const renamed = cloneTripPlan(current);
      renamed.title = trimmed;
      renamed.revision = current.revision + 1;
      this.deps.store.savePlan(renamed);
      this.changed();
      return this.planView(renamed, null);
    });
  }

  // —— 长期偏好 ——

  async rememberPreference(statement: TravelPreferenceStatement, _session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      await this.deps.preferences.remember(statement);
      return { ok: true, action: 'result', message: statement.corrected ? '已更新你的旅行偏好' : '已记住你的旅行偏好' };
    });
  }

  async readPreferences(_session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const preferences = await this.deps.preferences.read();
      return { ok: true, action: 'result',
        message: preferences.length > 0 ? '以下是已确认的旅行偏好' : '还没有已确认的旅行偏好',
        card: card('旅行偏好', preferences.map((item: TravelPreference): string => item.content), []) };
    });
  }

  /** 纠正已有偏好：携带期望版本，版本不一致时先让用户看最新内容，避免覆盖刚发生的修改。 */
  async correctPreference(statement: TravelPreferenceStatement, memoryId: string, expectedRevision: number,
    _session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const current = (await this.deps.preferences.read()).find((item: TravelPreference): boolean => item.memoryId === memoryId);
      if (current === undefined) return errorView('这条旅行偏好已经不存在，请重新查看');
      if (current.revision !== expectedRevision) return errorView('这条旅行偏好刚刚有变化，请先查看最新内容再纠正');
      const correction: TravelPreferenceStatement = { key: statement.key, value: statement.value, text: statement.text,
        corrected: true };
      return this.rememberPreference(correction, _session);
    });
  }

  async forgetPreference(memoryId: string, _session: TravelSession): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      await this.deps.preferences.forget(memoryId);
      return { ok: true, action: 'result', message: '已忘记这条旅行偏好' };
    });
  }

  // —— 地图核实：只查询，不产生需求或任务 ——

  /** 按城市核实地点是否存在、叫什么名字，供 Agent 在整理需求时使用。 */
  async lookupPlaces(city: string, keyword: string): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      const places = await this.deps.map.searchPlaces(city.trim(), keyword.trim());
      return { ok: true, action: 'result', places: places,
        message: places.length > 0 ? '在' + city + '找到 ' + places.length.toString() + '个相关地点' : '在' + city + '没有找到相关地点' };
    });
  }

  private weatherState(): TravelWeatherState {
    return this.deps.store.loadWeatherReview?.() ?? { forecasts: [], alerted: [] };
  }

  async reviewWeather(planId = '', force = false): Promise<string[]> {
    try {
      const account = this.deps.accountKey();
      const active = (): TripPlan[] => this.deps.store.loadPlans().filter(plan =>
        plan.status === 'confirmed' && (!planId || plan.id === planId));
      const plans = active();
      if (!plans.length) return [];
      const records = await collectTravelWeather(plans, this.weatherState(), Date.parse(this.deps.now()), this.deps.map, force);
      if (this.deps.accountKey() !== account) return [];
      const current = active().filter(p => plans.some(old => p.id === old.id && p.revision === old.revision));
      if (!current.length) return [];
      const state = this.weatherState();
      const before = JSON.stringify(state);
      const alerts = updateTravelWeather(state, records, current, Date.parse(this.deps.now()));
      if (JSON.stringify(state) !== before) this.deps.store.saveWeatherReview?.(state);
      return alerts;
    } catch {
      return [];
    }
  }

  async lookupWeather(city: string): Promise<TravelView> {
    return this.guard(async (): Promise<TravelView> => {
      let weather: TravelWeatherDay[] = [];
      try {
        weather = await this.deps.map.forecast(city.trim());
      } catch (error) {
        return { ok: true, action: 'result', weather: weather, message: city + '的天气暂时查不到' };
      }
      return { ok: true, action: 'result', weather: weather, message: weather.length > 0 ? city + '未来几天的天气预报' : city + '暂无预报' };
    });
  }

  // —— 需求：新建、更新、确认 ——

  private async createBrief(changes: BriefChanges | undefined, session: TravelSession, startWhenReady?: boolean): Promise<TravelView> {
    let brief = createBrief(this.deps.nextId('brief'), this.deps.nextId('plan'), this.deps.now());
    const applied = applyBriefChanges(brief, brief.version, changes ?? {}, this.deps.now());
    if (applied.status === 'rejected') return errorView(applied.message);
    brief = await this.withPreferences(applied.brief);
    this.deps.store.saveBrief(brief);
    this.changed();
    return startWhenReady && nextMissingField(brief) === null ? this.confirm(brief.id, brief.version, session) :
      this.presentBrief(brief, session, '已新建旅行需求');
  }

  private async updateBriefIntent(intent: TravelIntent, session: TravelSession): Promise<TravelView> {
    const located = this.locate(intent, session, 'brief');
    if (located.kind === 'selection') return this.selectionView(located.candidates, intent, session);
    const brief = located.kind === 'found' ? this.brief(located.target.briefId) : null;
    // 没有可定位的需求时，用户补充的内容直接成为一份新需求。
    if (located.kind === 'none' && (intent.targetId || intent.mention || intent.travelDate || intent.companion || intent.referenced)) return errorView(located.message);
    const cities = intent.changes?.cities;
    const differentTrip = !intent.targetId && brief !== null && cities !== undefined && cities !== null &&
      brief.cityInputs.length > 0 && cities.length > 0 &&
      cities.every((city): boolean => !brief.cityInputs.some((current): boolean =>
        current.city.replace(/市$/, '') === city.city.trim().replace(/市$/, '')));
    if (brief === null || differentTrip) return this.createBrief(intent.changes, session, intent.startWhenReady);
    return this.applyToUpdate(brief, intent.expectedVersion ?? brief.version, intent.changes ?? {}, session, intent.startWhenReady);
  }

  private async applyToUpdate(brief: PlanningBrief, expectedVersion: number, changes: BriefChanges,
    session: TravelSession, startWhenReady?: boolean): Promise<TravelView> {
    const applied = applyBriefChanges(brief, expectedVersion, changes, this.deps.now());
    if (applied.status === 'rejected') {
      // 版本已更新时返回最新确认卡，而不是覆盖此前的修改。
      if (applied.reason === 'version_conflict') return this.presentBrief(applied.brief, session, applied.message);
      return errorView(applied.message);
    }
    const next = await this.withPreferences(applied.brief);
    this.deps.store.saveBrief(next);
    this.changed();
    return startWhenReady && nextMissingField(next) === null ? this.confirm(next.id, next.version, session) :
      this.presentBrief(next, session, '已更新旅行需求');
  }

  private async confirm(briefId: string, expectedVersion: number | null, session: TravelSession): Promise<TravelView> {
    let brief = briefId.length > 0 ? this.brief(briefId) : this.boundBrief(session);
    if (brief === null && briefId.length > 0) {
      // 引用的可能是攻略或任务编号：经定位线索找到对应的需求。
      const located = this.locate({ action: 'confirm', targetId: briefId }, session, 'any');
      if (located.kind === 'found') brief = this.brief(located.target.briefId);
    }
    if (brief === null) return errorView('没有待确认的旅行需求，请先说明想去哪里');
    // 文字确认绑定本会话最后展示的版本；版本已更新时返回最新确认卡。
    const shown = this.deps.store.loadSessionBinding(session.sessionId);
    const version = expectedVersion ?? (shown !== null && shown.briefId === brief.id ? shown.version : brief.version);
    if (version !== brief.version) {
      if (shown !== null && shown.briefId !== brief.id) return errorView('这次确认对应的旅行需求已变更，请打开要继续的行程');
      return this.presentBrief(brief, session, '需求已更新，请按最新内容确认');
    }
    if (nextMissingField(brief) !== null) return this.presentBrief(brief, session);
    brief.status = 'confirmed';
    this.deps.store.saveBrief(brief);
    this.deps.store.saveSessionBinding({ sessionId: session.sessionId, briefId: brief.id, version: brief.version,
      shownAt: this.deps.now() });
    const existing = this.plan(brief.planId);
    if (existing !== null && existing.briefVersion !== brief.version) {
      return this.submitTask(brief, session, 'revision', existing.revision, []);
    }
    return this.submitTask(brief, session, 'plan', 0, []);
  }

  // —— 查看、进度、取消、重试 ——

  private async open(intent: TravelIntent, session: TravelSession): Promise<TravelView> {
    const located = this.locate(intent, session, 'any');
    if (located.kind === 'selection') return this.selectionView(located.candidates, intent, session);
    if (located.kind === 'none') return errorView(located.message);
    if (located.target.kind === 'task') {
      const record = this.task(located.target.taskId);
      return record === null ? errorView('没有找到这个规划任务') : this.taskView(record);
    }
    if (located.target.kind === 'plan') {
      const plan = this.plan(located.target.planId);
      return plan === null || plan.status === 'deleted' ? errorView('没有找到这份攻略') :
        this.planView(this.pendingDraftOf(plan.id) ?? plan, session);
    }
    const brief = this.brief(located.target.briefId);
    return brief === null ? errorView('没有找到这份旅行需求') : this.presentBrief(brief, session);
  }

  private async progress(intent: TravelIntent, session: TravelSession): Promise<TravelView> {
    const located = this.locate(intent, session, 'task');
    if (located.kind === 'selection') return this.selectionView(located.candidates, intent, session);
    if (located.kind === 'none') {
      const brief = this.boundBrief(session);
      return brief === null ? errorView(located.message) : this.presentBrief(brief, session);
    }
    const record = this.task(located.target.taskId);
    return record === null ? errorView('没有找到这个规划任务') : this.taskView(record);
  }

  private async cancel(intent: TravelIntent, session: TravelSession): Promise<TravelView> {
    const located = this.locate(intent, session, 'task');
    if (located.kind === 'selection') return this.selectionView(located.candidates, intent, session);
    if (located.kind === 'none') return errorView('没有正在进行的攻略规划');
    const record = this.task(located.target.taskId);
    return record === null ? errorView('没有找到这个规划任务') : this.cancelTask(record);
  }

  private async retry(intent: TravelIntent, session: TravelSession): Promise<TravelView> {
    const located = this.locate(intent, session, 'task');
    if (located.kind === 'selection') return this.selectionView(located.candidates, intent, session);
    if (located.kind === 'none') return errorView('没有可以重试的攻略规划');
    const record = this.task(located.target.taskId);
    return record === null ? errorView('没有找到这个规划任务') : this.retryTask(record);
  }

  private async cancelTask(record: TravelTaskRecord): Promise<TravelView> {
    // 已经结束的任务返回既有终态；提交成功后的取消不会改动结果。
    if (!canCancelTravelTask(record.state)) return this.taskView(record);
    this.queue = this.queue.filter((taskId: string): boolean => taskId !== record.taskId);
    const next = this.commit(record, 'cancelled');
    if (record.state === 'running') this.deps.harness.cancel(record.taskId);
    return this.taskView(next);
  }

  private async retryTask(record: TravelTaskRecord): Promise<TravelView> {
    if (record.dismissed === true) return errorView('失败记录已删除');
    const status = this.plan(record.planId)?.status;
    if (status === 'cancelled' || status === 'deleted') return errorView('行程已取消或删除');
    if (!canRetryTravelTask(record.state)) return this.taskView(record);
    this.enqueue(this.commit(record, 'queued', { attempt: record.attempt + 1 }).taskId);
    return this.taskView(await this.waitForOutcome(record.taskId));
  }

  // —— 攻略修订与生效 ——

  private async revise(intent: TravelIntent, session: TravelSession): Promise<TravelView> {
    const located = this.locate(intent, session, 'plan');
    if (located.kind === 'selection') return this.selectionView(located.candidates, intent, session);
    if (located.kind === 'none') return errorView(located.message);
    let plan = this.plan(located.target.planId);
    if (plan === null || plan.status === 'deleted') return errorView('没有找到要调整的攻略');
    if (plan.status === 'cancelled') return errorView('行程已取消，请新建行程');
    if (intent.expectedVersion !== undefined && intent.expectedVersion !== plan.revision) {
      return this.planView(plan, session, '攻略已更新，请按最新版本操作');
    }
    if (intent.adjustment !== undefined) {
      if (plan.status !== 'confirmed') return errorView('仅可调整生效行程');
      const account = this.deps.accountKey();
      const baseRevision = plan.revision;
      let draft: TripPlan;
      try {
        draft = await adjustTrip(plan, intent.adjustment, this.deps.now(), this.deps.map);
      } catch (error) {
        return { ok: true, action: 'ask', message: (error as Error).message };
      }
      if (account !== this.deps.accountKey() || this.plan(plan.id)?.revision !== baseRevision) {
        return errorView('攻略已更新，请重新调整');
      }
      const pending = this.pendingDraftOf(plan.id);
      if (pending) draft.revision = Math.max(draft.revision, pending.revision + 1);
      this.deps.store.savePlanDraft({ planId: plan.id, baseRevision, plan: draft, createdAt: this.deps.now() });
      this.changed();
      return this.planView(draft, session);
    }
    let brief = plan.briefId === undefined ? null : this.brief(plan.briefId);
    if (brief === null) {
      // 存量攻略没有关联需求：首次编辑时用攻略里已有的信息生成需求。
      brief = this.briefFromPlan(plan);
      this.deps.store.saveBrief(brief);
    }
    const changes = intent.changes ?? {};
    if (isTitleOnlyChange(changes)) {
      plan = cloneTripPlan(plan);
      if (changes.title !== null && changes.title !== undefined) plan.title = changes.title;
      plan.revision += 1;
      this.deps.store.savePlan(plan);
      this.changed();
      return this.planView(plan, session);
    }
    const applied = applyBriefChanges(brief, brief.version, changes, this.deps.now());
    if (applied.status === 'rejected') return errorView(applied.message);
    const next = await this.withPreferences(applied.brief);
    if (nextMissingField(next) !== null) {
      this.deps.store.saveBrief(next);
      return this.presentBrief(next, session);
    }
    next.status = 'confirmed';
    this.deps.store.saveBrief(next);
    return this.submitTask(next, session, 'revision', plan.revision, affectedDatesOf(changes, brief));
  }

  private async publish(intent: TravelIntent, session: TravelSession): Promise<TravelView> {
    const located = this.locate(intent, session, 'plan');
    if (located.kind === 'selection') return this.selectionView(located.candidates, intent, session);
    if (located.kind === 'none') return errorView('没有找到要确认的攻略');
    const plan = this.plan(located.target.planId);
    return plan === null ? errorView('没有找到这份攻略') :
      this.publishPlan(plan.id, intent.expectedVersion ?? this.pendingDraftOf(plan.id)?.revision ?? plan.revision, session);
  }

  private async publishPlan(planId: string, expectedRevision: number, session: TravelSession): Promise<TravelView> {
    const current = this.plan(planId);
    if (current === null) return errorView('没有找到这份攻略');
    if (current.status === 'cancelled' || current.status === 'deleted') return errorView('行程已取消或删除');
    const draft = this.deps.store.loadPlanDrafts().find((item: TravelPlanDraft): boolean => item.planId === planId) ?? null;
    if ((draft?.plan.revision ?? current.revision) !== expectedRevision ||
      (draft !== null && draft.baseRevision !== current.revision)) {
      const latest = this.planView(draft?.baseRevision === current.revision ? draft.plan : current, session);
      latest.ok = false;
      latest.message = '攻略已更新，请按最新版本确认';
      return latest;
    }
    if (isEmptyPlannerDraft(draft?.plan ?? current)) return errorView('这份草稿没有排入游览活动，请重新规划');
    if (draft === null && current.status !== 'draft') return errorView('这份攻略已经是生效版本');
    let published: TripPlan;
    if (draft === null) {
      // 首次草稿直接生效：内容不变，版本加一，让此前的卡片引用自然失效。
      published = cloneTripPlan(current);
      published.status = 'confirmed';
      published.revision = current.revision + 1;
    } else {
      published = cloneTripPlan(draft.plan);
      const snapshot = cloneTripPlan(current);
      snapshot.previousPlan = undefined;
      published.previousPlan = snapshot;
      published.status = 'confirmed';
    }
    this.deps.store.savePlan(published);
    if (draft !== null) this.deps.store.removePlanDraft(planId);
    if (this.deps.onPlanConfirmed !== undefined) await this.deps.onPlanConfirmed(published);
    this.changed();
    return this.planView(published, session, '攻略已确认生效');
  }

  /** 存量攻略没有关联需求时，用攻略里已有的城市、日期和必去点生成一份需求。 */
  private briefFromPlan(plan: TripPlan): PlanningBrief {
    const stays = plan.stays.map((stay): StayInput => ({ city: stay.city, startDate: stay.startDate, endDate: stay.endDate }));
    const tripStart = stays.length > 0 ? stays[0].startDate : '';
    const mustVisit: BriefFixedItem[] = plan.steps.filter((step: TripStepInput): boolean =>
      (step.kind === 'visit' && step.required === true) || step.kind === 'reservation')
      .map((step: TripStepInput, index: number): BriefFixedItem => {
        const item: BriefFixedItem = { id: 'must-' + (index + 1).toString(),
          kind: step.kind === 'reservation' ? 'reservation' : 'visit', name: step.title, city: step.city };
        if (tripStart.length > 0) item.dayIndex = briefDayCount(tripStart, step.date);
        if (step.startsAt !== undefined) item.startTime = travelClockText(step.startsAt);
        return item;
      });
    const legacy = createBrief('plan:' + plan.id, plan.id, this.deps.now());
    const applied = applyBriefChanges(legacy, 0, {
      title: plan.title, cities: stays, startDate: tripStart, endDate: stays.length > 0 ? stays[stays.length - 1].endDate : '',
      mustVisit: mustVisit }, this.deps.now());
    return applied.status === 'updated' ? applied.brief : legacy;
  }

  // —— 任务：提交、排队、执行 ——

  /** 幂等提交：账号、需求 ID 与确认版本构成提交键，重复提交返回同一任务。 */
  private async submitTask(brief: PlanningBrief, session: TravelSession, mode: TravelTaskMode, baseRevision: number,
    onlyDates: string[]): Promise<TravelView> {
    const accountKey = this.deps.accountKey();
    const version = brief.version;
    const status = this.plan(brief.planId)?.status;
    if (status === 'cancelled' || status === 'deleted') return errorView('行程已取消或删除，请新建行程');
    const submissionKey = travelSubmissionKey(accountKey, brief.id, version);
    const sameKind = this.deps.store.loadTasks().filter((item: TravelTaskRecord): boolean =>
      item.briefId === brief.id && item.mode === mode);
    const existing = sameKind.find((item: TravelTaskRecord): boolean => item.submissionKey === submissionKey);
    if (existing !== undefined) return existing.dismissed === true ? errorView('失败记录已删除，请重新修改需求或新建行程') :
      this.taskView(existing);
    // 等待补充的是同一个逻辑任务：新版需求确认后重新排队，保留历史与检查点。
    const waiting = sameKind.find((item: TravelTaskRecord): boolean => item.state === 'waiting_input');
    if (waiting !== undefined) return this.requeue(waiting, version);
    const fingerprint = travelInputFingerprint(brief.cities.map((segment: BriefCitySegment): string => segment.city),
      brief.startDate, brief.endDate, brief.transport);
    const record = createTravelTask(this.deps.nextId('task'), accountKey, session.sessionId, brief.id, brief.planId, version,
      fingerprint, this.deps.now(), mode, baseRevision, onlyDates);
    this.deps.store.saveAttemptState(record.taskId, { brief: brief, checkpoint: emptyTravelCheckpoint() });
    this.commit(record, 'queued');
    this.enqueue(record.taskId);
    return this.taskView(await this.waitForOutcome(record.taskId));
  }

  private async requeue(record: TravelTaskRecord, confirmedVersion: number): Promise<TravelView> {
    const brief = this.brief(record.briefId);
    if (brief === null || brief.version !== confirmedVersion) return errorView('旅行需求已更新，请重新确认');
    const saved = this.deps.store.loadAttemptState(record.taskId);
    this.deps.store.saveAttemptState(record.taskId, { brief: brief, checkpoint: saved?.checkpoint ?? emptyTravelCheckpoint() });
    const next = this.commit(record, 'requeued', { attempt: record.attempt + 1 });
    next.confirmedVersion = confirmedVersion;
    next.submissionKey = travelSubmissionKey(this.deps.accountKey(), record.briefId, confirmedVersion);
    this.deps.store.saveTask(next);
    this.enqueue(next.taskId);
    return this.taskView(await this.waitForOutcome(next.taskId));
  }

  /** 进入等待队列并在后台按顺序执行；调用方不必等到任务开始。 */
  private enqueue(taskId: string): void {
    if (this.queue.indexOf(taskId) < 0) this.queue.push(taskId);
    void this.pump();
  }

  /** 按提交顺序执行：同一时间只有一个规划任务占用规划席位。 */
  private async pump(): Promise<void> {
    if (this.runningTaskId !== null) return;
    while (this.queue.length > 0 && this.runningTaskId === null) {
      const taskId = this.queue.shift() ?? '';
      const record = this.task(taskId);
      if (record === null || record.state !== 'queued') continue;
      this.runningTaskId = taskId;
      try {
        const termination = await this.deps.harness.submit(taskId, record.sessionId, this.goalOf(record),
          (signal: TravelTaskSignal): Promise<void> => this.runAttempt(record, signal));
        this.settleAfterHarness(taskId, termination);
      } catch (error) {
        // Harness 自身出错时任务不能悬在运行状态：按失败归类，用户可以重试。
        const current = this.task(taskId);
        if (current !== null && travelTaskActive(current.state)) {
          this.commit(current, 'failed', { detail: '规划任务无法启动：' + (error as Error).message });
        }
      } finally {
        this.runningTaskId = null;
      }
    }
  }

  private goalOf(record: TravelTaskRecord): string {
    const brief = this.brief(record.briefId);
    if (brief === null) return '规划攻略';
    return (record.mode === 'revision' ? '修订攻略：' : '规划攻略：') + travelBriefTitle(brief);
  }

  /** 执行一次尝试：查地点与天气、估算路线、排程、检查，通过后才保存草稿。 */
  private async runAttempt(record: TravelTaskRecord, signal: TravelTaskSignal): Promise<void> {
    const taskId = record.taskId;
    const attempt = record.attempt;
    const started = this.commit(record, 'attempt_started');
    const saved = this.deps.store.loadAttemptState(taskId);
    // 规划采用提交时确认的需求快照：需求此后又有变化时仍按确认时的版本规划。
    const current = this.brief(record.briefId);
    const brief = saved?.brief.version === record.confirmedVersion ? saved.brief :
      (current?.version === record.confirmedVersion ? current : null);
    if (brief === null) {
      this.commit(started, 'failed', { detail: '旅行需求已不存在，请重新发起' });
      return;
    }
    const progress = { phase: async (phase: TravelTaskPhase): Promise<void> => {
      const current = this.task(taskId);
      if (current !== null && current.state === 'running' && current.attempt === attempt) {
        this.commit(current, 'phase', { phase: phase });
      }
    } };
    try {
      const checkpoint = saved !== null ? saved.checkpoint : emptyTravelCheckpoint();
      const base = record.onlyDates.length > 0 ? this.plan(record.planId) : null;
      const retained = base?.steps.filter((step: TripStepInput): boolean => !record.onlyDates.includes(step.date)) ?? [];
      const outcome = await runTravelPlanning({ brief: brief, checkpoint: checkpoint,
        onlyDates: record.onlyDates.length > 0 ? record.onlyDates : undefined, retainedSteps: retained }, this.deps.map, signal, progress,
        this.deps.guide);
      const current = this.task(taskId);
      // 取消与最终保存由同一个写队列裁决：任务已不在本次尝试的运行状态时丢弃结果。
      if (current === null || current.state !== 'running' || current.attempt !== attempt) return;
      this.deps.store.saveAttemptState(taskId, { brief: brief, checkpoint: checkpoint });
      if (outcome.kind === 'waiting') {
        // 补充或修改之后仍停在同一处：不再让任务反复等待，明确告诉用户需要补充什么。
        const repeated = record.waitingFor.length > 0 &&
          travelWaitingSignature(record.waitingFor) === travelWaitingSignature(outcome.waitingFor);
        if (repeated) {
          this.commit(current, 'failed', { detail: '规划需要你补充信息后才能继续：' + (outcome.waitingFor[0]?.message ?? '') });
          return;
        }
        this.commit(current, 'waiting_input', { detail: travelWaitingInputJson(outcome.waitingFor) });
        return;
      }
      if (outcome.kind === 'failed') {
        this.commit(current, 'failed', { detail: outcome.error });
        return;
      }
      const latest = this.brief(record.briefId);
      // 旧任务返回前检查版本，防止覆盖确认之后的新修改。
      if (latest === null || latest.version !== record.confirmedVersion) {
        this.commit(current, 'failed', { detail: '旅行需求已更新，请重新确认后再规划' });
        return;
      }
      this.saveResult(current, brief, outcome, signal);
    } catch (error) {
      if (signal.cancelled) return;
      const current = this.task(taskId);
      if (current !== null && current.state === 'running') {
        this.commit(current, 'failed', { detail: '规划没有完成：' + (error as Error).message });
      }
    }
  }

  /** 只有检查通过的结果才保存为草稿；已有生效版本时保存为修订草稿，不覆盖正在使用的攻略。 */
  private saveResult(record: TravelTaskRecord, brief: PlanningBrief, outcome: PlanDraftOutcome, signal: TravelTaskSignal): void {
    const base = this.plan(record.planId);
    if (record.mode === 'revision' && base?.revision !== record.baseRevision) throw new Error('攻略已更新，请重新调整');
    const scoped = record.onlyDates.length > 0;
    const keepBase = base !== null && scoped;
    // 修订时沿用未受影响日期的步骤；语义、地点和时间未变的步骤保留 ID 与完成状态。
    const steps: TripStepInput[] = keepBase ? base.steps.filter((step: TripStepInput): boolean =>
      record.onlyDates.indexOf(step.date) < 0 && step.kind !== 'transfer') : [];
    for (let i = 0; i < outcome.steps.length; i++) steps.push(outcome.steps[i]);
    const plan = prepareTripPlan(record.planId, travelBriefTitle(brief), staysOf(brief.cities), steps,
      base ?? undefined, this.transferDetails(brief));
    plan.briefId = brief.id;
    plan.briefVersion = brief.version;
    plan.resultKey = record.submissionKey;
    plan.source = 'planner';
    plan.notes = outcome.notes;
    const days: TripPlanDay[] = keepBase && base.days !== undefined ? base.days.filter((item: TripPlanDay): boolean =>
      record.onlyDates.indexOf(item.date) < 0) : [];
    for (let i = 0; i < outcome.days.length; i++) days.push(outcome.days[i]);
    plan.days = days.sort((a: TripPlanDay, b: TripPlanDay): number => a.date.localeCompare(b.date));
    // 最终保存与取消进入同一个写队列：保存前再确认一次任务仍在运行且没有被取消。
    if (signal.cancelled) return;
    const current = this.task(record.taskId);
    if (current === null || current.state !== 'running' || current.attempt !== record.attempt) return;
    if (base !== null && base.status === 'confirmed') {
      protectTripProgress(base, plan);
      const pending = this.pendingDraftOf(plan.id);
      if (pending) plan.revision = Math.max(plan.revision, pending.revision + 1);
      this.deps.store.savePlanDraft({ planId: plan.id, baseRevision: base.revision, plan: plan, createdAt: this.deps.now() });
    } else {
      this.deps.store.savePlan(plan);
    }
    this.commit(current, 'succeeded', { detail: plan.revision.toString() });
  }

  private transferDetails(brief: PlanningBrief): TripTransferDetail[] {
    const details: TripTransferDetail[] = [];
    for (let i = 1; i < brief.cities.length; i++) {
      const from = brief.cities[i - 1];
      const to = brief.cities[i];
      if (from.city === to.city) continue;
      const transfer = brief.transfers.find((item): boolean => item.fromCity === from.city && item.toCity === to.city &&
        briefDateOfDay(brief, item.dayIndex) === to.startDate);
      const detail: TripTransferDetail = { fromCity: from.city, toCity: to.city, date: to.startDate };
      if (transfer !== undefined && transfer.startTime !== undefined) {
        detail.startsAt = tripLocalTime(to.startDate, transfer.startTime, to.timeZone);
      }
      if (transfer !== undefined && transfer.durationMinutes !== undefined) detail.durationMinutes = transfer.durationMinutes;
      if (transfer !== undefined && transfer.mode !== undefined) detail.mode = transfer.mode;
      details.push(detail);
    }
    return details;
  }

  /** 这份攻略尚未确认的修订草稿；没有时返回 null。 */
  private pendingDraftOf(planId: string): TripPlan | null {
    const draft = this.deps.store.loadPlanDrafts().find((item: TravelPlanDraft): boolean => item.planId === planId);
    return draft === undefined ? null : draft.plan;
  }

  /** 这次提交对应的结果：草稿或修订草稿的稳定结果键与提交键一致才算数。 */
  private resultOf(record: TravelTaskRecord): TripPlan | null {
    const draft = this.deps.store.loadPlanDrafts().find((item: TravelPlanDraft): boolean =>
      item.planId === record.planId && item.plan.resultKey === record.submissionKey);
    if (draft !== undefined) return draft.plan;
    const plan = this.plan(record.planId);
    return plan !== null && plan.status !== 'deleted' && plan.resultKey === record.submissionKey ? plan : null;
  }

  private settleAfterHarness(taskId: string, termination: TravelHarnessTermination): void {
    const record = this.task(taskId);
    if (record === null || !travelTaskActive(record.state)) return;
    if (termination === 'app_disposed') return;
    if (termination === 'cancelled_by_user' || termination === 'login_revoked') {
      this.commit(record, 'cancelled');
    } else {
      this.commit(record, 'failed', { detail: HARNESS_FAILURES[termination] ?? '规划任务已结束，未能保存结果，请重试' });
    }
    // completed 的状态已由执行器写入；app_disposed 留给下次启动时恢复。
  }

  private async waitForOutcome(taskId: string): Promise<TravelTaskRecord | null> {
    const deadline = Date.now() + (this.deps.confirmWaitMs ?? CONFIRM_WAIT_MS);
    let record = this.task(taskId);
    while (record !== null && travelTaskActive(record.state) && Date.now() < deadline) {
      await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, PROGRESS_POLL_MS); });
      record = this.task(taskId);
    }
    return record;
  }

  // —— 视图 ——

  private presentBrief(brief: PlanningBrief, session: TravelSession, note?: string): TravelView {
    this.deps.store.saveSessionBinding({ sessionId: session.sessionId, briefId: brief.id, version: brief.version,
      shownAt: this.deps.now() });
    const prefix = note === undefined ? '' : note + '。';
    const lines = travelBriefSummaryLines(brief).concat(travelPreferenceLines(brief));
    const missing = nextMissingField(brief);
    if (missing !== null) {
      const question = travelMissingQuestion(missing);
      return { ok: true, action: 'ask', message: prefix + '还需要补充：' + question, brief: brief,
        card: card('还差一项信息', [question].concat(lines), [inputAction('填写', adjustBriefCommand(brief))]) };
    }
    return { ok: true, action: 'confirm', message: prefix + '旅行需求已齐全，请确认后开始规划', brief: brief,
      card: card('请确认旅行需求', lines, [{ label: '开始规划', message: confirmCommand(brief) },
        inputAction('调整', adjustBriefCommand(brief))]) };
  }

  private taskView(record: TravelTaskRecord | null, bindResult: boolean = true): TravelView {
    if (record === null) return errorView('没有找到这个规划任务');
    if (record.dismissed === true) return errorView('失败记录已删除');
    const events = this.taskEvents(record.taskId);
    const view: TravelView = { ok: true, action: 'progress', message: travelTaskProgressLabel(record), task: record, events: events };
    if (record.state === 'succeeded') {
      const result = this.resultOf(record);
      if (result === null) {
        const current = this.plan(record.planId);
        if (current?.status === 'deleted') return errorView('攻略已删除');
        if (current?.status === 'cancelled') return errorView('行程已取消');
        if (current && current.briefId === record.briefId &&
          (current.briefVersion ?? 0) > record.confirmedVersion) {
          return errorView('攻略已更新，请从旅游记录打开最新安排');
        }
        return errorView('未找到这次规划的草稿，请从旅游记录核对最新状态');
      }
      const view = this.planView(result, bindResult ? { sessionId: record.sessionId } : null);
      view.task = record;
      view.events = events;
      return view;
    }
    if (record.state === 'waiting_input') {
      const brief = this.brief(record.briefId);
      const lines = record.waitingFor.map((item: TravelWaitingInput): string => item.message);
      view.action = 'ask';
      view.message = '规划需要补充信息：' + lines.join('；');
      if (brief !== null) {
        view.brief = brief;
        view.card = card('需要补充信息', lines, [inputAction('补充', adjustBriefCommand(brief))]);
      } else {
        view.card = card('需要补充信息', lines, []);
      }
      return view;
    }
    if (record.state === 'failed') {
      view.card = card('规划没有完成', [record.error], [{ label: '重试', message: taskCommand('重试', record) }]);
      return view;
    }
    if (record.state === 'cancelled') {
      view.action = 'result';
      view.message = '已取消这次攻略规划';
      return view;
    }
    view.card = card('正在规划攻略', [travelTaskProgressLabel(record), travelPhaseProgress(record.phase)],
      [{ label: '查看进度', message: taskCommand('查看', record) }, { label: '取消规划', message: taskCommand('取消', record) }]);
    return view;
  }

  private planView(plan: TripPlan, session: TravelSession | null, note?: string): TravelView {
    plan = withTravelWeather(plan, this.weatherState(), Date.parse(this.deps.now()));
    const brief = plan.briefId === undefined ? null : this.brief(plan.briefId);
    // 从页面读取攻略时没有会话，不改动任何会话的需求绑定。
    if (brief !== null && session !== null) {
      this.deps.store.saveSessionBinding({ sessionId: session.sessionId, briefId: brief.id, version: brief.version,
        shownAt: this.deps.now() });
    }
    const lines = (plan.revisionNotes ?? []).concat(travelPlanLines(plan), [travelPlanCostLine(plan)], plan.notes ?? []);
    const title = plan.title.length > 0 ? plan.title : brief === null ? '攻略' : travelBriefTitle(brief);
    const prefix = note === undefined ? '' : note + '。';
    const isDraft = plan.status === 'draft';
    const view: TravelView = { ok: true, action: isDraft ? 'draft' : 'result', plan: plan, planText: lines,
      message: prefix + (isDraft ? '攻略草稿已生成，确认后才会生效' : '攻略已生效') };
    if (brief !== null) view.brief = brief;
    if (isEmptyPlannerDraft(plan)) {
      view.message = '这份草稿没有排入游览活动，请重新规划';
      view.card = card(title, [view.message], [inputAction('调整', reviseCommand(plan))]);
      return view;
    }
    if (isDraft) {
      view.card = card(title, lines, [{ label: '确认攻略', message: publishCommand(plan) }, inputAction('调整', reviseCommand(plan))]);
      return view;
    }
    view.card = card(title, lines, [inputAction('调整安排', reviseCommand(plan))]);
    return view;
  }

  private selectionView(candidates: TravelTargetCandidate[], intent: TravelIntent, session: TravelSession): TravelView {
    const shown = candidates.slice(0, MAX_SELECT_OPTIONS);
    const token = this.deps.nextId('choice');
    this.selections.set(session.sessionId, { token, account: this.deps.accountKey(), intent, candidates: shown });
    const actions: TravelCardActionView[] = shown.map((item: TravelTargetCandidate, index: number): TravelCardActionView => ({
      label: ((index + 1).toString() + '. ' + item.title).slice(0, CARD_LABEL_MAX_LENGTH),
      message: '选择旅行 ' + token + ' ' + index.toString() }));
    return { ok: true, action: 'select', message: '有多份对象符合，请选择要操作的一份', options: shown,
      card: card('请选择', shown.map((item: TravelTargetCandidate): string =>
        item.title + '，' + item.cities.join('、') + '，' + (item.startDate || '日期待定') +
        (item.endDate ? ' 至 ' + item.endDate : '') + '，' + (item.companions ?? '') + ' ' + item.status), actions) };
  }

  // —— 定位与存取 ——

  private locate(intent: TravelIntent, session: TravelSession, want: TravelTargetWant): TravelTargetResolution {
    let candidates = this.candidates(want, intent.action === 'publish');
    if (want === 'any' && !intent.targetId) {
      // 一次旅行只展示一次，优先打开已生成的攻略。
      candidates = candidates.filter((item: TravelTargetCandidate): boolean =>
        item.kind === 'plan' || (item.kind === 'brief' && !candidates.some((other: TravelTargetCandidate): boolean =>
          other.kind === 'plan' && other.briefId === item.briefId)) ||
        (item.kind === 'task' && !candidates.some((other: TravelTargetCandidate): boolean =>
          other.kind !== 'task' && other.briefId === item.briefId)));
    }
    return resolveTravelTarget({ sessionId: session.sessionId, now: this.deps.now(), explicitId: intent.targetId,
      referenced: intent.referenced, mention: intent.mention, travelDate: intent.travelDate,
      companion: intent.companion, want: want }, candidates);
  }

  private candidates(want: TravelTargetWant, publishing = false): TravelTargetCandidate[] {
    const bindings = this.deps.store.listSessionBindings();
    const sessionOf = (briefId: string): string => {
      const bound = bindings.filter((item: TravelSessionBinding): boolean => item.briefId === briefId)
        .sort((a: TravelSessionBinding, b: TravelSessionBinding): number => b.shownAt.localeCompare(a.shownAt));
      return bound.length > 0 ? bound[0].sessionId : '';
    };
    const result: TravelTargetCandidate[] = [];
    const briefs = this.deps.store.loadBriefs();
    const plans = this.deps.store.loadPlans();
    const tasks = this.deps.store.loadTasks().slice().sort((a: TravelTaskRecord, b: TravelTaskRecord): number =>
      b.updatedAt.localeCompare(a.updatedAt));
    if (want === 'any' || want === 'brief') {
      for (let i = 0; i < briefs.length; i++) {
        const brief = briefs[i];
        const plan = plans.find((item: TripPlan): boolean => item.briefId === brief.id);
        if (plans.some((item: TripPlan): boolean => item.id === brief.planId && item.status === 'deleted')) continue;
        const task = tasks.find((item: TravelTaskRecord): boolean => item.briefId === brief.id);
        result.push({ kind: 'brief', id: brief.id, briefId: brief.id, planId: plan?.id ?? brief.planId,
          taskId: task?.taskId ?? '', title: travelBriefTitle(brief), companions: brief.companions, version: brief.version,
          cities: brief.cityInputs.map((segment): string => segment.city), startDate: brief.startDate,
          endDate: brief.endDate, status: brief.status, updatedAt: brief.updatedAt, sessionId: sessionOf(brief.id) });
      }
    }
    if (want === 'any' || want === 'plan') {
      for (let i = 0; i < plans.length; i++) {
        const saved = plans[i];
        if (saved.status === 'deleted') continue;
        const plan = publishing ? this.pendingDraftOf(saved.id) ?? saved : saved;
        const brief = plan.briefId === undefined ? null : this.brief(plan.briefId);
        result.push({ kind: 'plan', id: plan.id, briefId: plan.briefId ?? '', planId: plan.id, taskId: '', title: plan.title,
          cities: plan.stays.map((stay): string => stay.city), companions: brief?.companions, version: plan.revision,
          startDate: plan.stays.length > 0 ? plan.stays[0].startDate : '',
          endDate: plan.stays.length > 0 ? plan.stays[plan.stays.length - 1].endDate : '',
          status: plan.status, updatedAt: brief?.updatedAt ?? '', sessionId: plan.briefId === undefined ? '' : sessionOf(plan.briefId) });
      }
    }
    if (want === 'any' || want === 'task') {
      for (let i = 0; i < tasks.length; i++) {
        const task = tasks[i];
        if (task.dismissed === true) continue;
        if (plans.some((item: TripPlan): boolean => item.id === task.planId && item.status === 'deleted')) continue;
        const brief = this.brief(task.briefId);
        result.push({ kind: 'task', id: task.taskId, briefId: task.briefId, planId: task.planId, taskId: task.taskId,
          title: brief === null ? '攻略规划' : travelBriefTitle(brief), companions: brief?.companions,
          cities: brief === null ? [] : brief.cities.map((segment: BriefCitySegment): string => segment.city),
          startDate: brief?.startDate ?? '', endDate: brief?.endDate ?? '', status: task.state, updatedAt: task.updatedAt,
          sessionId: task.sessionId });
      }
    }
    return result;
  }

  private boundBrief(session: TravelSession): PlanningBrief | null {
    const binding = this.deps.store.loadSessionBinding(session.sessionId);
    return binding === null ? null : this.brief(binding.briefId);
  }

  /** 用已确认的长期偏好补齐用户没有填写的字段；本次明确要求优先。 */
  private async withPreferences(brief: PlanningBrief): Promise<PlanningBrief> {
    return applyBriefPreferences(brief, await this.deps.preferences.read(), this.deps.now());
  }

  /** 先写事件再保存归约后的任务记录；两步之间中断时，下次按事件回放即可追平。状态机不接受的事件不会被写入。 */
  private commit(record: TravelTaskRecord, type: TravelTaskEventType, fields: TaskEventFields = {}): TravelTaskRecord {
    const event: TravelTaskEvent = { taskId: record.taskId, seq: record.seq + 1, type: type, at: this.deps.now(),
      attempt: fields.attempt ?? record.attempt, phase: fields.phase, detail: fields.detail };
    const next = applyTravelTaskEvent(record, event);
    if (next === record) return record;
    this.deps.store.appendTaskEvent(event);
    this.deps.store.saveTask(next);
    this.changed();
    return next;
  }

  private taskEvents(taskId: string): TravelTaskEvent[] {
    return this.deps.store.loadTaskEvents(taskId, 0);
  }

  private brief(id: string): PlanningBrief | null {
    return this.deps.store.loadBriefs().find((item: PlanningBrief): boolean => item.id === id) ?? null;
  }

  private plan(id: string): TripPlan | null {
    return this.deps.store.loadPlans().find((item: TripPlan): boolean => item.id === id) ?? null;
  }

  private task(id: string): TravelTaskRecord | null {
    return this.deps.store.loadTasks().find((item: TravelTaskRecord): boolean => item.taskId === id) ?? null;
  }

  private changed(): void {
    if (this.deps.onChanged !== undefined) this.deps.onChanged();
  }

  /** 账号由宿主会话提供：账号不可用时不执行任何命令。 */
  private async guard(work: () => Promise<TravelView>): Promise<TravelView> {
    try {
      this.deps.accountKey();
    } catch (error) {
      return errorView('账号信息暂不可用，请登录后重试');
    }
    try {
      return await work();
    } catch (error) {
      if (this.deps.onError !== undefined) this.deps.onError(error as Error);
      return errorView((error as Error).message);
    }
  }

  /** 同步命令的执行外壳，与 guard 的约定相同。 */
  private sync(work: () => TravelView): TravelView {
    try {
      this.deps.accountKey();
    } catch (error) {
      return errorView('账号信息暂不可用，请登录后重试');
    }
    try {
      return work();
    } catch (error) {
      if (this.deps.onError !== undefined) this.deps.onError(error as Error);
      return errorView((error as Error).message);
    }
  }
}
