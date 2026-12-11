import { WorkflowCancellation } from '../../utils/WorkflowCancellation';
import { WorkflowTask } from '../../utils/WorkflowTypes';
import { WorkflowRunner } from '../../utils/WorkflowRunner';
import { WorkflowStorage } from '../../utils/WorkflowStorage';
import { AgentExecutionController } from '../../utils/AgentExecutionController';
import { CloudModelClient, CloudModelConfig } from '../../utils/CloudModelClient';
import { PhoneHdcWorkflowBridge } from '../../utils/selfhdc/PhoneHdcWorkflowBridge';
import { SelfHdcTaskSettings } from '../../utils/selfhdc/SelfHdcTaskSettings';
import { SelfHdcTestRunner } from '../../utils/selfhdc/SelfHdcTestRunner';
import { AppLogger } from '../../utils/AppLogger';
import { readChatCloudConfig } from '../../utils/ChatCloudConfig';
import { cloudPlannerApiKey, cloudDeciderApiKey } from '../../ports/model/CloudModelConfig';
import { MobileCapabilityBindings } from './MobileCapabilityBindings';
import { AgentStepNotice } from '../../utils/AgentStepNotice';
import { TaskExecutionContext } from '../../agent-core/task/TaskManager';
import { reportEngineStep } from './MobileSteps';

// GUI 采集工作流引擎（参考上游 Index.runPhoneWorkflowTask 与 WorkflowRunner）：
// 只负责解释工作流并在手机上执行，把结局写回任务的最近运行状态。
// 时限、取消、设备互斥和任务级审计由 Harness 的 TaskManager 负责。
export class PhoneWorkflowEngine {
  private readonly bindings: MobileCapabilityBindings;
  private readonly cloudClient: CloudModelClient;
  private activeBridge: PhoneHdcWorkflowBridge | null = null;
  private activeCancellation: WorkflowCancellation | null = null;
  private held: boolean = false;

  constructor(bindings: MobileCapabilityBindings, cloudClient: CloudModelClient) {
    this.bindings = bindings;
    this.cloudClient = cloudClient;
  }

  // 引擎的取消入口：由 Harness 的取消令牌触发。断开手机连接、取消未完成的云端请求，并唤醒暂停中的流程完成收尾。
  cancelActive(): boolean {
    let bridge = this.activeBridge;
    if (bridge === null) {
      return false;
    }
    if (bridge.hasExpired()) {
      bridge.cancel();
      this.cloudClient.cancelActiveRequests();
      return true;
    }
    this.activeCancellation?.cancel();
    return true;
  }

  // Harness 的暂停作用在设备桥接层：暂停期间不截图、不执行任何设备动作。
  // 桥接层在任务开始后才创建，这里先记住暂停状态，桥接层一出现就生效。
  setHeld(held: boolean): void {
    this.held = held;
    if (this.activeBridge !== null) {
      if (held) { this.activeBridge.hold(); } else { this.activeBridge.release(); }
    }
  }

  // “继续”之前的准备：重新申请系统后台运行额度，并把工作流最近操作的应用切回前台。
  // 此时暂停闸门还没有放开，所以工作流不会在懂你 Life 的界面上截图或操作。
  async prepareResume(): Promise<void> {
    let bridge = this.activeBridge;
    if (bridge === null) { return; }
    bridge.renewBackgroundBudget();
    await bridge.relaunchTarget();
  }

  private requireCloudConfig(): void {
    let config = readChatCloudConfig();
    let ready = config.plannerBaseUrl.trim().length > 0 && config.deciderBaseUrl.trim().length > 0 &&
      cloudPlannerApiKey(config).trim().length > 0 && cloudDeciderApiKey(config).trim().length > 0;
    if (!ready) {
      throw new Error('Planner / Decider 云端模型配置不完整');
    }
  }

