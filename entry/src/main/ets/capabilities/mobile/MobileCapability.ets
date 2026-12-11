import {
  ActiveTaskInfo,
  TASK_DEVICE_BUSY_MESSAGE,
  TASK_NOT_CONFIRMED_MESSAGE,
  TaskAbortedError,
  TaskCancelReason,
  TaskEvent,
  TaskExecutionContext,
  TaskManager,
  TaskResult
} from '../../agent-core/task/TaskManager';
import { AgentRunSummary } from '../../utils/AgentLoopRunner';
import { AgentExecutionController } from '../../utils/AgentExecutionController';
import { WorkflowCancellation } from '../../utils/WorkflowCancellation';
import { WorkflowTask } from '../../utils/WorkflowTypes';
import { WorkflowStorage } from '../../utils/WorkflowStorage';
import { SelfHdcSetupGuard } from '../../utils/selfhdc/SelfHdcSetupGuard';
import { SelfHdcTestConfig, SelfHdcTestRunner } from '../../utils/selfhdc/SelfHdcTestRunner';
import { AppLogger } from '../../utils/AppLogger';
import { AI_LOGIN_REQUIRED_MESSAGE } from '../../ports/platform/AiAccessPort';
import { PhoneGuiTaskRequest, PhoneGuiTaskRunResult, phoneGuiTaskRunResult } from '../../agents/phone/PhoneGuiTaskTool';
import { MobileCapabilityBindings } from './MobileCapabilityBindings';
import { PhoneGuiEngine, classifyPhoneGuiTaskFailure } from './PhoneGuiEngine';
import { PhoneWorkflowEngine } from './PhoneWorkflowEngine';

export { MobileCapabilityBindings } from './MobileCapabilityBindings';

export interface MobileHomeTaskResult {
  success: boolean;
  error: string;
}

// 参考工程用这个错误码前缀表示“系统给的后台运行时间额度已用完”，它不是用户取消。
const BACKGROUND_EXPIRED_MARKER: string = 'PHONE_HDC_BACKGROUND_EXPIRED';

/**
 * 手机能力的统一入口（架构原则：Harness 负责管控，Capability 负责专业执行）。
 *
 * 聊天的手机操作工具、首页的「执行」面板、任务页的采集、手机 HDC 页的连接测试都从这里发起，
 * 并全部交给 Harness 的 TaskManager：人工确认、时限、取消、暂停、设备互斥和任务级审计只有这一套。
 * 本模块不自己创建任务生命周期、资源锁或任务级审计，只负责把执行上下文交给两个引擎、
 * 把 Harness 的取消与暂停信号接到引擎上，并把引擎的每一步上报给 Harness。
 */
export class MobileCapability {
  readonly taskManager: TaskManager;
  private readonly guiEngine: PhoneGuiEngine;
  private readonly workflowEngine: PhoneWorkflowEngine;
  private readonly bindings: MobileCapabilityBindings;
  private readonly offTaskEvents: () => void;

  constructor(taskManager: TaskManager, guiEngine: PhoneGuiEngine, workflowEngine: PhoneWorkflowEngine,
    bindings: MobileCapabilityBindings) {
    this.taskManager = taskManager;
    this.guiEngine = guiEngine;
    this.workflowEngine = workflowEngine;
    this.bindings = bindings;
    // 参考工程的界面入口（浮窗「终止」、手机 HDC 页的停止）通过它的执行控制器发出取消信号，
    // 这里统一转交给 Harness，由 Harness 经取消令牌向下传播。
    AgentExecutionController.registerLocalCancelHandler(async () => {
      this.cancelActive();
    });
    // Harness 的暂停状态作用在设备桥接层：暂停期间两个引擎都不截图、不执行任何设备动作。
    taskManager.onPauseChange((paused: boolean): void => {
      this.guiEngine.setHeld(paused);
      this.workflowEngine.setHeld(paused);
    });
    // 任务状态变化时同步到参考工程的执行控制器（电脑等设备上的悬浮窗用它显示状态）。
    this.offTaskEvents = taskManager.onTaskEvent((event: TaskEvent): void => { this.onTaskEvent(event); });
  }

