import { AgentScopeFactory } from '../module/AgentScopeFactory';
import { AgentScope } from '../runtime/AgentScope';
import {
  ManagedAbortReason,
  ManagedCancellationToken,
  ManagedDeadlineConfig,
  ManagedMonotonicClock,
  ManagedOperation,
  ManagedResourceAlertPort,
  ManagedScheduler
} from '../runtime/OperationLifecycle';
import { ManagedResourceLease, ManagedResourceScheduler } from '../runtime/OperationConcurrency';

/**
 * Harness 的统一任务入口（架构原则：Harness 负责管控，Capability 负责专业执行，Adapter 负责连接外部世界）。
 *
 * 手机等长任务不再各自维护超时、取消、资源锁和任务级审计，而是由 TaskManager 创建统一的任务执行上下文：
 * - 每个任务是一个独立的顶层 ManagedOperation，截止时间由任务类型决定，不隶属于发起它的那一轮对话；
 * - 需要确认的任务在启动前由 Harness 完成人工确认，未获确认的任务不会启动；
 * - 任务开始前必须申请执行资源（容量 1，被占用立即拒绝），任务结束且执行器真正停止后才释放；
 *   手机操作类任务共用设备锁，旅游规划任务使用自己的席位，两类任务可以同时运行；
 * - 取消与暂停只有一个来源：TaskManager，经同一个取消令牌传给执行器；
 * - 执行器通过执行上下文上报每一步（截图、决策、动作），Harness 汇总为任务事件和任务级审计；
 * - 结束时归类为固定的终止原因。
 *
 * Capability 不得自行创建与这里平行的任务生命周期、资源锁和任务级审计；
 * 但可以拥有自己的执行状态、领域事件和执行策略。
 */

export const PHONE_DEVICE_RESOURCE: string = 'HDC_PHONE';
/** 旅游规划任务的执行席位：与手机操作各自计数，互不阻塞。 */
export const TRAVEL_PLAN_RESOURCE: string = 'TRAVEL_PLAN';

export type TaskSource = 'chat' | 'home' | 'task_page' | 'device_settings';
export type TaskKind = 'gui_task' | 'workflow' | 'device_test' | 'travel_plan';
export type TaskTerminationReason =
  'completed' | 'failed' | 'cancelled_by_user' | 'deadline_exceeded' |
  'background_execution_expired' | 'app_disposed' | 'login_revoked';
export type TaskCancelReason = 'cancelled_by_user' | 'login_revoked' | 'app_disposed';
export type TaskConfirmationDecision = 'approved' | 'rejected' | 'dismissed';

export interface TaskRequest {
  kind: TaskKind;
  source: TaskSource;
  sessionId: string;
  goal: string;
  maxSteps?: number;
  /** 任务归属的账号分区键；省略时审计只记录会话。 */
  accountKey?: string;
}

/** 执行器上报的执行细节：一次截图、一次模型决策或一次设备动作。 */
export interface TaskStepNotice {
  kind: 'screenshot' | 'decision' | 'action';
  action?: string;
  detail?: string;
}

export interface TaskExecutionContext {
  readonly taskId: string;
  readonly sessionId: string;
  readonly source: TaskSource;
  readonly kind: TaskKind;
  readonly scope: AgentScope;
  /** 截止时刻（TaskManager 所用单调时钟的读数）。 */
  readonly deadlineAt: number;
  readonly cancellation: ManagedCancellationToken;
  /** 上报一步执行细节；任务已结束或 taskId 不匹配时忽略。 */
  readonly emitStep: (notice: TaskStepNotice) => void;
}

export type TaskEventType = 'task_started' | 'task_step' | 'task_cancel_requested' | 'task_paused' |
  'task_resumed' | 'task_finished';

export interface TaskEvent {
  taskId: string;
  seq: number;
  type: TaskEventType;
  source: TaskSource;
  kind: TaskKind;
  goal: string;
  /** TaskManager 单调时钟读数。 */
  at: number;
  /** 墙上时钟（毫秒）。 */
  atWallMs: number;
  /** task_step 事件的序号（从 1 开始）及内容。 */
  stepIndex?: number;
  step?: TaskStepNotice;
  termination?: TaskTerminationReason;
}

export interface TaskResult<T> {
  taskId: string;
  termination: TaskTerminationReason;
  value?: T;
  error?: string;
  startedAt: number;
  finishedAt: number;
}

