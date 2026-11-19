import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { GalleryAnalysisResult } from './gallery/GalleryTypes';
import {
  ShareInsight,
  ShareIntent,
  InsightIntentJson,
  ShareInsightService,
  createEmptyShareInsight,
  fallbackShareInsight
} from './ShareInsightService';
import { ShareIntentProposal, ShareIntentRouter } from './ShareIntentRouter';
import { RecSignals, REC_SIGNALS_FILE_TRIP } from '../recommend/RecSignals';
import { RecSignal, RecEvalFailure, RecScenarioDeps, RecTrigger, RecEventSummary,
  REC_TRIGGER_MEAL_LOGGED } from '../recommend/RecTypes';
import { SubAgentSandbox } from '../agents/SubAgentSandbox';
import { SubAgentMemory, SubAgentMemoryEntry } from '../agents/SubAgentMemory';
import { MealScenario } from '../recommend/meal/MealScenario';

// 截图意图分发评测（IntentRoutingDesign §5 验收矩阵 1-6）。
// 纯逻辑段（parseIntents/buildProposals）+ 集成段（execute 落信号/记忆，真 fs）。

function fail(f: RecEvalFailure[], caseName: string, reason: string): void {
  f.push({ caseName: caseName, reason: reason });
}

function localDateKey(date: Date): string {
  let month = (date.getMonth() + 1).toString().padStart(2, '0');
  let day = date.getDate().toString().padStart(2, '0');
  return date.getFullYear().toString() + '-' + month + '-' + day;
}

function makeResult(id: string): GalleryAnalysisResult {
  return {
    id: id, uri: 'file://test/' + id, title: '测试截图', category: '出行',
    summary: '一张测试截图', details: [], tags: [], ocrText: '', rawModelText: '',
    keywords: [], date: '2026-11-19', embeddingRef: '', embeddingStatus: '',
    embeddingDimension: 0, error: '', createdAt: Date.now()
  };
}

function makeIntent(type: string, confidence: number, detail: string,
  fields: Record<string, string>): ShareIntent {
  return { type: type, confidence: confidence, detail: detail, fields: fields };
}

function insightWith(intents: ShareIntent[]): ShareInsight {
  let insight = createEmptyShareInsight();
  insight.intents = intents;
  return insight;
}

function rawIntent(type: string, confidence: Object, detail: string,
  fields: Record<string, Object> | undefined): InsightIntentJson {
  let json: InsightIntentJson = {};
  if (type !== '') { json.type = type; }
  if (typeof confidence === 'number') { json.confidence = confidence as number; }
  json.detail = detail;
  if (fields !== undefined) { json.fields = fields; }
  return json;
}