  dispose(): void {
    this.offTaskEvents();
  }

  /** 取消信号的唯一入口。 */
  cancelActive(reason: TaskCancelReason = 'cancelled_by_user'): boolean {
    return this.taskManager.cancelActive(reason);
  }

  /**
   * 暂停任务的入口之一：用户在任务执行中回到懂你 Life 时调用。
   * 手机上普通应用无法在其他应用上方显示悬浮窗，用户要操作任务必须先回到本应用；
   * 回到本应用后目标应用被盖住，继续截图会让手机 Agent 把懂你 Life 当成目标，所以回到本应用即暂停。
   */
  pauseForHostForeground(): boolean {
    return this.taskManager.pauseActive();
  }

  /** 暂停/继续切换（控制条与悬浮窗上的按钮）。 */
  async togglePauseActive(): Promise<boolean> {
    return this.taskManager.isPaused() ? await this.resumeActive() : this.taskManager.pauseActive();
  }

  /**
   * 继续：先把目标应用切回前台并重新申请后台运行额度，再放开暂停闸门。
   * 准备失败时保持暂停，否则引擎会在懂你 Life 的界面上截图和操作。
   */
  async resumeActive(): Promise<boolean> {
    let active = this.taskManager.activeTask();
    if (active === null || !active.paused) {
      return false;
    }
    try {
      if (active.kind === 'workflow') {
        await this.workflowEngine.prepareResume();
      } else {
        await this.guiEngine.prepareResume();
      }
    } catch (e) {
      AppLogger.warnCause('MobileCapability', 'cannot return to the target app; task stays paused', e as Error);
      return false;
    }
    return this.taskManager.resumeActive();
  }

  isPaused(): boolean {
    return this.taskManager.isPaused();
  }

  isDeviceBusy(): boolean {
    return this.taskManager.isDeviceBusy();
  }

  // 聊天发起的手机任务是否正在进行。手机任务会把目标应用切到前台、本应用页面随之隐藏，
  // 页面层据此避免在隐藏时取消正在等待该任务的对话。
  hasActiveChatTask(): boolean {
    let active = this.taskManager.activeTask();
    return active !== null && active.source === 'chat';
  }

  onActiveTaskChange(listener: (info: ActiveTaskInfo | null) => void): () => void {
    return this.taskManager.onActiveTaskChange(listener);
  }

  private async ensureSetup(reason: string): Promise<boolean> {
    return await SelfHdcSetupGuard.ensure(this.bindings.uiContext(), this.bindings.filesDir(), reason, false);
  }

  private settingsRequired(): PhoneGuiTaskRunResult {
    return phoneGuiTaskRunResult(false, 'failed', 'hdc_settings_required',
      '请在“我的 > 手机 HDC”设置 IP 和无线调试连接端口后重新下发任务', true);
  }

  private async runGuiEngine(context: TaskExecutionContext, task: string, returnOnSuccess: boolean,
    maxSteps: number): Promise<AgentRunSummary> {
    context.cancellation.subscribe((): void => {
      this.guiEngine.cancelActive().catch((error: Error): void => {
        AppLogger.warnCause('MobileCapability', 'engine cancel failed', error);
      });
    });
    try {
      return await this.guiEngine.run(context, task, returnOnSuccess, maxSteps);
    } catch (e) {
      throw this.engineError(e as Error);
    }
  }

  // 聊天工具 run_mobile_gui_task 的执行入口。人工确认由 Harness 在任务启动前完成。
  async runGuiTask(request: PhoneGuiTaskRequest): Promise<PhoneGuiTaskRunResult> {
    if (!await this.ensureSetup('phone-chat-workflow')) {
      return this.settingsRequired();
    }
    this.bindings.log('手机 GUI 任务开始执行：' + request.task);
    let result = await this.taskManager.run<AgentRunSummary>(
      { kind: 'gui_task', source: 'chat', sessionId: 'chat', goal: request.task, maxSteps: request.maxSteps },
      (context: TaskExecutionContext): Promise<AgentRunSummary> =>
        this.runGuiEngine(context, request.task, true, request.maxSteps));
    this.bindings.log('手机 GUI 任务结束：' + result.termination +
      (result.error === undefined ? '' : '，' + result.error));
    return this.guiTaskResult(result);
  }