export interface TaskAuditEntry {
  taskId: string;
  kind: TaskKind;
  source: TaskSource;
  sessionId: string;
  /** 任务归属的账号分区键；来自发起入口的会话。 */
  accountKey: string;
  goal: string;
  startedAt: number;
  finishedAt: number;
  /** 墙上时钟（毫秒），便于人阅读审计记录。 */
  startedAtWallMs: number;
  finishedAtWallMs: number;
  termination: TaskTerminationReason;
  error: string;
  /** 执行期间上报的截图、视觉决策和设备动作次数。 */
  screenshots: number;
  decisions: number;
  actions: number;
  /** 依次执行的动作摘要（最多保留前若干条）。 */
  actionSummary: string[];
}

/** 任务级审计由 Harness 负责；Capability 只提供执行细节。 */
export interface TaskAuditPort {
  record(entry: TaskAuditEntry): void;
}

/** 人工确认由 Harness 负责：需要确认的任务在启动前必须获得用户同意。 */
export interface TaskConfirmationPort {
  needsConfirmation(request: TaskRequest): boolean;
  confirm(request: TaskRequest): Promise<TaskConfirmationDecision>;
}

export interface ActiveTaskInfo {
  taskId: string;
  kind: TaskKind;
  source: TaskSource;
  goal: string;
  /** 剩余时限（毫秒）。 */
  deadlineInMs: number;
  paused: boolean;
}

export interface TaskManagerDeps {
  clock: ManagedMonotonicClock;
  scheduler: ManagedScheduler;
  resources: ManagedResourceScheduler;
  audit?: TaskAuditPort;
  alerts?: ManagedResourceAlertPort | null;
  wallClock?: () => number;
  /** 为任务创建运行标识；默认按 mobile-capability 归属创建。 */
  scopeFactory?: (taskId: string, request: TaskRequest) => AgentScope;
  confirmation?: TaskConfirmationPort;
}

/** 执行器用它声明一个 Harness 认可的终止原因（例如系统后台运行额度耗尽）。 */
export class TaskAbortedError extends Error {
  readonly termination: TaskTerminationReason;

  constructor(termination: TaskTerminationReason, message: string) {
    super(message);
    this.name = 'TaskAbortedError';
    this.termination = termination;
  }
}

const TASK_GUI_BASE_MS = 60 * 1000;
const TASK_GUI_PER_STEP_MS = 30 * 1000;
const TASK_GUI_DEFAULT_STEPS = 15;
const TASK_WORKFLOW_MS = 20 * 60 * 1000;
const TASK_DEVICE_TEST_MS = 2 * 60 * 1000;
/** 旅游规划：查询多座城市的地点、天气与路线并完成排程，预留 10 分钟。 */
const TASK_TRAVEL_PLAN_MS = 10 * 60 * 1000;
const TASK_ACTION_SUMMARY_LIMIT = 50;
export const TASK_DEVICE_BUSY_MESSAGE: string = '手机正在被其他任务使用，请等它结束后再试';
export const TASK_TRAVEL_BUSY_MESSAGE: string = '已有攻略正在规划，请等它结束后再试';
/** 需要确认的任务没有获得用户同意时的结果说明。 */
export const TASK_NOT_CONFIRMED_MESSAGE: string = '用户没有同意执行这个任务';

/** 执行期间累计的执行细节，写入任务级审计。 */
interface TaskProgress {
  screenshots: number;
  decisions: number;
  actions: number;
  actionSummary: string[];
}

const NO_PROGRESS: TaskProgress = { screenshots: 0, decisions: 0, actions: 0, actionSummary: [] };

interface ActiveTaskState extends TaskProgress {
  taskId: string;
  kind: TaskKind;
  source: TaskSource;
  goal: string;
  operation: ManagedOperation<void>;
  cancelReason: TaskCancelReason | null;
  paused: boolean;
  /** 暂停那一刻的剩余时限（毫秒）；未暂停时为 null，恢复时据此还原剩余时限。 */
  remainingAtPause: number | null;
  seq: number;
  stepIndex: number;
}

