import { AgentLoopRunner, AgentRunSummary } from '../../utils/AgentLoopRunner';
import { AgentLoopNativeApi } from 'libentry.so';
import { AgentStepNotice } from '../../utils/AgentStepNotice';
import { CloudModelClient } from '../../utils/CloudModelClient';
import { PhoneHdcRunSession } from '../../utils/selfhdc/PhoneHdcRunSession';
import { PhoneHdcWorkflowBridge } from '../../utils/selfhdc/PhoneHdcWorkflowBridge';
import { readChatCloudConfig } from '../../utils/ChatCloudConfig';
import { CloudModelConfig, cloudPlannerApiKey, cloudDeciderApiKey } from '../../ports/model/CloudModelConfig';
import { TaskExecutionContext } from '../../agent-core/task/TaskManager';
import { MobileCapabilityBindings } from './MobileCapabilityBindings';
import { reportEngineStep } from './MobileSteps';

const PHONE_GUI_RUN_MODE: string = 'phone-chat-cloud';

// 手机操作引擎（参考上游 AgentLoopRunner 执行链）：只负责“连接手机 → 规划应用 → 逐步截图、决策、动作”。
// 时限、取消、设备互斥和审计都不在这里：引擎只接收 Harness 的执行上下文，把每一步上报给 Harness，
// 并在被取消时停止。
export class PhoneGuiEngine {
  private readonly bindings: MobileCapabilityBindings;
  private readonly cloudClient: CloudModelClient;
  private readonly nativeApi: AgentLoopNativeApi;
  private activeSession: PhoneHdcRunSession | null = null;
  private activeRunner: AgentLoopRunner | null = null;
  private activeBridge: PhoneHdcWorkflowBridge | null = null;
  private held: boolean = false;

  constructor(bindings: MobileCapabilityBindings, cloudClient: CloudModelClient, nativeApi: AgentLoopNativeApi) {
    this.bindings = bindings;
    this.cloudClient = cloudClient;
    this.nativeApi = nativeApi;
  }

  // 引擎的取消入口：由 Harness 的取消令牌触发。会话负责断开 HDC、取消云端请求并回到 App。
  async cancelActive(): Promise<void> {
    if (this.activeSession !== null) {
      await this.activeSession.requestCancellation();
      return;
    }
    if (this.activeRunner !== null && this.activeRunner.getMode() === 'cloud') {
      await this.activeRunner.requestCancellation();
    }
  }

  // Harness 的暂停作用在设备桥接层：暂停期间不截图、不执行任何设备动作。
  // 桥接层由执行会话稍后创建，这里先记住暂停状态，桥接层一出现就生效。
  setHeld(held: boolean): void {
    this.held = held;
    if (this.activeBridge !== null) {
      if (held) { this.activeBridge.hold(); } else { this.activeBridge.release(); }
    }
  }

  // “继续”之前的准备：重新申请系统后台运行额度，并把本任务启动过的目标应用切回前台。
  // 此时暂停闸门还没有放开，所以引擎不会在懂你 Life 的界面上截图或操作。
  async prepareResume(): Promise<void> {
    let bridge = this.activeBridge;
    if (bridge === null) { return; }
    bridge.renewBackgroundBudget();
    await bridge.relaunchTarget();
  }

  private requireCloudAgentConfig(): void {
    let config = readChatCloudConfig();
    let ready = config.plannerBaseUrl.trim().length > 0 && config.deciderBaseUrl.trim().length > 0 &&
      cloudPlannerApiKey(config).trim().length > 0 && cloudDeciderApiKey(config).trim().length > 0;
    if (!ready) {
      throw new Error('PHONE_AGENT_CLOUD_CONFIG: 请在“我的 → 模型与智能体”配置云端 Planner / Decider 地址和密钥');
    }
  }

