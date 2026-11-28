import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { NutritionSummary } from '../../domain/health/NutritionSummary';
import { RecSignals } from '../RecSignals';
import { RecServiceFactory } from '../RecService';
import { ExpressScenario, EXPRESS_SCENARIO_ID } from './ExpressScenario';
import { recToSafeContext, recSafeContextLeaks } from '../RecSafe';
import { MealScenario } from '../meal/MealScenario';
import {
  RecContext,
  RecEvalFailure,
  RecScenarioDeps,
  RecSignal,
  RecTrigger,
  REC_TRIGGER_EXPRESS_DETECTED
} from '../RecTypes';

// P2 评测（设计稿 §7.2/§10）：快递信号 → 触发 → 候选生成 → completed 消费信号；
// 信号原文（place/order）不进 SafeContext（隔离断言）。

function expressDeps(signals: RecSignal[], now: Date): RecScenarioDeps {
  return {
    filesDir: '',
    readNutritionSummary: (): NutritionSummary | null => null, readHealthMemory: () => [],
    queryEatEvents: (days: number, limit: number) => [],
    readSignals: (): RecSignal[] => signals,
    profileLines: (): string[] => [],
    locationLabel: (): string => '',
    now: (): Date => now
  };
}

function makeSignal(id: string, place: string, order: string): RecSignal {
  return {
    id: id,
    kind: 'express',
    place: place,
    order: order,
    time: '',
    detectedAt: new Date().toISOString()
  };
}

export async function expressIntegrationChecks(storage: DataManagerStorage,
  filesDir: string, createService: RecServiceFactory): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  f = f.concat(await checkSignalStoreLifecycle(storage, filesDir));
  f = f.concat(await checkExpressEndToEnd(storage, filesDir, createService));
  f = f.concat(await checkExpressCompletedConsumes(storage, filesDir, createService));
  return f;
}

// 信号存储：add/load/TTL/consume
async function checkSignalStoreLifecycle(storage: DataManagerStorage, filesDir: string): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let dir = filesDir + '/rec-eval-signal-store';
  let signals = new RecSignals(dir, storage);
  let now = Date.now();
  signals.add(makeSignal('s1', '菜鸟驿站A店', '3-2-1024'));
  signals.add(makeSignal('s2', '丰巢柜B', '8866'));
  let loaded = signals.load(now);
  if (loaded.length !== 2) {
    f.push({ caseName: 'signal-store-add', reason: '应2条信号, got ' + loaded.length });
  }
  // 同 id 更新不重复
  signals.add(makeSignal('s1', '菜鸟驿站A店改', '3-2-1025'));
  if (signals.load(now).length !== 2) {
    f.push({ caseName: 'signal-store-update', reason: '同id应更新不新增' });
  }
  // consume 删除
  signals.consume(['s1']);
  let afterConsume = signals.load(now);
  if (afterConsume.length !== 1 || afterConsume[0].id !== 's2') {
    f.push({ caseName: 'signal-store-consume', reason: 'consume 后应只剩 s2' });
  }
  // TTL：4 天前的信号过期
  let old: RecSignal = makeSignal('s3', '旧驿站', '0000');
  old.detectedAt = new Date(now - 4 * 24 * 60 * 60 * 1000).toISOString();
  signals.add(old);
  let afterTtl = signals.load(now);
  if (afterTtl.some((s: RecSignal): boolean => s.id === 's3')) {
    f.push({ caseName: 'signal-store-ttl', reason: 'TTL 过期信号应被清理' });
  }
  return f;
}