/** 任务时限的唯一来源：由任务类型决定，不沿用发起入口（如一轮对话）的时限。 */
export function taskDeadlineMs(kind: TaskKind, maxSteps: number = 0): number {
  if (kind === 'gui_task') {
    let steps = Number.isInteger(maxSteps) && maxSteps > 0 ? maxSteps : TASK_GUI_DEFAULT_STEPS;
    return TASK_GUI_BASE_MS + TASK_GUI_PER_STEP_MS * steps;
  }
  if (kind === 'travel_plan') return TASK_TRAVEL_PLAN_MS;
  return kind === 'workflow' ? TASK_WORKFLOW_MS : TASK_DEVICE_TEST_MS;
}

/** 手机操作类任务共用设备锁；旅游规划使用自己的执行席位，两者可以同时进行。 */
export function isPhoneTaskKind(kind: TaskKind): boolean {
  return kind !== 'travel_plan';
}

export function taskResource(kind: TaskKind): string {
  return isPhoneTaskKind(kind) ? PHONE_DEVICE_RESOURCE : TRAVEL_PLAN_RESOURCE;
}

export function taskBusyMessage(kind: TaskKind): string {
  return isPhoneTaskKind(kind) ? TASK_DEVICE_BUSY_MESSAGE : TASK_TRAVEL_BUSY_MESSAGE;
}

/** 运行标识与资源告警里登记的任务归属。 */
export function taskOwner(kind: TaskKind): string {
  return isPhoneTaskKind(kind) ? 'mobile-capability' : 'travel-planner';
}

export class TaskManager {
  private readonly clock: ManagedMonotonicClock;
  private readonly scheduler: ManagedScheduler;
  private readonly resources: ManagedResourceScheduler;
  private readonly audit: TaskAuditPort | null;
  private readonly alerts: ManagedResourceAlertPort | null;
  private readonly wallClock: () => number;
  private readonly scopeFactory: (taskId: string, request: TaskRequest) => AgentScope;
  private readonly confirmation: TaskConfirmationPort | null;
  /**
   * 正在运行的任务。手机操作类任务共用设备锁，同一时间最多一个；旅游规划任务有自己的执行席位，
   * 因此两者可以同时运行，但各自的活动状态、事件订阅和暂停控制互不混用。
   */
  private active: ActiveTaskState[] = [];
  private sequence: number = 0;
  private activeListeners: ((info: ActiveTaskInfo | null) => void)[] = [];
  private eventListeners: ((event: TaskEvent) => void)[] = [];
  private travelEventListeners: ((event: TaskEvent) => void)[] = [];
  private pauseListeners: ((paused: boolean) => void)[] = [];

  constructor(deps: TaskManagerDeps) {
    this.clock = deps.clock;
    this.scheduler = deps.scheduler;
    this.resources = deps.resources;
    this.audit = deps.audit ?? null;
    this.alerts = deps.alerts ?? null;
    this.wallClock = deps.wallClock ?? ((): number => Date.now());
    this.confirmation = deps.confirmation ?? null;
    let defaultFactory = new AgentScopeFactory();
    this.scopeFactory = deps.scopeFactory ?? ((taskId: string, request: TaskRequest): AgentScope =>
      defaultFactory.create({ agentId: taskOwner(request.kind), userId: 'local-user', sessionId: request.sessionId, runId: taskId }));
    if (this.resources.capacity(PHONE_DEVICE_RESOURCE) < 1) {
      this.resources.configure(PHONE_DEVICE_RESOURCE, 1);
    }
    if (this.resources.capacity(TRAVEL_PLAN_RESOURCE) < 1) {
      this.resources.configure(TRAVEL_PLAN_RESOURCE, 1);
    }
  }

  /** 正在运行的手机操作类任务；旅游规划任务请用 travelTask()。 */
  activeTask(): ActiveTaskInfo | null {
    return this.infoOf(this.phoneActive());
  }

  /** 正在运行的旅游规划任务。 */
  travelTask(): ActiveTaskInfo | null {
    return this.infoOf(this.travelActive());
  }

  isDeviceBusy(): boolean {
    return !this.resources.isFree(PHONE_DEVICE_RESOURCE);
  }

  isTravelBusy(): boolean {
    return !this.resources.isFree(TRAVEL_PLAN_RESOURCE);
  }

  /** 订阅手机操作类任务的开始/结束；任务结束时回调收到 null。返回取消订阅函数。 */
  onActiveTaskChange(listener: (info: ActiveTaskInfo | null) => void): () => void {
    this.activeListeners.push(listener);
    return (): void => {
      this.activeListeners = this.activeListeners.filter((item: (info: ActiveTaskInfo | null) => void): boolean => item !== listener);
    };
  }

