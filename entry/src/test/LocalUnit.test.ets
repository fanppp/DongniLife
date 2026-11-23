import { describe, beforeAll, beforeEach, afterEach, afterAll, it, expect } from '@ohos/hypium';
import { agentRouteTargetForDomain } from '../main/ets/services/agent/AgentRouteIntent';
import { DataSyncOperationCoordinator } from '../main/ets/services/data/DataSyncOperationCoordinator';
import { DataSyncProgressProjector } from '../main/ets/services/data/DataSyncProgressProjector';
import { DataSyncOutcomePolicy } from '../main/ets/services/data/DataSyncOutcomePolicy';
import { DataSyncRetryPolicy } from '../main/ets/services/data/DataSyncRetryPolicy';
import { appLogOperation, appOperationAlerts, appOperationMetrics } from '../main/ets/utils/AppLogger';
import { MainDataManagerService } from '../main/ets/services/data/MainDataManagerService';
import { MainHomeViewModel } from '../main/ets/services/home/MainHomeViewModel';
import { MainDataSyncViewModel } from '../main/ets/services/home/MainDataSyncViewModel';
import { ChatToolRegistry } from '../main/ets/utils/ChatToolRegistry';
import { withTimeout } from '../main/ets/agent-core/orchestration/Timeout';
import { DataSyncLifecycleService, DataSyncLifecycleCallbacks } from '../main/ets/services/data/DataSyncLifecycleService';
import { DataSyncCommandService } from '../main/ets/services/data/DataSyncCommandService';
import { DataSyncStartupOutcomePolicy } from '../main/ets/services/data/DataSyncStartupOutcomePolicy';
import { DataManagerProgress } from '../main/ets/datamanager/DataManagerTypes';
import { nextVoiceInputStartGeneration, voiceInputStopGeneration, voiceInputStartCanProceed } from '../main/ets/pages/chat/ChatVoiceOrchestrator';
import { AvatarConfigPort } from '../main/ets/services/avatar/MainAvatarService';
import { AvatarProviderConfig } from '../main/ets/datamanager/avatar/AvatarTypes';
import { DataSyncConfigPort } from '../main/ets/services/data/DataSyncCommandService';

class AsyncFakePort {
  cancelled: boolean = false;
  async execute(mode: string): Promise<string> {
    if (mode === 'timeout') {
      return await new Promise<string>((_resolve): void => {});
    }
    if (this.cancelled || mode === 'cancel') throw new Error('cancelled');
    if (mode === 'failure') throw new Error('failure');
    return 'ok';
  }
  cancel(): void { this.cancelled = true; }
}

