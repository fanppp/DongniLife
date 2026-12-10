import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { AgentLoopRunner, AgentRunSummary } from '../../utils/AgentLoopRunner';
import { AgentLoopNativeApi } from 'libentry.so';
import { AgentExecutionController } from '../../utils/AgentExecutionController';
import { CloudModelClient } from '../../utils/CloudModelClient';
import { PhoneHdcRunSession } from '../../utils/selfhdc/PhoneHdcRunSession';
import { PhoneHdcWorkflowBridge } from '../../utils/selfhdc/PhoneHdcWorkflowBridge';
import { SelfHdcSetupGuard } from '../../utils/selfhdc/SelfHdcSetupGuard';
import { SelfHdcTestRunner } from '../../utils/selfhdc/SelfHdcTestRunner';
import { selfHdcEnsureDirectory, selfHdcWriteAtomicText } from '../../utils/selfhdc/SelfHdcFiles';
import { stringifyJsonCompat } from '../../utils/JsonCompat';
import { AppLogger } from '../../utils/AppLogger';
import { readChatCloudConfig } from '../../utils/ChatCloudConfig';
import { AI_LOGIN_REQUIRED_MESSAGE } from '../../ports/platform/AiAccessPort';
import { CloudModelConfig, cloudPlannerApiKey, cloudDeciderApiKey } from '../../ports/model/CloudModelConfig';
import {
  PhoneGuiTaskRequest,
  PhoneGuiTaskRunResult,
  phoneGuiTaskRunResult
} from '../../agents/phone/PhoneGuiTaskTool';

export interface PhoneAgentTaskBindings {
  context: () => common.UIAbilityContext;
  uiContext: () => UIContext;
  filesDir: () => string;
  ensureLogin: () => boolean;
  log: (message: string) => void;
  approve: (response: string) => Promise<boolean>;
  // 手机任务执行期间定时调用，用来续期当前对话的时限（聊天工具需要；首页入口可不提供）。
  keepAlive?: () => void;
}

// 续期间隔要明显短于每次续期的时长，保证时限始终落在任务完成之前。
const PHONE_GUI_KEEP_ALIVE_INTERVAL_MS: number = 30000;

export interface PhoneAgentTaskResult {
  success: boolean;
  error: string;
}

// 每次手机任务的审计记录：谁发起、做了什么、结果如何。写入应用沙箱 self_hdc/audit/，
// 只含任务文字与动作摘要，不含截图、密钥或页面内容。
export interface PhoneAgentAuditRecord {
  schemaVersion: number;
  runId: string;
  source: string;
  finishedAt: string;
  task: string;
  outcome: string;
  error: string;
  targetApp: string;
  packageName: string;
  actions: string[];
  returnedToApp: boolean;
}

const PHONE_AGENT_AUDIT_SCHEMA_VERSION: number = 1;

const PHONE_AGENT_RUN_MODE: string = 'phone-chat-cloud';

// 手机自控 + 云端 Agent：首页「操控手机完成 / 千问协同完成」共用的执行入口。
// 设备动作经本机无线调试端口下发，规划与每一步决策由配置的云端 Planner / Decider 完成。
export class PhoneAgentTaskRunner {
  private readonly bindings: PhoneAgentTaskBindings;
  private readonly cloudClient: CloudModelClient;
  private readonly nativeApi: AgentLoopNativeApi;
  private activeSession: PhoneHdcRunSession | null = null;
  private activeRunner: AgentLoopRunner | null = null;
  private guiTaskActive: boolean = false;

  constructor(bindings: PhoneAgentTaskBindings, cloudClient: CloudModelClient, nativeApi: AgentLoopNativeApi) {
    this.bindings = bindings;
    this.cloudClient = cloudClient;
    this.nativeApi = nativeApi;
    // 浮窗「终止」只发取消信号；会话负责断开 HDC、取消云端请求并回到 App。
    AgentExecutionController.registerCloudCancelHandler(async () => {
      if (this.activeSession !== null) {
        await this.activeSession.requestCancellation();
        return;
      }
      if (this.activeRunner !== null && this.activeRunner.getMode() === 'cloud') {
        await this.activeRunner.requestCancellation();
      }
    });
  }

  isBusy(): boolean {
    return SelfHdcTestRunner.shared().snapshot().running || this.activeSession !== null;
  }