  /** 订阅手机操作类任务的事件：开始、每一步、请求取消、暂停、恢复、结束。返回取消订阅函数。 */
  onTaskEvent(listener: (event: TaskEvent) => void): () => void {
    this.eventListeners.push(listener);
    return (): void => {
      this.eventListeners = this.eventListeners.filter((item: (event: TaskEvent) => void): boolean => item !== listener);
    };
  }

  /** 订阅旅游规划任务的事件，与手机任务的事件分开投递。返回取消订阅函数。 */
  onTravelTaskEvent(listener: (event: TaskEvent) => void): () => void {
    this.travelEventListeners.push(listener);
    return (): void => {
      this.travelEventListeners = this.travelEventListeners.filter((item: (event: TaskEvent) => void): boolean => item !== listener);
    };
  }

  /** 订阅暂停状态变化；执行器一方据此把暂停应用到自己的执行流程。返回取消订阅函数。 */
  onPauseChange(listener: (paused: boolean) => void): () => void {
    this.pauseListeners.push(listener);
    return (): void => {
      this.pauseListeners = this.pauseListeners.filter((item: (paused: boolean) => void): boolean => item !== listener);
    };
  }

  /** 取消信号的唯一入口：经由任务自己的取消令牌向下传播。这里作用于手机操作类任务。 */
  cancelActive(reason: TaskCancelReason = 'cancelled_by_user'): boolean {
    let active = this.phoneActive();
    return active === null ? false : this.cancel(active.taskId, reason);
  }

  cancel(taskId: string, reason: TaskCancelReason = 'cancelled_by_user'): boolean {
    let active = this.stateOf(taskId);
    if (active === null) return false;
    if (active.operation.cancellation.cancelled) return false;
    active.cancelReason = reason;
    // 暂停中的执行器要等恢复后才会看到取消信号，因此先恢复再取消。
    this.setPaused(active, false);
    this.emitEvent('task_cancel_requested', active);
    let abortReason: ManagedAbortReason = reason === 'app_disposed' ? 'disposed' : 'cancelled';
    active.operation.abort(abortReason).catch((): void => {});
    return true;
  }

  pauseActive(): boolean {
    let active = this.phoneActive();
    if (active === null || active.paused) return false;
    this.setPaused(active, true);
    return true;
  }

  resumeActive(): boolean {
    let active = this.phoneActive();
    if (active === null || !active.paused) return false;
    this.setPaused(active, false);
    return true;
  }

  isPaused(): boolean {
    let active = this.phoneActive();
    return active !== null && active.paused;
  }