  /**
   * 执行一次手机操作。失败时抛错，由调用方归类；调用方必须订阅 context.cancellation 并调用 cancelActive()。
   */
  async run(context: TaskExecutionContext, task: string, returnOnSuccess: boolean,
    maxSteps: number = 0): Promise<AgentRunSummary> {
    if (this.activeSession !== null || this.activeRunner !== null) {
      throw new Error('PHONE_HDC_BUSY: 已有 Agent 正在执行或收尾');
    }
    let runner: AgentLoopRunner | null = null;
    let session = new PhoneHdcRunSession(this.bindings.context(), PHONE_GUI_RUN_MODE,
      async (): Promise<void> => { if (runner !== null) { await runner.requestCancellation(); } });
    runner = this.createAgentLoopRunner(session);
    let phoneRunner = runner;
    phoneRunner.useStepListener((step: AgentStepNotice): void => { reportEngineStep(context, step); });
    this.activeSession = session;
    this.activeRunner = phoneRunner;
    try {
      await session.run<void>('云端 Agent：' + task,
        async (bridge: PhoneHdcWorkflowBridge): Promise<void> => {
          this.activeBridge = bridge;
          if (this.held) { bridge.hold(); }
          phoneRunner.useDeviceBridgeForPhone(bridge);
          phoneRunner.useMaxSteps(maxSteps);
          await phoneRunner.runCloudTask(task, returnOnSuccess);
        }, async (): Promise<void> => {
          this.requireCloudAgentConfig();
        }, returnOnSuccess);
      return phoneRunner.lastRunSummary();
    } finally {
      this.activeBridge = null;
      if (this.activeSession === session) { this.activeSession = null; }
      if (this.activeRunner === phoneRunner) { this.activeRunner = null; }
    }
  }

  private createAgentLoopRunner(session: PhoneHdcRunSession): AgentLoopRunner {
    let runner: AgentLoopRunner = new AgentLoopRunner(
      this.bindings.filesDir(),
      '',
      '',
      this.nativeApi,
      this.cloudClient,
      (): CloudModelConfig => readChatCloudConfig(),
      (message: string): void => {
        this.bindings.log(message);
        session.record(message);
      },
      (message: string): void => {
        this.bindings.log(message);
        session.record(message);
      },
      async (response: string): Promise<boolean> => {
        return await this.bindings.approve(response);
      },
      async (response: string): Promise<boolean> => {
        return await this.bindings.approve(response);
      },
      'cloud'
    );
    return runner;
  }
}

// 失败分类（参考上游 classifyMobileGuiWorkflowFailure，并补上手机自控链路的错误码前缀）。
export function classifyPhoneGuiTaskFailure(message: string): string {
  let normalized = message.trim().toLowerCase();
  if (normalized.indexOf('phone_hdc_setup_required') >= 0) { return 'hdc_settings_required'; }
  if (normalized.indexOf('phone_hdc_busy') >= 0) { return 'hdc_busy'; }
  if (normalized.indexOf('phone_agent_cloud_config') >= 0) { return 'cloud_config_missing'; }
  if (normalized.indexOf('phone_hdc_cancelled') >= 0) { return 'user_cancelled'; }
  if (normalized.indexOf('timeout') >= 0 || normalized.indexOf('timed out') >= 0 ||
    normalized.indexOf('超时') >= 0 || normalized.indexOf('max_steps') >= 0 ||
    normalized.indexOf('max steps reached') >= 0 || normalized.indexOf('步数上限') >= 0) {
    return 'timeout';
  }
  if (normalized.indexOf('mismatch') >= 0 || normalized.indexOf('identity') >= 0 ||
    normalized.indexOf('包名不匹配') >= 0 || normalized.indexOf('应用不匹配') >= 0 ||
    normalized.indexOf('当前应用') >= 0) {
    return 'app_identity_mismatch';
  }
  if (normalized.indexOf('app_start') >= 0 || normalized.indexOf('startapp') >= 0 ||
    normalized.indexOf('start app') >= 0 || normalized.indexOf('拉起') >= 0 ||
    normalized.indexOf('启动应用') >= 0 || normalized.indexOf('open_app') >= 0) {
    return 'app_start_failed';
  }
  if (normalized.indexOf('phone_agent_incomplete') >= 0) { return 'task_incomplete'; }
  if (normalized.indexOf('planner') >= 0 || normalized.indexOf('app_name/package_name') >= 0 ||
    normalized.indexOf('app_name') >= 0 || normalized.indexOf('package_name') >= 0) {
    return 'planner_unavailable';
  }
  if (normalized.indexOf('decider') >= 0 || normalized.indexOf('qwendecider') >= 0) {
    return 'decider_unavailable';
  }
  return 'workflow_failed';
}
