import { describe, beforeAll, beforeEach, afterEach, afterAll, it, expect } from '@ohos/hypium';
import { agentRouteTargetForDomain } from '../main/ets/services/agent/AgentRouteIntent';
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
import { DataManagerProgress, IndexedEvent, QueryOptions } from '../main/ets/datamanager/DataManagerTypes';
import { nextVoiceInputStartGeneration, voiceInputStopGeneration, voiceInputStartCanProceed } from '../main/ets/pages/chat/ChatVoiceOrchestrator';
import { MainAvatarService } from '../main/ets/services/avatar/MainAvatarService';
import { AvatarConfigPort } from '../main/ets/ports/data/AvatarConfigPort';
import { AvatarGenerateRequest, AvatarGenerationMode, AvatarHomeViewModel, AvatarProviderConfig,
  createEmptyAvatarHomeViewModel } from '../main/ets/datamanager/avatar/AvatarTypes';
import { AvatarDataPort } from '../main/ets/ports/data/AvatarDataPort';
import { DataSyncConfigPort } from '../main/ets/services/data/DataSyncCommandService';
import { ManagedOperation, ManagedResource, ManagedResourceRegistry } from '../main/ets/agent-core/runtime/OperationLifecycle';
import { HomeDataProjection, HomeDataQueryPort } from '../main/ets/ports/data/HomeDataQueryPort';
import { HomeDataQueryAdapter } from '../main/ets/adapters/data/HomeDataQueryAdapter';
import { DataManagerFacade, createEmptyCollectionViewModels, createEmptyHomeProfileViewModel } from '../main/ets/datamanager/DataManagerFacade';
import { HomePlannerMessage, HomePlannerPort } from '../main/ets/ports/model/HomePlannerPort';
import { HomeTaskSuggestionUseCase } from '../main/ets/usecases/home/HomeTaskSuggestionUseCase';
import { HomeComfortConcernUseCase } from '../main/ets/usecases/home/HomeComfortConcernUseCase';
import { HomeComfortChatUseCase } from '../main/ets/usecases/home/HomeComfortChatUseCase';
import { HomeComfortConcern, HomeComfortChatMessage } from '../main/ets/usecases/home/HomeEmotionalSupport';
import { parseFlexibleMealTime, inferMealCategory } from '../main/ets/domain/health/MealTime';
import { canonicalMealTime } from '../main/ets/domain/health/MealPolicies';
import { parseChatActionCards } from '../main/ets/domain/chat/ChatActionCard';
import { MealRecordStore, MealRecordDocument, MealRecordPersistence } from '../main/ets/services/health/MealRecordStore';
import { MealRecord } from '../main/ets/domain/health/MealModels';

class MemoryMealPersistence implements MealRecordPersistence {
  document: MealRecordDocument = { records: [], deletedSourceKeys: [] };
  load(): MealRecordDocument { return JSON.parse(JSON.stringify(this.document)) as MealRecordDocument; }
  save(document: MealRecordDocument): void { this.document = JSON.parse(JSON.stringify(document)) as MealRecordDocument; }
}

function mealRecord(id: string, sourceKey: string, eatenAt: string, name: string): MealRecord {
  return { id, category: 'breakfast', eatenAt,
    foods: [{ name, portion: '1份', nutritionSource: 'user' }],
    attachments: [], source: 'chat', sourceKey, createdAt: eatenAt, updatedAt: eatenAt };
}

class FakeHomePlanner implements HomePlannerPort {
  prompt: string = '';
  fail: boolean = false;
  async completePrompt(prompt: string): Promise<string> {
    this.prompt = prompt;
    if (this.fail) throw new Error('planner failed');
    return '{"suggestions":[' +
      '{"title":"学习","task":"搜索绘画教程","category":"learning"},' +
      '{"title":"新闻","task":"搜索科技新闻","category":"news"},' +
      '{"title":"生活","task":"查看天气预报","category":"life"}]}';
  }
  async completeMessages(_messages: HomePlannerMessage[]): Promise<string> {
    if (this.fail) throw new Error('planner failed');
    return '<think>hidden</think>reply';
  }
}

class FakeAvatarData extends AvatarDataPort {
  savedImage: string = '';
  recoverCancelledGeneration(): boolean { return true; }
  async saveReferencePhoto(sourceImage: string): Promise<AvatarHomeViewModel> {
    this.savedImage = sourceImage;
    return createEmptyAvatarHomeViewModel();
  }
  buildRequest(_mode: AvatarGenerationMode, _providerSourceImage: string, _generatedAt: string,
    _sourceImage: string): AvatarGenerateRequest {
    throw new Error('fake request failure');
  }
  async generate(_config: AvatarProviderConfig, _request: AvatarGenerateRequest): Promise<AvatarHomeViewModel> {
    throw new Error('unexpected generation');
  }
}