  /**
   * 创建并运行一个任务。执行器只接收执行上下文；它的取消入口由调用方在执行器内部订阅 context.cancellation 完成。
   * 返回时执行器已经停止、设备锁已经释放。
   */
  async run<T>(request: TaskRequest,
    executor: (context: TaskExecutionContext) => Promise<T>): Promise<TaskResult<T>> {
    // 需要确认的任务在启动前由 Harness 完成人工确认：确认等待不占用任务时限，也不占用设备。
    if (!await this.confirmed(request)) {
      let declined: TaskResult<T> = { taskId: this.newTaskId(), termination: 'cancelled_by_user',
        error: TASK_NOT_CONFIRMED_MESSAGE, startedAt: this.clock.monotonicNow(), finishedAt: this.clock.monotonicNow() };
      this.recordAudit(request, declined, NO_PROGRESS);
      return declined;
    }
    let now = this.clock.monotonicNow();
    let taskId = this.newTaskId();
    let startedAt = now;
    let startedAtWall = this.wallClock();
    let scope = this.scopeFactory(taskId, request);
    let deadlineConfig: ManagedDeadlineConfig = {
      clock: this.clock, scheduler: this.scheduler, deadlineMs: taskDeadlineMs(request.kind, request.maxSteps)
    };
    let operation = new ManagedOperation<void>(taskId, scope.traceId, deadlineConfig, this.alerts, taskOwner(request.kind));
    // 执行席位先于任务启动申请：被同类任务占用时立即拒绝，不在这里排队（旅游任务的排队由规划服务负责）。
    let lease: ManagedResourceLease;
    try {
      lease = this.resources.acquire(taskResource(request.kind), operation.cancellation, taskId);
    } catch (e) {
      let busy: TaskResult<T> = {
        taskId: taskId, termination: 'failed', error: taskBusyMessage(request.kind),
        startedAt: startedAt, finishedAt: this.clock.monotonicNow()
      };
      this.recordAudit(request, busy, NO_PROGRESS, startedAtWall);
      return busy;
    }
    if (!operation.start()) {
      // 启动前就已超过截止时间或被取消：没有执行任何设备操作。
      lease.release();
      let notStarted: TaskResult<T> = {
        taskId: taskId, termination: this.cancelTermination(operation, null) ?? 'failed',
        error: '任务启动前已超过截止时间', startedAt: startedAt, finishedAt: this.clock.monotonicNow()
      };
      this.recordAudit(request, notStarted, NO_PROGRESS, startedAtWall);
      return notStarted;
    }
    let state: ActiveTaskState = {
      taskId: taskId, kind: request.kind, source: request.source, goal: request.goal,
      operation: operation, cancelReason: null, paused: false, remainingAtPause: null, seq: 0, stepIndex: 0,
      screenshots: 0, decisions: 0, actions: 0, actionSummary: []
    };
    const context: TaskExecutionContext = {
      taskId: taskId, sessionId: request.sessionId, source: request.source, kind: request.kind,
      scope: scope, deadlineAt: operation.deadlineAt, cancellation: operation.cancellation,
      emitStep: (notice: TaskStepNotice): void => { this.recordStep(state, notice); }
    };
    const settled: Promise<T> = Promise.resolve().then((): Promise<T> => executor(context));
    // 锁随任务资源关闭：先等执行器真正停止，再释放设备。它在任务取消时不会被提前释放。
    operation.resources.register('provider', {
      close: async (): Promise<void> => {
        try { await settled.catch((): void => {}); } finally { lease.release(); }
      }
    });
    this.active.push(state);
    this.emitEvent('task_started', state);
    if (isPhoneTaskKind(state.kind)) this.notifyActive();
    let value: T | undefined;
    let error: Error | null = null;
    try { value = await settled; } catch (e) {
      // 执行器可能以非 Error 值拒绝；统一成 Error 以便归类和记录。
      error = e instanceof Error ? e : new Error(String(e));
    }
    let termination = this.terminationOf(state, error);
    if (error === null) await operation.finishSuccess(undefined);
    else await operation.finishFailure(error);
    this.active = this.active.filter((item: ActiveTaskState): boolean => item !== state);
    this.emitEvent('task_finished', state, termination);
    if (isPhoneTaskKind(state.kind)) this.notifyActive();
    let result: TaskResult<T> = {
      taskId: taskId, termination: termination, value: value, error: error === null ? undefined : error.message,
      startedAt: startedAt, finishedAt: this.clock.monotonicNow()
    };
    this.recordAudit(request, result, state, startedAtWall);
    return result;
  }

  private async confirmed(request: TaskRequest): Promise<boolean> {
    if (this.confirmation === null || !this.confirmation.needsConfirmation(request)) return true;
    try { return await this.confirmation.confirm(request) === 'approved'; }
    catch (_error) { return false; } // 确认弹窗关闭或失败都按未确认处理
  }

  private newTaskId(): string {
    return 'task-' + Math.floor(this.clock.monotonicNow()).toString() + '-' + (++this.sequence).toString();
  }

  private recordStep(state: ActiveTaskState, notice: TaskStepNotice): void {
    // 任务已经结束（或被新的任务取代）时到达的上报不再计入。
    if (this.stateOf(state.taskId) !== state) return;
    state.stepIndex += 1;
    let step: TaskStepNotice = { kind: notice.kind, action: notice.action ?? '', detail: notice.detail ?? '' };
    if (notice.kind === 'screenshot') { state.screenshots += 1; }
    else if (notice.kind === 'decision') { state.decisions += 1; }
    else {
      state.actions += 1;
      if (state.actionSummary.length < TASK_ACTION_SUMMARY_LIMIT) {
        state.actionSummary.push(notice.action + (notice.detail !== undefined && notice.detail.length > 0 ? ' ' + notice.detail : ''));
      }
    }
    this.emitEvent('task_step', state, undefined, state.stepIndex, step);
  }