  /**
   * 执行一个采集任务。失败和取消都会被记录为任务的运行结局，不会向外抛错。
   * 调用方必须订阅 Harness 的取消令牌并调用 cancelActive()。
   */
  async run(context: TaskExecutionContext, task: WorkflowTask, cancellation: WorkflowCancellation): Promise<void> {
    cancellation.throwIfCancelled();
    if (!this.bindings.ensureLogin()) { return; }
    cancellation.throwIfCancelled();
    let filesDir = this.bindings.filesDir();
    let hub = SelfHdcTestRunner.shared();
    let bridge: PhoneHdcWorkflowBridge | null = null;
    let ownsLog = false;
    let outcome = 'failed';
    let message = '';
    try {
      if (AgentExecutionController.isExecutionActive() || hub.snapshot().running) {
        throw new Error('已有手机测试或 GUI 任务正在执行');
      }
      let settings = new SelfHdcTaskSettings();
      let settingsError = '';
      try { settings = await SelfHdcTaskSettings.refreshLocalIp(filesDir, 'phone-workflow'); }
      catch (e) { settingsError = (e as Error).message; }
      cancellation.throwIfCancelled();
      if (AgentExecutionController.isExecutionActive() || hub.snapshot().running) {
        throw new Error('已有手机测试或 GUI 任务正在执行');
      }
      hub.beginExternal(filesDir, task.title, settings.ip + ':' + settings.port, (): void => {
        cancellation.cancel();
      });
      ownsLog = true;
      hub.recordExternal('TRIGGER source=' +
        (AppStorage.get<boolean>('collectionReminderActiveBatch') === true ? 'daily-collection-reminder' : 'manual'));
      if (settingsError) { throw new Error('PHONE_HDC_SETTINGS: ' + settingsError); }
      hub.recordExternal('CONNECTION ipMode=' + (settings.autoIp ? 'auto-wifi' : 'manual') + ' ip=' + settings.ip +
        ' portSource=manual；连接设置位于 我的 → 手机 HDC');
      hub.recordExternal('IP_STATUS ' + (AppStorage.get<string>('selfHdcIpStatus') || '未读取检测状态'));
      this.requireCloudConfig();
      bridge = new PhoneHdcWorkflowBridge(this.bindings.context(), settings,
        (event: string): void => { hub.recordExternal(event); },
        (): void => { AgentExecutionController.requestCancellation(); });
      this.activeBridge = bridge;
      if (this.held) { bridge.hold(); }
      AgentExecutionController.beginExecution('手机 GUI 任务连接中：' + task.title);
      cancellation.throwIfCancelled();
      this.activeCancellation = cancellation;
      cancellation.setHandler((): void => {
        if (this.activeCancellation !== cancellation) { return; }
        this.activeBridge?.cancel();
        this.cloudClient.cancelActiveRequests();
        AgentExecutionController.resumeExecution();
        AgentExecutionController.updateFloatText('正在停止任务，后续任务不再下发…');
      });
      await bridge.open();
      cancellation.throwIfCancelled();
      let runner = new WorkflowRunner(filesDir, this.cloudClient, (): CloudModelConfig => readChatCloudConfig(), '',
        (event: string): void => { hub.recordExternal(event); });
      runner.useDeviceBridgeForPhone(bridge);
      runner.useCancellation(cancellation);
      runner.useStepListener((step: AgentStepNotice): void => { reportEngineStep(context, step); });
      let result = await runner.runTask(task);
      outcome = bridge.hasExpired() ? 'failed' : result.status;
      message = bridge.hasExpired() ? 'PHONE_HDC_BACKGROUND_EXPIRED: 系统后台额度到期' : result.message;
      if (result.dailyLogPath) { message += '，daily-log 已生成'; }
      hub.recordExternal('WORKFLOW_SUMMARY runDir=' + result.runDir + ' returnedToApp=' + result.returnedToApp);
    } catch (e) {
      outcome = bridge?.hasExpired() ? 'failed' :
        (cancellation.isCancelled() || (bridge !== null && AgentExecutionController.isCancelRequested()) ?
          'cancelled' : 'failed');
      message = (e as Error).message;
      if (ownsLog) {
        hub.recordExternal((outcome === 'cancelled' ? 'WORKFLOW_CANCELLED' : 'WORKFLOW_FAILED') + ' error=' + message);
      } else {
        this.bindings.log('手机 Workflow 无法启动：' + message);
      }
    } finally {
      if (bridge) {
        if (outcome !== 'success') { this.cloudClient.cancelActiveRequests(); }
        try { await bridge.returnHost(); }
        catch (e) {
          hub.recordExternal('RETURN_APP_FAILED error=' + (e as Error).message + '；请手动切回 App');
          AppLogger.warnCause('PhoneWorkflow', 'return to app failed', e as Error);
        }
        bridge.close();
      }
      if (cancellation.isCancelled() && !bridge?.hasExpired()) {
        outcome = 'cancelled';
        message = '用户取消 workflow，后续任务不再下发';
      }
      this.activeBridge = null;
      if (this.activeCancellation === cancellation) {
        cancellation.setHandler(null);
        this.activeCancellation = null;
      }
      try {
        if (message.length > 0) { WorkflowStorage.updateTaskRun(filesDir, task.id, outcome, message); }
      } finally {
        if (ownsLog) {
          AgentExecutionController.finishExecution('手机 Workflow ' + outcome);
          hub.finishExternal(outcome, message);
        }
      }
    }
  }
}