  cancelIfActive(): void {
    if (AgentExecutionController.isExecutionActive()) {
      AgentExecutionController.requestCancellation();
    }
  }

  // 聊天工具发起的手机任务是否正在进行。任务会把目标应用切到前台、本应用页面随之隐藏，
  // 页面层据此避免在隐藏时取消对话（对话一旦取消会连带停掉手机操作）。
  isGuiTaskActive(): boolean {
    return this.guiTaskActive;
  }

  async submit(taskText: string, returnToHostAppOnFinish: boolean): Promise<PhoneAgentTaskResult> {
    if (!this.bindings.ensureLogin()) {
      let blocked: PhoneAgentTaskResult = { success: false, error: AI_LOGIN_REQUIRED_MESSAGE };
      return blocked;
    }
    let task = taskText.trim();
    if (task.length === 0) {
      let empty: PhoneAgentTaskResult = { success: false, error: '请先输入云端 Agent 任务。' };
      return empty;
    }
    if (this.isBusy()) {
      let busy: PhoneAgentTaskResult = { success: false, error: '已有手机测试或 GUI 任务正在执行，请先结束当前任务' };
      return busy;
    }
    this.bindings.log('云端 Agent 开始执行（手机自控）：' + task);
    try {
      await this.runPhoneCloudAgent(task, returnToHostAppOnFinish, 'home');
      this.bindings.log('云端 Agent 手机自控任务完成。');
      let done: PhoneAgentTaskResult = { success: true, error: '' };
      return done;
    } catch (e) {
      let message = (e as Error).message;
      this.bindings.log('云端 Agent 手机自控失败：' + message);
      let failed: PhoneAgentTaskResult = { success: false, error: message };
      return failed;
    }
  }

  // 聊天工具 run_mobile_gui_task 的执行入口（参考上游 runPhoneMobileGuiTaskForChatSession）：
  // 用户已在弹窗确认，这里负责连接手机自控并运行云端 Agent，返回可供模型引用的客观结果。
  async runGuiTask(request: PhoneGuiTaskRequest): Promise<PhoneGuiTaskRunResult> {
    if (this.isBusy()) {
      return phoneGuiTaskRunResult(false, 'failed', 'hdc_busy', '已有 Agent 正在执行或收尾', true);
    }
    if (!await SelfHdcSetupGuard.ensure(this.bindings.uiContext(), this.bindings.filesDir(), 'phone-chat-workflow', false)) {
      return phoneGuiTaskRunResult(false, 'failed', 'hdc_settings_required',
        '请在“我的 > 手机 HDC”设置 IP 和无线调试连接端口后重新下发任务', true);
    }
    if (this.isBusy()) {
      return phoneGuiTaskRunResult(false, 'failed', 'hdc_busy', '已有 Agent 正在执行或收尾', true);
    }
    this.bindings.log('手机 GUI 任务开始执行：' + request.task);
    this.guiTaskActive = true;
    let heartbeat = this.startKeepAlive();
    try {
      try {
        let summary = await this.runPhoneCloudAgent(request.task, true, 'chat', request.maxSteps);
        this.bindings.log('手机 GUI 任务执行完成：' + summary.targetApp + '，动作 ' + summary.actions.length.toString() + ' 步');
        let summaryText = summary.actions.length === 0 ? '' :
          '在 ' + summary.targetApp + ' 中依次执行：' + summary.actions.join('；');
        return phoneGuiTaskRunResult(true, 'success', '', '', false, summaryText, true, summary.targetApp,
          summary.packageName, summary.actions);
      } catch (e) {
        let message = (e as Error).message;
        this.bindings.log('手机自控 GUI 工具失败：' + message);
        if (message.indexOf('PHONE_HDC_CANCELLED') >= 0) {
          return phoneGuiTaskRunResult(false, 'cancelled', 'user_cancelled', '用户终止了手机操作，任务未完成。', false, '', true);
        }
        return phoneGuiTaskRunResult(false, 'failed', classifyPhoneGuiTaskFailure(message), message, true, '', true);
      }
    } finally {
      if (heartbeat !== null) clearInterval(heartbeat);
      this.guiTaskActive = false;
    }
  }

  private startKeepAlive(): number | null {
    if (this.bindings.keepAlive === undefined) return null;
    let keepAlive = this.bindings.keepAlive;
    keepAlive();
    return setInterval((): void => { keepAlive(); }, PHONE_GUI_KEEP_ALIVE_INTERVAL_MS);
  }