  private setPaused(state: ActiveTaskState, paused: boolean): void {
    if (state.paused === paused) return;
    if (paused) {
      state.remainingAtPause = Math.max(0, state.operation.deadlineAt - this.clock.monotonicNow());
    } else {
      // 暂停的时间不计入任务时限：恢复后的剩余时限等于暂停那一刻的剩余时限，暂停久了再继续也不会因为超时失败。
      if (state.remainingAtPause !== null) {
        state.operation.extendDeadline(state.remainingAtPause);
        state.remainingAtPause = null;
      }
    }
    state.paused = paused;
    this.emitEvent(paused ? 'task_paused' : 'task_resumed', state);
    this.notifyActive();
    for (let listener of this.pauseListeners.slice()) {
      try { listener(paused); } catch (_error) { /* 订阅方异常不影响任务 */ }
    }
  }

  private terminationOf(state: ActiveTaskState, error: Error | null): TaskTerminationReason {
    // 执行器明确声明的终止原因优先（例如系统后台运行额度耗尽，不属于用户取消）。
    if (error instanceof TaskAbortedError) return error.termination;
    return this.cancelTermination(state.operation, state.cancelReason) ?? (error === null ? 'completed' : 'failed');
  }

  /** 任务是否因取消/超时/销毁而终止；否则返回 null。 */
  private cancelTermination(operation: ManagedOperation<void>,
    cancelReason: TaskCancelReason | null): TaskTerminationReason | null {
    let reason = operation.cancellation.reason;
    if (reason === 'timeout') return 'deadline_exceeded';
    if (reason === 'disposed') return 'app_disposed';
    if (reason === 'cancelled') return cancelReason ?? 'cancelled_by_user';
    return null;
  }

  private emitEvent(type: TaskEventType, state: ActiveTaskState, termination?: TaskTerminationReason,
    stepIndex?: number, step?: TaskStepNotice): void {
    // 两类任务的订阅者互不串扰：手机能力的监听者不会把旅游任务的结束当成手机任务结束。
    let listeners = isPhoneTaskKind(state.kind) ? this.eventListeners : this.travelEventListeners;
    if (listeners.length === 0) return;
    let event: TaskEvent = {
      taskId: state.taskId, seq: ++state.seq, type: type, source: state.source, kind: state.kind, goal: state.goal,
      at: this.clock.monotonicNow(), atWallMs: this.wallClock(), termination: termination,
      stepIndex: stepIndex, step: step
    };
    for (let listener of listeners.slice()) {
      try { listener(event); } catch (_error) { /* 订阅方异常不影响任务 */ }
    }
  }

  private recordAudit<T>(request: TaskRequest, result: TaskResult<T>, progress: TaskProgress,
    startedAtWall: number = 0): void {
    if (this.audit === null) return;
    let entry: TaskAuditEntry = {
      taskId: result.taskId, kind: request.kind, source: request.source, sessionId: request.sessionId,
      accountKey: request.accountKey ?? '',
      goal: request.goal, startedAt: result.startedAt, finishedAt: result.finishedAt,
      startedAtWallMs: startedAtWall, finishedAtWallMs: this.wallClock(),
      termination: result.termination, error: result.error ?? '',
      screenshots: progress.screenshots, decisions: progress.decisions, actions: progress.actions,
      actionSummary: progress.actionSummary.slice()
    };
    try { this.audit.record(entry); } catch (_error) { /* 审计写入失败不影响任务结果 */ }
  }

  private phoneActive(): ActiveTaskState | null {
    for (let i = 0; i < this.active.length; i++) {
      if (isPhoneTaskKind(this.active[i].kind)) return this.active[i];
    }
    return null;
  }

  private travelActive(): ActiveTaskState | null {
    for (let i = 0; i < this.active.length; i++) {
      if (!isPhoneTaskKind(this.active[i].kind)) return this.active[i];
    }
    return null;
  }

  private stateOf(taskId: string): ActiveTaskState | null {
    for (let i = 0; i < this.active.length; i++) {
      if (this.active[i].taskId === taskId) return this.active[i];
    }
    return null;
  }

  private infoOf(active: ActiveTaskState | null): ActiveTaskInfo | null {
    if (active === null) return null;
    return {
      taskId: active.taskId, kind: active.kind, source: active.source, goal: active.goal,
      deadlineInMs: Math.max(0, active.operation.deadlineAt - this.clock.monotonicNow()),
      paused: active.paused
    };
  }

  private notifyActive(): void {
    let info = this.activeTask();
    for (let listener of this.activeListeners.slice()) {
      try { listener(info); } catch (_error) { /* 订阅方异常不影响任务 */ }
    }
  }
}