  // 首页「猜你喜欢」执行面板的入口：面板上的“开始”按钮就是用户看过任务后的确认。
  async runHomeTask(taskText: string, returnToHostAppOnFinish: boolean): Promise<MobileHomeTaskResult> {
    if (!this.bindings.ensureLogin()) {
      let blocked: MobileHomeTaskResult = { success: false, error: AI_LOGIN_REQUIRED_MESSAGE };
      return blocked;
    }
    let task = taskText.trim();
    if (task.length === 0) {
      let empty: MobileHomeTaskResult = { success: false, error: '请先输入云端 Agent 任务。' };
      return empty;
    }
    if (!await this.ensureSetup('phone-chat-cloud')) {
      let notConfigured: MobileHomeTaskResult = {
        success: false, error: 'PHONE_HDC_SETUP_REQUIRED: 请在“我的 > 手机 HDC”设置 IP 和无线调试连接端口后重新下发任务'
      };
      return notConfigured;
    }
    this.bindings.log('云端 Agent 开始执行（手机自控）：' + task);
    let result = await this.taskManager.run<AgentRunSummary>(
      { kind: 'gui_task', source: 'home', sessionId: 'home', goal: task },
      (context: TaskExecutionContext): Promise<AgentRunSummary> =>
        this.runGuiEngine(context, task, returnToHostAppOnFinish, 0));
    if (result.termination === 'completed') {
      this.bindings.log('云端 Agent 手机自控任务完成。');
      let done: MobileHomeTaskResult = { success: true, error: '' };
      return done;
    }
    let message = result.error === undefined || result.error.length === 0 ? this.terminationText(result.termination) :
      result.error;
    this.bindings.log('云端 Agent 手机自控失败：' + message);
    let failed: MobileHomeTaskResult = { success: false, error: message };
    return failed;
  }

  // 任务页的采集入口：任务页上的“运行”按钮就是用户看过任务后的确认。
  // 设备被占用时任务本身没有开始运行，这里把原因记为该任务的运行结局。
  async runWorkflow(task: WorkflowTask, cancellation: WorkflowCancellation): Promise<void> {
    let filesDir = this.bindings.filesDir();
    let result = await this.taskManager.run<void>(
      { kind: 'workflow', source: 'task_page', sessionId: 'task-page', goal: task.title },
      async (context: TaskExecutionContext): Promise<void> => {
        context.cancellation.subscribe((): void => { this.workflowEngine.cancelActive(); });
        try {
          await this.workflowEngine.run(context, task, cancellation);
        } catch (e) {
          throw this.engineError(e as Error);
        }
      });
    if (result.termination === 'failed' && result.error === TASK_DEVICE_BUSY_MESSAGE) {
      WorkflowStorage.updateTaskRun(filesDir, task.id, 'failed', TASK_DEVICE_BUSY_MESSAGE);
    }
  }

  // 手机 HDC 设置页的连接测试。它同样占用手机，必须经过同一个设备锁。
  async runDeviceTest(config: SelfHdcTestConfig): Promise<void> {
    let context = this.bindings.context();
    let result = await this.taskManager.run<void>(
      { kind: 'device_test', source: 'device_settings', sessionId: 'device-settings', goal: '手机 HDC 连接测试' },
      async (taskContext: TaskExecutionContext): Promise<void> => {
        taskContext.cancellation.subscribe((): void => { SelfHdcTestRunner.shared().cancel(); });
        try {
          await SelfHdcTestRunner.shared().run(context, config);
        } catch (e) {
          throw this.engineError(e as Error);
        }
      });
    if (result.termination !== 'completed') {
      throw new Error(result.error === undefined || result.error.length === 0 ?
        this.terminationText(result.termination) : result.error);
    }
  }