  private requireCloudAgentConfig(): void {
    let config = readChatCloudConfig();
    let ready = config.plannerBaseUrl.trim().length > 0 && config.deciderBaseUrl.trim().length > 0 &&
      cloudPlannerApiKey(config).trim().length > 0 && cloudDeciderApiKey(config).trim().length > 0;
    if (!ready) {
      throw new Error('PHONE_AGENT_CLOUD_CONFIG: 请在“我的 → 模型与智能体”配置云端 Planner / Decider 地址和密钥');
    }
  }

  private async runPhoneCloudAgent(task: string, returnOnSuccess: boolean, source: string,
    maxSteps: number = 0): Promise<AgentRunSummary> {
    if (this.activeSession !== null || this.activeRunner !== null) {
      throw new Error('PHONE_HDC_BUSY: 已有 Agent 正在执行或收尾');
    }
    if (!await SelfHdcSetupGuard.ensure(this.bindings.uiContext(), this.bindings.filesDir(), PHONE_AGENT_RUN_MODE, false)) {
      throw new Error('PHONE_HDC_SETUP_REQUIRED: 请在“我的 > 手机 HDC”设置 IP 和无线调试连接端口后重新下发任务');
    }
    if (this.activeSession !== null || this.activeRunner !== null) {
      throw new Error('PHONE_HDC_BUSY: 已有 Agent 正在执行或收尾');
    }
    let runner: AgentLoopRunner | null = null;
    let previousRunId = SelfHdcTestRunner.shared().snapshot().runId;
    let session = new PhoneHdcRunSession(this.bindings.context(), PHONE_AGENT_RUN_MODE,
      async (): Promise<void> => { if (runner !== null) { await runner.requestCancellation(); } });
    runner = this.createAgentLoopRunner(session);
    let phoneRunner = runner;
    this.activeSession = session;
    this.activeRunner = phoneRunner;
    try {
      await session.run<void>('云端 Agent：' + task,
        async (bridge: PhoneHdcWorkflowBridge): Promise<void> => {
          phoneRunner.useDeviceBridgeForPhone(bridge);
          phoneRunner.useMaxSteps(maxSteps);
          await phoneRunner.runCloudTask(task, returnOnSuccess);
        }, async (): Promise<void> => {
          this.requireCloudAgentConfig();
        }, returnOnSuccess);
      let summary = phoneRunner.lastRunSummary();
      this.recordAudit(this.auditRunId(previousRunId), source, task, 'success', '', summary, returnOnSuccess);
      return summary;
    } catch (e) {
      let message = (e as Error).message;
      this.recordAudit(this.auditRunId(previousRunId), source, task,
        message.indexOf('PHONE_HDC_CANCELLED') >= 0 ? 'cancelled' : 'failed', message,
        phoneRunner.lastRunSummary(), true);
      throw e as Error;
    } finally {
      if (this.activeSession === session) { this.activeSession = null; }
      if (this.activeRunner === phoneRunner) { this.activeRunner = null; }
    }
  }

  // 会话真正开始后才有新的 runId；在连接之前就失败时另起标识，避免覆盖上一次运行的审计文件。
  private auditRunId(previousRunId: string): string {
    let runId = SelfHdcTestRunner.shared().snapshot().runId;
    return runId === previousRunId ? 'not-started-' + Date.now().toString() : runId;
  }

  // 审计写入失败不影响任务结果（同 Agent 审计的旁路原则）。
  private recordAudit(runId: string, source: string, task: string, outcome: string, error: string,
    summary: AgentRunSummary, returnedToApp: boolean): void {
    try {
      let record: PhoneAgentAuditRecord = {
        schemaVersion: PHONE_AGENT_AUDIT_SCHEMA_VERSION,
        runId: runId,
        source: source,
        finishedAt: new Date().toISOString(),
        task: task,
        outcome: outcome,
        error: error,
        targetApp: summary.targetApp,
        packageName: summary.packageName,
        actions: summary.actions.slice(0, 100),
        returnedToApp: returnedToApp
      };
      let dir = this.bindings.filesDir() + '/self_hdc/audit';
      selfHdcEnsureDirectory(dir);
      selfHdcWriteAtomicText(dir + '/' + record.runId + '.json', stringifyJsonCompat(record as Object, 2));
    } catch (e) {
      AppLogger.warnCause('PhoneAgent', 'audit write failed', e as Error);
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