class FakeHomeDataQuery implements HomeDataQueryPort {
  calls: number = 0;
  loadHomeProjection(): HomeDataProjection | null {
    this.calls++;
    return { home: createEmptyHomeProfileViewModel(), collections: createEmptyCollectionViewModels(),
      avatarVersions: [] };
  }
  loadHomeProfile() { return createEmptyHomeProfileViewModel(); }
  setRecommendationCompleted(_id: string, _completed: boolean) { return createEmptyHomeProfileViewModel(); }
  queryEvents(_options: QueryOptions): IndexedEvent[] | null { return []; }
}

class TestManagedResource implements ManagedResource {
  private name: string;
  private closed: string[];
  private fail: boolean;
  constructor(name: string, closed: string[], fail: boolean = false) {
    this.name = name;
    this.closed = closed;
    this.fail = fail;
  }
  async close(): Promise<void> {
    this.closed.push(this.name);
    if (this.fail) throw new Error('close failed');
  }
}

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
    it('operation has one terminal transition and rejects late completion', 0, async () => {
      let operation = new ManagedOperation('op-1', 'trace-1');
      let closed: string[] = [];
      operation.resources.register('network', new TestManagedResource('network', closed));
      expect(operation.start()).assertTrue();
      let aborting = operation.abort();
      expect(await operation.finishSuccess(undefined)).assertFalse();
      expect(await aborting).assertTrue();
      expect(await operation.abort()).assertFalse();
      expect(operation.state).assertEqual('cancelled');
      expect(operation.resources.activeCount()).assertEqual(0);
      expect(closed.length).assertEqual(1);
    });

    it('resource cleanup is ordered, idempotent and continues after failure', 0, async () => {
      let registry = new ManagedResourceRegistry();
      let closed: string[] = [];
      registry.register('timer', new TestManagedResource('timer', closed));
      registry.register('network', new TestManagedResource('network', closed, true));
      registry.register('child', new TestManagedResource('child', closed));
      let first = registry.closeAll();
      let second = registry.closeAll();
      let report = await first;
      await second;
      expect(closed.join(',')).assertEqual('child,network,timer');
      expect(report.failures).assertEqual(1);
      expect(registry.activeCount()).assertEqual(1);
    });

    it('operation cannot report success when resource cleanup fails', 0, async () => {
      let operation = new ManagedOperation('op-2', 'trace-2');
      operation.resources.register('stream', new TestManagedResource('stream', [], true));
      operation.start();
      expect(await operation.finishSuccess(undefined)).assertTrue();
      expect(operation.state).assertEqual('failed');
    });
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

    it('data sync lifecycle gates concurrent operations', 0, async () => {
      let coordinator = new DataSyncLifecycleService();
      let callbacks: DataSyncLifecycleCallbacks = {
        clearActivities: (): void => {}, stopProgressTimer: (): void => {}, startProgressTimer: (): void => {},
        refreshActivities: (): void => {}, setRunning: (_running: boolean): void => {},
        setStartupRunning: (_running: boolean): void => {}, resetProgress: (_title: string, _message: string): void => {}
      };
      let first: number | null = coordinator.begin('mail', '', '', callbacks);
      expect(first === 1).assertEqual(true);
      expect(coordinator.currentKind()).assertEqual('mail');
      expect(coordinator.currentOperationId()).assertEqual('mail-1');
      expect(coordinator.begin('calendar', '', '', callbacks) === null).assertEqual(true);
      coordinator.end(1, callbacks);
      expect(await coordinator.settlePrevious()).assertTrue();
      expect(coordinator.currentOperationId()).assertEqual('');
      let second: number | null = coordinator.begin('startup', '', '', callbacks);
      expect(second === 2).assertEqual(true);
      expect(coordinator.currentKind()).assertEqual('startup');
      coordinator.end(2, callbacks);
      await coordinator.settlePrevious();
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
      let avatarPort: AvatarConfigPort = { read: (): AvatarProviderConfig => avatarConfig,
        onOperationEvent: (_id: string, _status: string): void => {} };
      expect(avatarPort.read().imageBaseUrl).assertEqual('https://example.invalid');
    });

    it('avatar service delegates to a fake data port and reports failures', 0, async () => {
      let data = new FakeAvatarData();
      let service = new MainAvatarService(data);
      await service.saveReferencePhoto('reference');
      expect(data.savedImage).assertEqual('reference');
      let events: string[] = [];
      let port: AvatarConfigPort = { read: (): AvatarProviderConfig => {
        return { imageBaseUrl: '', apiKey: '', textToImageModel: '', imageToImageModel: '', size: '',
          responseFormat: '', outputFormat: '', sequentialImageGeneration: '', stream: false, watermark: false,
          timeoutMs: 1000 };
      }, onOperationEvent: (_id: string, status: string): void => { events.push(status); } };
      let failed = false;
      try { await service.generateFromPort('text_to_image', '', '', port); }
      catch (_error) { failed = true; }
      expect(failed).assertTrue();
      expect(events.join(',')).assertEqual('started,failed');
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
      let service = new MainDataManagerService((_filesDir: string): DataManagerFacade => { throw new Error('unexpected initialization'); });
      service.initialize('', new ChatToolRegistry());
      expect(service.isReady()).assertFalse();
      expect(service.hasDataToSync()).assertFalse();
    });

    it('home view model does not project an unready data manager', 0, () => {
      let dataManager = new MainDataManagerService((_filesDir: string): DataManagerFacade => { throw new Error('unexpected initialization'); });
      let viewModel = new MainHomeViewModel(new HomeDataQueryAdapter(dataManager));
      expect(viewModel.load() === null).assertTrue();
    });

    it('home view model reads its projection through an injectable port', 0, () => {
      let fake = new FakeHomeDataQuery();
      let viewModel = new MainHomeViewModel(fake);
      let projection = viewModel.load();
      expect(projection !== null).assertTrue();
      expect(fake.calls).assertEqual(1);
    });

    it('home task suggestions use the injected planner and preserve failures', 0, async () => {
      let planner = new FakeHomePlanner();
      let useCase = new HomeTaskSuggestionUseCase(planner);
      let batches = 0;
      let nextBatch = (): string => { batches++; return 'test-' + batches.toString(); };
      let result = await useCase.generate([], [], [], '2026-01-01', nextBatch);
      expect(result.length).assertEqual(3);
      expect(result[0].id).assertEqual('guess-test-1-0');
      expect(planner.prompt.length > 0).assertTrue();
      planner.fail = true;
      let failed = false;
      try { await useCase.generate([], [], result, '2026-01-01', nextBatch); }
      catch (_error) { failed = true; }
      expect(failed).assertTrue();
      expect(batches).assertEqual(1);
    });

    it('home comfort concern generation propagates planner failure without advancing batch', 0, async () => {
      let planner = new FakeHomePlanner();
      planner.fail = true;
      let useCase = new HomeComfortConcernUseCase(planner);
      let batches = 0;
      let failed = false;
      try {
        await useCase.generate([], '2026-01-01', (): string => { batches++; return 'test'; });
      } catch (_error) { failed = true; }
      expect(failed).assertTrue();
      expect(planner.prompt.length > 0).assertTrue();
      expect(batches).assertEqual(0);
    });

    it('home comfort chat validates input and parses the planner reply', 0, async () => {
      let planner = new FakeHomePlanner();
      let useCase = new HomeComfortChatUseCase(planner);
      let concern: HomeComfortConcern = { id: 'concern', title: 'title', summary: 'summary', opening: '',
        category: 'life', evidence: [] };
      let emptyFailed = false;
      try { await useCase.send(concern, [], [], '2026-01-01'); } catch (_error) { emptyFailed = true; }
      expect(emptyFailed).assertTrue();
      let history: HomeComfortChatMessage[] = [{ id: 'message', role: 'user', content: 'hello', createdAt: 1 }];
      let result = await useCase.send(concern, history, [], '2026-01-01');
      expect(result.reply).assertEqual('reply');
      expect(result.contextMessageCount).assertEqual(2);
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
      if (epoch !== null) lifecycle.end(epoch, callbacks);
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

    it('flexible meal time accepts common model/user formats', 0, () => {
      let now = new Date(2026, 10, 27, 15, 40, 0);
      let iso = parseFlexibleMealTime('2026-11-27 12:30', now);
      expect(iso !== null).assertEqual(true);
      expect(new Date(iso as string).getHours()).assertEqual(12);
      expect(new Date(iso as string).getDate()).assertEqual(27);
      let today = parseFlexibleMealTime('今天 12:30', now);
      expect(today !== null).assertEqual(true);
      expect(new Date(today as string).getDate()).assertEqual(27);
      let yesterday = parseFlexibleMealTime('昨天 18:00', now);
      expect(new Date(yesterday as string).getDate()).assertEqual(26);
      let timeOnly = parseFlexibleMealTime('下午3:20', now);
      expect(new Date(timeOnly as string).getHours()).assertEqual(15);
      let exif = parseFlexibleMealTime('2026:11:27 12:30:05', now);
      expect(new Date(exif as string).getHours()).assertEqual(12);
      let chinese = parseFlexibleMealTime('2026年11月27日 8:05', now);
      expect(new Date(chinese as string).getHours()).assertEqual(8);
      let dateOnly = parseFlexibleMealTime('2026-11-26', now);
      expect(new Date(dateOnly as string).getDate()).assertEqual(26);
      expect(parseFlexibleMealTime('随便什么时候', now)).assertEqual(null);
      expect(parseFlexibleMealTime('2026-13-40T99:99', now)).assertEqual(null);
      // canonicalMealTime 不再把合理表述打成「时间无效」
      expect(canonicalMealTime('今天 12:30') !== '').assertEqual(true);
      let threw = false;
      try { canonicalMealTime(' nonsense '); } catch (_) { threw = true; }
      expect(threw).assertEqual(true);
    });

    it('meal category inferred from hour', 0, () => {
      expect(inferMealCategory(new Date(2026, 10, 27, 7, 30).toISOString())).assertEqual('breakfast');
      expect(inferMealCategory(new Date(2026, 10, 27, 12, 0).toISOString())).assertEqual('lunch');
      expect(inferMealCategory(new Date(2026, 10, 27, 18, 30).toISOString())).assertEqual('dinner');
      expect(inferMealCategory(new Date(2026, 10, 27, 23, 0).toISOString())).assertEqual('late');
    });

    it('chat action card parses button and input actions', 0, () => {
      let text = '分析结果如下。\n```card\n{"title":"记录这餐","text":"米饭+青菜","actions":[' +
        '{"label":"记录这餐","message":"确认记录，eaten_at=2026-11-27T12:30"},' +
        '{"label":"自己填写","input":true,"placeholder":"如：一碗","message":"份量按{input}算，请记录"},' +
        '{"label":"坏输入","input":true,"message":"没有占位符"}]}\n```';
      let parsed = parseChatActionCards(text);
      expect(parsed.cards.length).assertEqual(1);
      expect(parsed.text.indexOf('```card')).assertEqual(-1);
      expect(parsed.cards[0].actions.length).assertEqual(3);
      expect(parsed.cards[0].actions[1].input).assertEqual(true);
      // 缺 {input} 占位符的输入动作降级为普通按钮
      expect(parsed.cards[0].actions[2].input === true).assertEqual(false);
    });

    it('meal partition merge recovers drifted records without resurrecting deletions', 0, async () => {
      let persistence = new MemoryMealPersistence();
      persistence.document.records.push(mealRecord('lunch-1', 'chat:lunch-1', '2026-11-27T12:00:00.000Z', '白米饭'));
      let store = new MealRecordStore(persistence, () => new Date(), () => 'new-id');
      let oldPartition: MealRecordDocument = {
        records: [
          mealRecord('breakfast-1', 'chat:breakfast-1', '2026-11-27T08:30:00.000Z', '茶叶蛋'),
          mealRecord('lunch-1', 'chat:lunch-1', '2026-11-27T12:00:00.000Z', '白米饭'),
          mealRecord('deleted-1', 'chat:deleted-1', '2026-11-26T18:00:00.000Z', '已删除晚餐')
        ],
        deletedSourceKeys: []
      };
      persistence.document.deletedSourceKeys.push('chat:deleted-1');
      let result = await store.mergePartitions([oldPartition]);
      expect(result.imported).assertEqual(1);
      expect(result.skippedDeleted).assertEqual(1);
      expect(persistence.document.records.length).assertEqual(2);
      expect(persistence.document.records.some((r: MealRecord): boolean => r.id === 'breakfast-1')).assertEqual(true);
      expect(persistence.document.records.some((r: MealRecord): boolean => r.sourceKey === 'chat:deleted-1')).assertEqual(false);
      // 幂等：再合并一次不新增
      let again = await store.mergePartitions([oldPartition]);
      expect(again.imported).assertEqual(0);
      expect(persistence.document.records.length).assertEqual(2);
      // 内容指纹去重：不同 id/sourceKey 但同一餐不重复导入
      let duplicateContent: MealRecordDocument = {
        records: [mealRecord('other-id', 'chat:other-key', '2026-11-27T08:30:00.000Z', '茶叶蛋')],
        deletedSourceKeys: []
      };
      let third = await store.mergePartitions([duplicateContent]);
      expect(third.imported).assertEqual(0);
    });
  });
}