  // Harness 的任务状态 → 参考工程执行控制器的状态文字。步骤进行中的文字由引擎自己刷新。
  private onTaskEvent(event: TaskEvent): void {
    if (event.type === 'task_cancel_requested') {
      AgentExecutionController.updateFloatText('正在停止手机任务…');
      return;
    }
    if (event.type === 'task_paused') {
      AgentExecutionController.updateFloatText('手机任务已暂停');
      return;
    }
    if (event.type === 'task_resumed') {
      AgentExecutionController.updateFloatText('手机任务继续执行');
      return;
    }
    if (event.type === 'task_finished' && AgentExecutionController.isExecutionActive()) {
      // 任务确实已经结束：引擎如果没有来得及收尾，这里关闭执行状态，不让它停留在“执行中”。
      AgentExecutionController.finishExecution('手机任务 ' + (event.termination === undefined ? '结束' : event.termination));
    }
  }

  // 把引擎的错误码翻译成 Harness 认可的终止原因；其余错误原样返回。
  private engineError(error: Error): Error {
    if (error instanceof TaskAbortedError) {
      return error;
    }
    if (error.message.indexOf(BACKGROUND_EXPIRED_MARKER) >= 0) {
      return new TaskAbortedError('background_execution_expired', error.message);
    }
    return error;
  }

  private guiTaskResult(result: TaskResult<AgentRunSummary>): PhoneGuiTaskRunResult {
    let summary = result.value;
    if (result.termination === 'completed' && summary !== undefined) {
      let text = summary.actions.length === 0 ? '' : '在 ' + summary.targetApp + ' 中依次执行：' + summary.actions.join('；');
      return phoneGuiTaskRunResult(true, 'success', '', '', false, text, true, summary.targetApp,
        summary.packageName, summary.actions);
    }
    if (result.termination === 'cancelled_by_user' && result.error === TASK_NOT_CONFIRMED_MESSAGE) {
      // Harness 在启动前没有获得用户同意，任务没有启动。
      return phoneGuiTaskRunResult(false, 'rejected', 'user_rejected', '用户没有同意执行这个任务。', false);
    }
    if (result.termination === 'cancelled_by_user') {
      return phoneGuiTaskRunResult(false, 'cancelled', 'user_cancelled', '用户终止了手机操作，任务未完成。', false, '', true);
    }
    if (result.termination === 'app_disposed' || result.termination === 'login_revoked') {
      return phoneGuiTaskRunResult(false, 'cancelled', result.termination, this.terminationText(result.termination),
        false, '', true);
    }
    if (result.termination === 'deadline_exceeded') {
      return phoneGuiTaskRunResult(false, 'failed', 'timeout', this.terminationText(result.termination), true, '', true);
    }
    if (result.termination === 'background_execution_expired') {
      return phoneGuiTaskRunResult(false, 'failed', 'background_execution_expired',
        this.terminationText(result.termination), true, '', true);
    }
    let detail = result.error === undefined ? '' : result.error;
    if (detail === TASK_DEVICE_BUSY_MESSAGE) {
      return phoneGuiTaskRunResult(false, 'failed', 'hdc_busy', detail, true);
    }
    return phoneGuiTaskRunResult(false, 'failed', classifyPhoneGuiTaskFailure(detail), detail, true, '', true);
  }

  private terminationText(termination: string): string {
    if (termination === 'deadline_exceeded') { return '任务超过时限，已停止手机操作。'; }
    if (termination === 'background_execution_expired') { return '系统给的后台运行时间已用完，手机操作被系统中止。'; }
    if (termination === 'app_disposed') { return '应用已关闭，手机操作未完成。'; }
    if (termination === 'login_revoked') { return '登录已失效，手机操作未完成。'; }
    return '手机操作未完成。';
  }
}