// 端到端：信号 → onTrigger → 池内出现取件推荐（含 place/order 原文，端侧展示）
async function checkExpressEndToEnd(storage: DataManagerStorage, filesDir: string, createService: RecServiceFactory): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let dir = filesDir + '/rec-eval-express-e2e';
  let now = new Date(2026, 10, 18, 18, 30, 0, 0);
  let signals = new RecSignals(dir, storage);
  signals.add(makeSignal('pkg1', '坂田菜鸟驿站', '5-3-2048'));

  let service = createService(storage, dir,
    (sid: string): RecScenarioDeps => expressDeps(signals.load(now.getTime()), now),
    (): number => now.getTime());
  service.register(new ExpressScenario(storage, (): string => dir));
  service.register(new MealScenario(storage));

  let trigger: RecTrigger = {
    kind: REC_TRIGGER_EXPRESS_DETECTED, scenarioId: EXPRESS_SCENARIO_ID,
    firedAt: now.toISOString(), payload: ''
  };
  let run = await service.onTrigger(trigger);
  if (!run.triggered || run.reused) {
    f.push({ caseName: 'express-trigger', reason: '首次应触发生成' });
  }
  let items = service.poolItems();
  if (items.length !== 1) {
    f.push({ caseName: 'express-pool', reason: '池内应1条取件推荐, got ' + items.length });
    return f;
  }
  let item = items[0];
  // 端侧展示文案含驿站与取件码原文（模板产物，仅端侧）
  if (item.candidate.desc.indexOf('坂田菜鸟驿站') < 0 || item.candidate.desc.indexOf('5-3-2048') < 0) {
    f.push({ caseName: 'express-content', reason: 'desc 应含驿站+取件码: ' + item.candidate.desc });
  }
  if (item.candidate.evidence.length !== 1 || item.candidate.evidence[0].ref !== 'signal-pkg1') {
    f.push({ caseName: 'express-evidence', reason: '证据应指向 signal-pkg1' });
  }
  // 脱敏隔离：SafeContext 不含 place/order 原文
  let ctxSignals = signals.load(now.getTime());
  let safeCtx: RecContext = {
    scenarioId: EXPRESS_SCENARIO_ID,
    now: now.toISOString(),
    timeSlot: '',
    businessDate: '2026-11-18',
    profileLines: [],
    meals: [],
    eatEvents: [],
    signals: ctxSignals,
    locationLabel: '',
    contextHash: 'h'
  };
  let safe = recToSafeContext(safeCtx);
  let leaks = recSafeContextLeaks(safe, ['坂田菜鸟驿站', '5-3-2048']);
  if (leaks.length > 0) {
    f.push({ caseName: 'express-safe-leak', reason: 'SafeContext 泄露信号原文: ' + leaks.join(',') });
  }
  // 幂等：同信号再触发 → 复用
  let run2 = await service.onTrigger(trigger);
  if (!run2.reused) {
    f.push({ caseName: 'express-idem', reason: '同信号应复用不重算' });
  }
  return f;
}

// completed 反馈 → 消费信号（一次性语义）→ 再触发不出推荐
async function checkExpressCompletedConsumes(storage: DataManagerStorage, filesDir: string, createService: RecServiceFactory): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let dir = filesDir + '/rec-eval-express-done';
  let now = new Date(2026, 10, 18, 12, 30, 0, 0);
  let signals = new RecSignals(dir, storage);
  signals.add(makeSignal('pkg2', '丰巢柜C', '9527'));

  let service = createService(storage, dir,
    (sid: string): RecScenarioDeps => expressDeps(signals.load(now.getTime()), now),
    (): number => now.getTime());
  let scenario = new ExpressScenario(storage, (): string => dir);
  service.register(scenario);

  let trigger: RecTrigger = {
    kind: REC_TRIGGER_EXPRESS_DETECTED, scenarioId: EXPRESS_SCENARIO_ID,
    firedAt: now.toISOString(), payload: ''
  };
  await service.onTrigger(trigger);
  let items = service.poolItems();
  if (items.length !== 1) {
    f.push({ caseName: 'express-done-setup', reason: '前置：池内应1条' });
    return f;
  }
  // completed 反馈 → onFeedback 钩子消费信号
  await service.recordFeedback(items[0].candidate.id, 'completed');
  let remaining = signals.load(now.getTime());
  if (remaining.length !== 0) {
    f.push({ caseName: 'express-signal-consumed', reason: 'completed 后信号应被消费, 剩 ' + remaining.length });
  }
  return f;
}