export default function localUnitTest() {
  describe('localUnitTest', () => {
    // Defines a test suite. Two parameters are supported: test suite name and test suite function.
    beforeAll(() => {
      // Presets an action, which is performed only once before all test cases of the test suite start.
      // This API supports only one parameter: preset action function.
    });
    beforeEach(() => {
      // Presets an action, which is performed before each unit test case starts.
      // The number of execution times is the same as the number of test cases defined by **it**.
      // This API supports only one parameter: preset action function.
    });
    afterEach(() => {
      // Presets a clear action, which is performed after each unit test case ends.
      // The number of execution times is the same as the number of test cases defined by **it**.
      // This API supports only one parameter: clear action function.
    });
    afterAll(() => {
      // Presets a clear action, which is performed after all test cases of the test suite end.
      // This API supports only one parameter: clear action function.
    });
    it('assertContain', 0, () => {
      // Defines a test case. This API supports three parameters: test case name, filter parameter, and test case function.
      let a = 'abc';
      let b = 'b';
      // Defines a variety of assertion methods, which are used to declare expected boolean conditions.
      expect(a).assertContain(b);
      expect(a).assertEqual(a);
    });

    it('agentRouteTargetForDomain strips marker and maps domains', 0, () => {
      expect(agentRouteTargetForDomain('行程#123')).assertEqual('travel');
      expect(agentRouteTargetForDomain('health#456')).assertEqual('health');
      expect(agentRouteTargetForDomain('custom#789')).assertEqual('custom');
    });

    it('data sync coordinator gates concurrent operations', 0, () => {
      let coordinator = new DataSyncOperationCoordinator();
      let first = coordinator.begin('mail');
      expect(first === 1).assertEqual(true);
      expect(coordinator.currentKind()).assertEqual('mail');
      expect(coordinator.currentOperationId()).assertEqual('mail-1');
      expect(coordinator.begin('calendar') === null).assertEqual(true);
      coordinator.end();
      expect(coordinator.currentOperationId()).assertEqual('');
      let second = coordinator.begin('startup');
      expect(second === 2).assertEqual(true);
      expect(coordinator.currentKind()).assertEqual('startup');
    });

    it('voice generations reject late callbacks after stop and allow only the newest start', 0, () => {
      let first = nextVoiceInputStartGeneration(0);
      let second = nextVoiceInputStartGeneration(first);
      expect(first).assertEqual(1);
      expect(second).assertEqual(2);
      let stopped = voiceInputStopGeneration(second, 0);
      expect(voiceInputStartCanProceed(first, second, stopped)).assertFalse();
      expect(voiceInputStartCanProceed(second, second, stopped)).assertFalse();
      expect(voiceInputStartCanProceed(3, 3, stopped)).assertTrue();
    });

    it('configuration ports are replaceable fake boundaries', 0, () => {
      let retryPolicy = new DataSyncRetryPolicy();
      let syncPort = new DataSyncConfigPort((): DataSyncRetryPolicy => retryPolicy);
      expect(syncPort.readRetryPolicy()).assertEqual(retryPolicy);
      let avatarConfig: AvatarProviderConfig = {
        imageBaseUrl: 'https://example.invalid', apiKey: 'fake', textToImageModel: 'model',
        imageToImageModel: 'model', size: '1024x1024', responseFormat: 'url',
        outputFormat: 'png', sequentialImageGeneration: 'disabled', stream: false, watermark: false,
        timeoutMs: 1000
      };
      let avatarPort = new AvatarConfigPort(() => avatarConfig);
      expect(avatarPort.read().imageBaseUrl).assertEqual('https://example.invalid');
    });

    it('operation logging records metrics and failure alerts', 0, () => {
      let operationId = 'test-operation-metrics';
      appLogOperation('Test.Operation', operationId, 'completed');
      appLogOperation('Test.Operation', operationId, 'failed');
      expect(appOperationMetrics().count(operationId, 'completed')).assertEqual(1);
      expect(appOperationMetrics().count(operationId, 'failed')).assertEqual(1);
      expect(appOperationAlerts().list().indexOf(operationId + ':failed') >= 0).assertTrue();
    });

    it('data manager service keeps readiness isolated when initialization has no path', 0, () => {
      let service = new MainDataManagerService();
      service.initialize('', new ChatToolRegistry());
      expect(service.isReady()).assertFalse();
      expect(service.hasDataToSync()).assertFalse();
    });

    it('home view model does not project an unready data manager', 0, () => {
      let dataManager = new MainDataManagerService();
      let viewModel = new MainHomeViewModel(dataManager);
      expect(viewModel.load() === null).assertTrue();
    });

    it('data sync view model projects startup progress deterministically', 0, () => {
      let viewModel = new MainDataSyncViewModel();
      let projection = viewModel.startup({ source: 'mail', completed: 1, total: 2, finished: false }, '邮件');
      expect(projection.percent).assertEqual(50);
      expect(projection.message).assertEqual('正在准备邮件更新');
      expect(projection.totalItems).assertEqual(0);
    });

    it('async fake port covers success failure cancellation and timeout', 0, async () => {
      let port = new AsyncFakePort();
      expect(await port.execute('success')).assertEqual('ok');
      let failed = false;
      try { await port.execute('failure'); } catch (_error) { failed = true; }
      expect(failed).assertTrue();
      port.cancel();
      let cancelled = false;
      try { await port.execute('cancel'); } catch (_error) { cancelled = true; }
      expect(cancelled).assertTrue();
      let timedOut = false;
      try { await withTimeout((): Promise<string> => port.execute('timeout'), 1, 'fake timeout'); }
      catch (_error) { timedOut = true; }
      expect(timedOut).assertTrue();
    });

    it('data sync lifecycle initializes and cleans up through callbacks', 0, () => {
      let lifecycle = new DataSyncLifecycleService();
      let events: string[] = [];
      let callbacks: DataSyncLifecycleCallbacks = {
        clearActivities: (): void => { events.push('clear'); },
        stopProgressTimer: (): void => { events.push('stop'); },
        startProgressTimer: (): void => { events.push('start'); },
        refreshActivities: (): void => { events.push('refresh'); },
        setRunning: (running: boolean): void => { events.push(running ? 'running' : 'idle'); },
        setStartupRunning: (running: boolean): void => { events.push(running ? 'startup' : 'no-startup'); },
        resetProgress: (title: string, message: string): void => { events.push(title + ':' + message); }
      };
      let epoch = lifecycle.begin('startup', '每日自动更新', '准备中', callbacks);
      expect(epoch === 1).assertEqual(true);
      expect(lifecycle.begin('mail', '邮件', '', callbacks) === null).assertEqual(true);
      lifecycle.end(callbacks);
      expect(events.join('|')).assertEqual('clear|stop|startup|running|每日自动更新:准备中|start|refresh|stop|no-startup|idle');
    });

    it('data sync command routes every operation kind', 0, async () => {
      let service = new DataSyncCommandService();
      let calls: string[] = [];
      await service.retry('mail', { mail: async (): Promise<void> => { calls.push('mail'); },
        calendar: async (): Promise<void> => { calls.push('calendar'); },
        startup: async (): Promise<void> => { calls.push('startup'); },
        refresh: async (plan): Promise<void> => { calls.push(plan.mode + ':' + String(plan.readCalendar)); } });
      await service.retry('calendar', { mail: async (): Promise<void> => { calls.push('mail'); },
        calendar: async (): Promise<void> => { calls.push('calendar'); },
        startup: async (): Promise<void> => { calls.push('startup'); },
        refresh: async (plan): Promise<void> => { calls.push(plan.mode + ':' + String(plan.readCalendar)); } });
      await service.retry('startup-retry', { mail: async (): Promise<void> => { calls.push('mail'); },
        calendar: async (): Promise<void> => { calls.push('calendar'); },
        startup: async (): Promise<void> => { calls.push('startup'); },
        refresh: async (plan): Promise<void> => { calls.push(plan.mode + ':' + String(plan.readCalendar)); } });
      await service.retry('collection', { mail: async (): Promise<void> => { calls.push('mail'); },
        calendar: async (): Promise<void> => { calls.push('calendar'); },
        startup: async (): Promise<void> => { calls.push('startup'); },
        refresh: async (plan): Promise<void> => { calls.push(plan.mode + ':' + String(plan.collectionOnly)); } });
      expect(calls.join('|')).assertEqual('mail|calendar|startup|collection:true');
    });

    it('startup outcome policy projects retry and failure states', 0, () => {
      let policy = new DataSyncStartupOutcomePolicy();
      let success = policy.project({ updated: ['mail'], failed: [] }, false, true);
      expect(success.stage).assertEqual('已自动更新');
      expect(success.percent).assertEqual(100);
      let failed = policy.project({ updated: ['mail'], failed: ['calendar'] }, true, true);
      expect(failed.failed).assertEqual(true);
      expect(failed.stage).assertEqual('部分来源未完成');
      expect(failed.message.indexOf('日历') >= 0).assertEqual(true);
    });

    it('data sync progress projector maps and clamps ranges', 0, () => {
      let projector = new DataSyncProgressProjector();
      let progress: DataManagerProgress = { stage: 'mail', message: 'reading', percent: 80, current: 4, total: 5 };
      let snapshot = projector.project(progress, 25, 50, 'mail-7');
      expect(snapshot.operationId).assertEqual('mail-7');
      expect(snapshot.percent === 65).assertEqual(true);
      expect(snapshot.current === 4 && snapshot.total === 5).assertEqual(true);
      expect(projector.project({ stage: '', message: '', percent: 200, current: 0, total: 0 }).percent === 100).assertEqual(true);
    });

    it('data sync outcome policy joins source failures', 0, () => {
      let policy = new DataSyncOutcomePolicy();
      expect(policy.sourceError('calendar failed', 'mail failed')).assertEqual('日历：calendar failed；邮件：mail failed');
      expect(policy.sourceError('', '')).assertEqual('');
      expect(policy.hasErrors(policy.sourceError('calendar failed', ''))).assertEqual(true);
    });

    it('data sync retry policy maps operation kinds', 0, () => {
      let policy = new DataSyncRetryPolicy();
      expect(policy.plan('mail').readCalendar).assertEqual(false);
      expect(policy.plan('calendar').readCalendar).assertEqual(true);
      expect(policy.plan('collection').collectionOnly).assertEqual(true);
      expect(policy.plan('manual').collectionOnly).assertEqual(false);
    });
  });
}