// —— 1/2. parseIntents 白名单 + confidence 门槛 + 降序 + 截断（验收矩阵 1、2 前半） ——
export function shareIntentPureChecks(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];

  // 矩阵1：trip 0.9 + express 0.8 + food 0.4 → 2 条，降序
  let raw1: InsightIntentJson[] = [
    rawIntent('express', 0.8, '快递', undefined),
    rawIntent('trip', 0.9, '行程', undefined),
    rawIntent('food', 0.4, '食物', undefined)
  ];
  let parsed = ShareInsightService.parseIntents(raw1);
  if (parsed.length !== 2) {
    fail(f, 'intents-confidence-gate', '期望 2 条（food 0.4 被门槛丢弃），实际 ' + parsed.length.toString());
  } else if (parsed[0].type !== 'trip' || parsed[1].type !== 'express') {
    fail(f, 'intents-sort-desc', '期望按 confidence 降序 trip→express，实际 ' +
      parsed[0].type + '→' + parsed[1].type);
  }

  // 矩阵2 前半：未知 type='payment' → 丢弃；confidence 非数字 → 丢弃
  let raw2: InsightIntentJson[] = [
    rawIntent('payment', 0.99, '支付', undefined),
    rawIntent('trip', 'high' as Object, '行程', undefined)
  ];
  let parsed2 = ShareInsightService.parseIntents(raw2);
  if (parsed2.length !== 0) {
    fail(f, 'intents-whitelist', '期望未知 type/非数字 confidence 全丢弃，实际 ' + parsed2.length.toString());
  }

  // 最多 3 条截断
  let raw3: InsightIntentJson[] = [];
  for (let i = 0; i < 5; i++) {
    raw3.push(rawIntent('trip', 0.6 + i * 0.01, '行程' + i.toString(), undefined));
  }
  if (ShareInsightService.parseIntents(raw3).length !== 3) {
    fail(f, 'intents-max-count', '期望截断到 3 条');
  }

  // 矩阵2 后半：trip 缺 destination → buildProposal null
  let noDest = makeIntent('trip', 0.9, '行程', { 'start_date': '2030-01-01' });
  let proposals = ShareIntentRouter.buildProposals(makeResult('r1'), insightWith([noDest]));
  if (proposals.length !== 0) {
    fail(f, 'trip-missing-destination', '期望缺 destination 的 trip 意图不出卡，实际 ' + proposals.length.toString());
  }

  // express picked_up=true → null（矩阵4 前半）
  let picked = makeIntent('express', 0.9, '快递', { 'station': '驿站', 'picked_up': 'true' });
  let pickedProposals = ShareIntentRouter.buildProposals(makeResult('r2'), insightWith([picked]));
  if (pickedProposals.length !== 0) {
    fail(f, 'express-picked-up', '期望已取件不出卡');
  }

  // food 缺 foods → null
  let noFoods = makeIntent('food', 0.9, '饮食', { 'meal': '午餐' });
  if (ShareIntentRouter.buildProposals(makeResult('r3'), insightWith([noFoods])).length !== 0) {
    fail(f, 'food-missing-foods', '期望缺 foods 不出卡');
  }

  // 矩阵6：fallbackShareInsight → intents 恒空 → 无卡
  let fallback = fallbackShareInsight(makeResult('r4'));
  if (fallback.intents.length !== 0) {
    fail(f, 'fallback-empty-intents', '期望 fallback 的 intents 为空');
  }
  if (ShareIntentRouter.buildProposals(makeResult('r4'), fallback).length !== 0) {
    fail(f, 'fallback-no-proposals', '期望 fallback 不出卡');
  }

  // uid 稳定性：同图两意图，uid 不碰撞且含 result.id
  let two = ShareIntentRouter.buildProposals(makeResult('r5'), insightWith([
    makeIntent('trip', 0.9, '行程', { 'destination': '杭州', 'start_date': '2030-01-01' }),
    makeIntent('express', 0.8, '快递', { 'station': '驿站A' })
  ]));
  if (two.length !== 2 || two[0].uid === two[1].uid || two[0].uid.indexOf('r5') < 0) {
    fail(f, 'proposal-uid', '期望 2 张卡 uid 唯一且含 result.id');
  }

  return f;
}

// —— 3/4/5. execute 集成段（真 fs：信号文件 / travel+health 沙箱记忆 / meal 场景消费） ——
export async function shareIntentIntegrationChecks(storage: DataManagerStorage,
  filesDir: string): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let today = localDateKey(new Date(Date.now() + 24 * 60 * 60 * 1000)); // 明天出发（行前有效）
  let dayAfter = localDateKey(new Date(Date.now() + 2 * 24 * 60 * 60 * 1000));
  let day3 = localDateKey(new Date(Date.now() + 3 * 24 * 60 * 60 * 1000));

  // 矩阵3：trip execute → 信号落盘 + travel 沙箱记忆
  let tripIntent = makeIntent('trip', 0.9, '高铁票',
    { 'destination': '杭州', 'start_date': today, 'end_date': day3 });
  let tripProposals = ShareIntentRouter.buildProposals(makeResult('t1'), insightWith([tripIntent]));
  if (tripProposals.length !== 1) {
    fail(f, 'trip-proposal', '期望 trip 出 1 张卡');
    return f;
  }
  await ShareIntentRouter.execute(filesDir, tripProposals[0]);
  let tripSignals = new RecSignals(filesDir, storage, REC_SIGNALS_FILE_TRIP).load(Date.now());
  if (tripSignals.length !== 1 || tripSignals[0].kind !== 'trip' ||
    tripSignals[0].place !== '杭州' || tripSignals[0].time !== today + '~' + day3) {
    fail(f, 'trip-signal-written', '期望 trip 信号落盘且字段正确，实际 ' + JSON.stringify(tripSignals));
  }
  let travelMemory = new SubAgentMemory(new SubAgentSandbox(filesDir, 'travel', storage)).list();
  if (!travelMemory.some((e: SubAgentMemoryEntry): boolean => e.text.indexOf('行程：杭州') >= 0)) {
    fail(f, 'trip-memory-written', '期望 travel 沙箱记忆含「行程：杭州」');
  }

  // 矩阵3 后半：consumeOverlapping——重叠日期区间的新行程覆盖旧信号
  let trip2 = makeIntent('trip', 0.9, '改行程',
    { 'destination': '上海', 'start_date': dayAfter, 'end_date': day3 });
  let p2 = ShareIntentRouter.buildProposals(makeResult('t2'), insightWith([trip2]));
  if (p2.length === 1) {
    await ShareIntentRouter.execute(filesDir, p2[0]);
  }
  let after = new RecSignals(filesDir, storage, REC_SIGNALS_FILE_TRIP).load(Date.now());
  if (after.length !== 1 || after[0].place !== '上海') {
    fail(f, 'trip-overlap-consumed', '期望重叠旧行程被 consumeOverlapping 删除，实际 ' +
      after.length.toString() + ' 条');
  }

  // 矩阵4：express execute → 信号字段（place=station，order=取件码）
  let expressIntent = makeIntent('express', 0.8, '取件通知',
    { 'station': '菜鸟驿站A栋', 'pickup_code': '8-8-1024', 'picked_up': 'false' });
  let ep = ShareIntentRouter.buildProposals(makeResult('e1'), insightWith([expressIntent]));
  if (ep.length !== 1) {
    fail(f, 'express-proposal', '期望 express 出 1 张卡');
  } else {
    await ShareIntentRouter.execute(filesDir, ep[0]);
    let expressSignals = new RecSignals(filesDir, storage).load(Date.now());
    if (expressSignals.length !== 1 || expressSignals[0].kind !== 'express' ||
      expressSignals[0].place !== '菜鸟驿站A栋' || expressSignals[0].order !== '8-8-1024') {
      fail(f, 'express-signal-fields', '期望 express 信号 place/order 字段正确，实际 ' +
        JSON.stringify(expressSignals));
    }
  }

  // 矩阵5：food execute → health 记忆含关键词 → MealScenario.assemble（公开路径）能消费
  let foodIntent = makeIntent('food', 0.9, '外卖订单',
    { 'meal': '午餐', 'foods': '黄焖鸡米饭', 'time': today + ' 12:10' });
  let fp = ShareIntentRouter.buildProposals(makeResult('f1'), insightWith([foodIntent]));
  if (fp.length !== 1) {
    fail(f, 'food-proposal', '期望 food 出 1 张卡');
    return f;
  }
  await ShareIntentRouter.execute(filesDir, fp[0]);
  let healthMemory = new SubAgentMemory(new SubAgentSandbox(filesDir, 'health', storage)).list();
  if (healthMemory.length !== 1 || healthMemory[0].text.indexOf('吃了 黄焖鸡米饭') < 0) {
    fail(f, 'food-memory-written', '期望 health 记忆含「吃了 黄焖鸡米饭」，实际 ' +
      JSON.stringify(healthMemory));
    return f;
  }
  // 经 MealScenario 公开路径验证（parseMeals 是 private，走 assemble）
  let noon = new Date(2026, 10, 19, 12, 0);
  let deps: RecScenarioDeps = {
    filesDir: filesDir,
    readHealthMemory: (): SubAgentMemoryEntry[] =>
      new SubAgentMemory(new SubAgentSandbox(filesDir, 'health', storage)).list(),
    queryEatEvents: (days: number, limit: number): RecEventSummary[] => [],
    readSignals: (): RecSignal[] => [],
    profileLines: (): string[] => [],
    locationLabel: (): string => '',
    now: (): Date => noon
  };
  let trigger: RecTrigger = {
    kind: REC_TRIGGER_MEAL_LOGGED, scenarioId: 'meal',
    firedAt: noon.toISOString(), payload: ''
  };
  let ctx = await new MealScenario(storage).assemble(deps, trigger);
  if (ctx.meals.length !== 1 || ctx.meals[0].text.indexOf('黄焖鸡米饭') < 0) {
    fail(f, 'food-meal-scenario-consumes', '期望 MealScenario.assemble 后 ctx.meals 含该餐，实际 ' +
      ctx.meals.length.toString() + ' 条');
  }

  return f;
}
