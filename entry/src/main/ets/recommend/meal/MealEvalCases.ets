import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { NutritionSummary } from '../../domain/health/NutritionSummary';
import { AgentMemoryEntry } from '../../services/agent/AgentMemory';
import { recBusinessDate, recIsMealSlot, recSlotEnd, recTimeSlotOf,
  REC_SLOT_BREAKFAST, REC_SLOT_DINNER, REC_SLOT_LATE, REC_SLOT_LUNCH, REC_SLOT_NON_MEAL } from '../RecTime';
import { recExtractNutritionTags, recExtractPreferenceTags, recNormalizeText } from '../RecTags';
import { recBuildEvidenceWhitelist, recResolveEvidence, REC_EVIDENCE_MEAL_PREFIX } from '../RecEvidence';
import { recToSafeContext, recSafeContextToJson, recSafeContextLeaks } from '../RecSafe';
import { recRankAndFilter, RecRankInput } from '../RecRanker';
import { recDecideWithFallback, FakeJevClient, RuleDecisionClient } from '../RecDecision';
import { MealScenario, MEAL_SCENARIO_ID, mapEatEventToSummary } from './MealScenario';
import { RecServiceFactory } from '../RecService';
import { RecStore } from '../RecStore';
import {
  RecCandidate,
  RecContext,
  RecDecisionAnswer,
  RecEvalFailure,
  RecEvidence,
  RecEventSummary,
  RecFeedbackDocument,
  RecPoolItem,
  RecScenarioDeps,
  RecSignal,
  RecScoreQuestion,
  RecTrigger,
  REC_DECISION_KIND_SCORE,
  REC_TRIGGER_MEAL_LOGGED,
  REC_TRIGGER_TIME_WINDOW
} from '../RecTypes';
import { stringifyJsonCompat } from '../../utils/JsonCompat';

// P1 评测（设计稿 §10 验收②）。分两类：
//   A) 纯函数检查（无 fs，node 测试环境可跑）——时间窗/标签/证据/脱敏/排序/决策回退
//   B) 集成检查（需 filesDir，真机或临时目录）——RecStore/RecService 端到端
// 每个检查返回 RecEvalFailure[]（空 = 通过）。

// —— A. 纯函数检查 ——

export function recPureChecks(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  f = f.concat(checkTimeSlots());
  f = f.concat(checkBusinessDate());
  f = f.concat(checkTagExtraction());
  f = f.concat(checkEvidenceWhitelist());
  f = f.concat(checkDesensitize());
  f = f.concat(checkRanker());
  return f;
}

interface SlotCase { hour: number; minute: number; want: string; }

function checkTimeSlots(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  let at = (h: number, m: number): Date => new Date(2026, 10, 18, h, m, 0, 0);
  let cases: SlotCase[] = [
    { hour: 7, minute: 0, want: REC_SLOT_BREAKFAST },
    { hour: 12, minute: 0, want: REC_SLOT_LUNCH },
    { hour: 18, minute: 0, want: REC_SLOT_DINNER },
    { hour: 22, minute: 0, want: REC_SLOT_LATE },
    { hour: 1, minute: 0, want: REC_SLOT_LATE },
    { hour: 15, minute: 0, want: REC_SLOT_NON_MEAL },
    { hour: 3, minute: 0, want: REC_SLOT_NON_MEAL }
  ];
  for (let i = 0; i < cases.length; i++) {
    let got = recTimeSlotOf(at(cases[i].hour, cases[i].minute));
    if (got !== cases[i].want) {
      f.push({ caseName: 'timeSlot', reason: cases[i].hour + ':' + cases[i].minute + ' got=' + got + ' want=' + cases[i].want });
    }
  }
  if (!recIsMealSlot(REC_SLOT_LUNCH) || recIsMealSlot(REC_SLOT_NON_MEAL)) {
    f.push({ caseName: 'isMealSlot', reason: 'meal-slot classification wrong' });
  }
  // expiresAt: 午餐 12:00 → 当日 14:00
  let lunchEnd = recSlotEnd(at(12, 0), REC_SLOT_LUNCH);
  if (new Date(lunchEnd).getHours() !== 14) {
    f.push({ caseName: 'slotEnd', reason: 'lunch end not 14:00: ' + lunchEnd });
  }
  // 夜宵 23:00 → 次日 02:00
  let lateEnd = recSlotEnd(at(23, 0), REC_SLOT_LATE);
  if (new Date(lateEnd).getHours() !== 2 || new Date(lateEnd).getDate() !== 19) {
    f.push({ caseName: 'slotEnd-late', reason: 'late end not next-day 02:00: ' + lateEnd });
  }
  return f;
}

function checkBusinessDate(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  // 夜宵跨午夜：23:59 与次日 00:01 同属一个 businessDate（21:00 起始日）
  let before = new Date(2026, 10, 18, 23, 59, 0, 0);
  let after = new Date(2026, 10, 19, 0, 1, 0, 0);
  let bdBefore = recBusinessDate(before);
  let bdAfter = recBusinessDate(after);
  if (bdBefore !== bdAfter) {
    f.push({ caseName: 'businessDate-midnight', reason: '23:59(' + bdBefore + ') != 00:01(' + bdAfter + ')' });
  }
  if (bdBefore !== '2026-11-18') {
    f.push({ caseName: 'businessDate-value', reason: 'night business date should be 2026-11-18, got ' + bdBefore });
  }
  // 午餐 businessDate = 当日
  if (recBusinessDate(new Date(2026, 10, 18, 12, 0)) !== '2026-11-18') {
    f.push({ caseName: 'businessDate-lunch', reason: 'lunch business date wrong' });
  }
  return f;
}

function checkTagExtraction(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  // 同义词命中
  let salad = recExtractNutritionTags(['沙拉加鸡胸肉']);
  if (salad.indexOf('蔬菜') < 0 || salad.indexOf('清淡') < 0 || salad.indexOf('高蛋白') < 0) {
    f.push({ caseName: 'synonym-salad', reason: '沙拉加鸡胸肉 → ' + salad.join(',') });
  }
  // 否定词 → avoid，且不产出正向
  let noSpicy = recExtractNutritionTags(['我不吃辣']);
  if (noSpicy.indexOf('avoid:辛辣') < 0 || noSpicy.indexOf('辛辣') >= 0) {
    f.push({ caseName: 'negation', reason: '我不吃辣 → ' + noSpicy.join(',') });
  }
  // 正负冲突双丢弃：同一批里既"吃辣"又"不吃辣"
  let conflict = recExtractNutritionTags(['今天吃了麻辣火锅', '但其实不吃辣']);
  if (conflict.indexOf('辛辣') >= 0 || conflict.indexOf('avoid:辛辣') >= 0) {
    f.push({ caseName: 'conflict-drop', reason: '辛辣 conflict should drop both, got ' + conflict.join(',') });
  }
  // 拒绝示例：人名地名不在白名单 → 空
  let reject = recExtractNutritionTags(['和张三在福田吃了饭']);
  if (reject.length !== 0) {
    f.push({ caseName: 'reject-names', reason: '人名地名应全丢弃, got ' + reject.join(',') });
  }
  // 归一化：全角 + 大写
  if (recNormalizeText('ＳＡＬＡＤ　辣') !== 'salad辣') {
    f.push({ caseName: 'normalize', reason: 'normalize wrong: ' + recNormalizeText('ＳＡＬＡＤ　辣') });
  }
  // 偏好标签
  let pref = recExtractPreferenceTags(['口味清淡，正在减脂']);
  if (pref.indexOf('清淡口味') < 0 || pref.indexOf('减脂期') < 0) {
    f.push({ caseName: 'preference', reason: '偏好抽取 → ' + pref.join(',') });
  }
  return f;
}

function checkEvidenceWhitelist(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  let ctx = sampleContext();
  let wl = recBuildEvidenceWhitelist(ctx);
  // 合法 ref 通过
  let okRef = REC_EVIDENCE_MEAL_PREFIX + ctx.meals[0].id;
  let resolved = recResolveEvidence([okRef], wl);
  if (resolved === null) { f.push({ caseName: 'evidence-ok', reason: '合法 ref 被拒' }); }
  // 越界 ref → 整批失败（null）
  let bad = recResolveEvidence([okRef, 'meal-不存在的ID'], wl);
  if (bad !== null) { f.push({ caseName: 'evidence-outofbound', reason: '越界 ref 未整批回退' }); }
  // 空 → 失败
  if (recResolveEvidence([], wl) !== null) { f.push({ caseName: 'evidence-empty', reason: '空 refs 应失败' }); }
  // 重复去重后仍有效
  let dup = recResolveEvidence([okRef, okRef], wl);
  if (dup === null || dup.length !== 1) { f.push({ caseName: 'evidence-dedup', reason: '重复 ref 应去重为1' }); }
  return f;
}

function checkDesensitize(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  let ctx = sampleContextWithSensitive();
  let safe = recToSafeContext(ctx);
  let json = recSafeContextToJson(safe);
  // 哨兵原文（姓名/坐标/健康文本）不得出现在 SafeContext JSON
  let sentinels = ['张三丰', '114.057', '22.543', '高血压病史', '福田区某某路'];
  let leaks = recSafeContextLeaks(safe, sentinels);
  if (leaks.length > 0) {
    f.push({ caseName: 'desensitize-leak', reason: '原文泄露: ' + leaks.join(',') });
  }
  // 白名单字段存在
  if (json.indexOf('nutritionTags') < 0 || json.indexOf('evidenceRefs') < 0) {
    f.push({ caseName: 'desensitize-fields', reason: 'SafeContext 缺白名单字段' });
  }
  // 标签确实抽出来了（说明抽取生效而非全丢）
  if (safe.nutritionTags.length === 0) {
    f.push({ caseName: 'desensitize-tags', reason: '营养标签应有抽取结果' });
  }
  return f;
}

function checkRanker(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  let nowMs = Date.now();
  let fb: RecFeedbackDocument = { entries: [] };
  let candidates = [
    makeCandidate('c1', 'topicA', '标题A', 2),
    makeCandidate('c2', 'topicB', '标题B', 1),
    makeCandidate('c3', 'topicA', '标题A重复', 3) // 同 topic 去重
  ];
  let inputs: RecRankInput[] = candidates.map((c: RecCandidate): RecRankInput =>
    ({ candidate: c, slotFit: 1.0, recencyMs: nowMs }));
  let result = recRankAndFilter(inputs, fb, nowMs, new Date(nowMs).toISOString(),
    (): string => new Date(nowMs + 3600000).toISOString());
  // 同 topic 只留一条
  let topicACount = result.items.filter((it: RecPoolItem): boolean => it.candidate.topic === 'topicA').length;
  if (topicACount !== 1) { f.push({ caseName: 'ranker-dedup', reason: 'topicA 应去重为1, got ' + topicACount }); }
  if (result.items.length !== 2) { f.push({ caseName: 'ranker-count', reason: '应2条, got ' + result.items.length }); }

  // 冷却过滤 → 空池 + cooldownFiltered
  let fbCool: RecFeedbackDocument = {
    entries: [{
      topic: 'topicA', usefulCount: 0, dismissCount: 2, completedCount: 0,
      cooldownUntil: new Date(nowMs + 86400000).toISOString(), lastAt: ''
    }, {
      topic: 'topicB', usefulCount: 0, dismissCount: 2, completedCount: 0,
      cooldownUntil: new Date(nowMs + 86400000).toISOString(), lastAt: ''
    }]
  };
  let cooled = recRankAndFilter(inputs, fbCool, nowMs, new Date(nowMs).toISOString(),
    (): string => new Date(nowMs + 3600000).toISOString());
  if (cooled.items.length !== 0) { f.push({ caseName: 'ranker-cooldown-empty', reason: '冷却后应空池' }); }
  if (cooled.cooldownFiltered.length !== 2) {
    f.push({ caseName: 'ranker-cooldown-audit', reason: 'cooldownFiltered 应含2个topic' });
  }
  return f;
}

// Jev→Rule 回退链（异步，单独导出）
export async function recDecisionFallbackCheck(): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let q: RecScoreQuestion = { kind: REC_DECISION_KIND_SCORE, name: 's1', prompt: 'rate' };
  // Jev 抛错 → 回退 rule，backend='rule-fallback'
  let failing = new FakeJevClient([], true, true);
  let out1 = await recDecideWithFallback(failing, '{}', [q]);
  if (out1.backend !== 'rule-fallback') {
    f.push({ caseName: 'fallback-on-error', reason: 'backend should be rule-fallback, got ' + out1.backend });
  }
  // Jev 未配置（available=false）→ rule，backend='rule'
  let unconfigured = new FakeJevClient([], false, false);
  let out2 = await recDecideWithFallback(unconfigured, '{}', [q]);
  if (out2.backend !== 'rule') {
    f.push({ caseName: 'fallback-unconfigured', reason: 'backend should be rule, got ' + out2.backend });
  }
  // Jev 正常 → backend='jev'，用其答案
  let jevAnswer: RecDecisionAnswer = { name: 's1', value: '5', confidence: 0.9 };
  let working = new FakeJevClient([jevAnswer], false, true);
  let out3 = await recDecideWithFallback(working, '{}', [q]);
  if (out3.backend !== 'jev' || out3.answers[0].value !== '5') {
    f.push({ caseName: 'jev-success', reason: 'backend=' + out3.backend + ' value=' + (out3.answers.length > 0 ? out3.answers[0].value : 'none') });
  }
  // RuleDecisionClient 永远 available
  if (!new RuleDecisionClient().available()) {
    f.push({ caseName: 'rule-available', reason: 'rule client should always be available' });
  }
  return f;
}

// —— B. 集成检查（需 filesDir，真机/临时目录跑） ——

export async function recIntegrationChecks(storage: DataManagerStorage,
  filesDir: string, createService: RecServiceFactory): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  f = f.concat(await checkStoreFeedbackCooldown(storage, filesDir));
  f = f.concat(await checkServiceIdempotency(storage, filesDir, createService));
  f = f.concat(await checkServiceAuditDesensitize(storage, filesDir, createService));
  return f;
}

function mealDeps(meals: AgentMemoryEntry[], now: Date): RecScenarioDeps {
  return {
    filesDir: '',
    readNutritionSummary: (): NutritionSummary | null => null, readHealthMemory: (): AgentMemoryEntry[] => meals,
    queryEatEvents: (days: number, limit: number): RecEventSummary[] => [],
    readSignals: (): RecSignal[] => [],
    profileLines: (): string[] => ['口味清淡'],
    locationLabel: (): string => '',
    now: (): Date => now
  };
}

async function checkStoreFeedbackCooldown(storage: DataManagerStorage, filesDir: string): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let store = new RecStore(filesDir + '/rec-eval-fb', storage);
  store.ensureDirs();
  let base = Date.now();
  // 两次 dismissed → 冷却
  await store.recordFeedback('topicX', 'item1', 'dismissed', base);
  await store.recordFeedback('topicX', 'item1', 'dismissed', base + 120000); // 超去重窗
  let fb = store.loadFeedback();
  if (!store.isTopicCooling('topicX', fb, base + 200000)) {
    f.push({ caseName: 'store-cooldown', reason: '两次dismissed后应冷却' });
  }
  // 重复反馈去重：1分钟内同 (topic,item,kind) 只记一次
  await store.recordFeedback('topicY', 'item2', 'dismissed', base);
  await store.recordFeedback('topicY', 'item2', 'dismissed', base + 10000); // 窗内
  let fb2 = store.loadFeedback();
  let topicYDismiss = 0;
  for (let i = 0; i < fb2.entries.length; i++) { if (fb2.entries[i].topic === 'topicY') { topicYDismiss = fb2.entries[i].dismissCount; } }
  if (topicYDismiss !== 1) {
    f.push({ caseName: 'store-dedup', reason: '去重窗内应只记1次, got ' + topicYDismiss });
  }
  // useful 解除冷却
  await store.recordFeedback('topicX', 'item1', 'useful', base + 300000);
  let fb3 = store.loadFeedback();
  if (store.isTopicCooling('topicX', fb3, base + 400000)) {
    f.push({ caseName: 'store-cooldown-clear', reason: 'useful 应解除冷却' });
  }
  return f;
}

async function checkServiceIdempotency(storage: DataManagerStorage, filesDir: string, createService: RecServiceFactory): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let dir = filesDir + '/rec-eval-idem';
  let lunch = new Date(2026, 10, 18, 12, 30, 0, 0);
  let meals: AgentMemoryEntry[] = [
    { id: 'm1', text: '午餐吃了外卖炸鸡', createdAt: new Date(2026, 10, 18, 12, 10).toISOString(), source: 'tool' }
  ];
  // 注入与场景一致的固定时钟，消除 RecService 内部 Date.now 与 deps.now 的时间源混用。
  let clock = (): number => lunch.getTime();
  let service = createService(storage, dir, (sid: string): RecScenarioDeps => mealDeps(meals, lunch), clock);
  service.register(new MealScenario(storage));
  let trigger: RecTrigger = { kind: REC_TRIGGER_TIME_WINDOW, scenarioId: MEAL_SCENARIO_ID, firedAt: lunch.toISOString(), payload: '' };
  let run1 = await service.onTrigger(trigger);
  if (!run1.triggered || run1.reused) {
    f.push({ caseName: 'idem-first-run', reason: '首次应触发生成' });
  }
  // 同信号再来一次 → 复用（contextHash 未变 + 池内有有效项）
  let run2 = await service.onTrigger(trigger);
  if (!run2.reused) {
    f.push({ caseName: 'idem-reuse', reason: '同 contextHash 应复用不重算' });
  }
  // meal ID 集合变化（删一增一，数量不变）→ 应重新生成（contextHash 变）
  let meals2: AgentMemoryEntry[] = [
    { id: 'm2', text: '午餐吃了沙拉', createdAt: new Date(2026, 10, 18, 12, 20).toISOString(), source: 'tool' }
  ];
  let service2 = createService(storage, dir, (sid: string): RecScenarioDeps => mealDeps(meals2, lunch), clock);
  service2.register(new MealScenario(storage));
  let run3 = await service2.onTrigger(trigger);
  if (run3.reused) {
    f.push({ caseName: 'idem-idset-change', reason: 'meal ID 集合变化应重算（删一增一数量不变）' });
  }
  return f;
}

async function checkServiceAuditDesensitize(storage: DataManagerStorage, filesDir: string, createService: RecServiceFactory): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let dir = filesDir + '/rec-eval-audit';
  let dinner = new Date(2026, 10, 18, 18, 30, 0, 0);
  let meals: AgentMemoryEntry[] = [
    { id: 'm1', text: '晚餐和张三丰吃了麻辣火锅', createdAt: new Date(2026, 10, 18, 18, 10).toISOString(), source: 'tool' }
  ];
  let clock = (): number => dinner.getTime();
  let service = createService(storage, dir, (sid: string): RecScenarioDeps => mealDeps(meals, dinner), clock);
  service.register(new MealScenario(storage));
  let trigger: RecTrigger = { kind: REC_TRIGGER_MEAL_LOGGED, scenarioId: MEAL_SCENARIO_ID, firedAt: dinner.toISOString(), payload: '' };
  let run = await service.onTrigger(trigger);
  if (!run.desensitizeOk) {
    f.push({ caseName: 'audit-desensitize', reason: 'service 脱敏自检应通过' });
  }
  let store = new RecStore(dir, storage);
  let record = store.readAudit(run.runId);
  if (record === null) {
    f.push({ caseName: 'audit-missing', reason: '审计记录缺失 runId=' + run.runId });
    return f;
  }
  // 审计不含姓名原文（张三丰），只存白名单摘要
  let auditJson = stringifyJsonCompat(record as Object);
  if (auditJson.indexOf('张三丰') >= 0) {
    f.push({ caseName: 'audit-no-rawname', reason: '审计不应含姓名原文' });
  }
  if (record.safeDigest.safeContextHash.length === 0) {
    f.push({ caseName: 'audit-digest', reason: '审计应含 safeContextHash' });
  }
  return f;
}

// —— 夹具 ——

function sampleContext(): RecContext {
  return {
    scenarioId: MEAL_SCENARIO_ID,
    now: new Date(2026, 10, 18, 12, 0).toISOString(),
    timeSlot: REC_SLOT_LUNCH,
    businessDate: '2026-11-18',
    profileLines: ['口味清淡'],
    meals: [{ id: 'm1', text: '午餐吃了沙拉', createdAt: new Date(2026, 10, 18, 12, 0).toISOString(), slotGuess: REC_SLOT_LUNCH }],
    eatEvents: [mapEatEventToSummary('e1', '2026-11-17', '昨天吃了轻食', ['eat'], ['轻食'])],
    signals: [],
    locationLabel: '',
    contextHash: 'hash-sample'
  };
}

function sampleContextWithSensitive(): RecContext {
  return {
    scenarioId: MEAL_SCENARIO_ID,
    now: new Date(2026, 10, 18, 12, 0).toISOString(),
    timeSlot: REC_SLOT_LUNCH,
    businessDate: '2026-11-18',
    profileLines: ['姓名张三丰', '家住福田区某某路', '有高血压病史'],
    meals: [{ id: 'm1', text: '午餐在114.057,22.543附近吃了沙拉', createdAt: new Date(2026, 10, 18, 12, 0).toISOString(), slotGuess: REC_SLOT_LUNCH }],
    eatEvents: [mapEatEventToSummary('e1', '2026-11-17', '张三丰昨天在福田区吃了轻食', ['eat'], ['轻食'])],
    signals: [],
    locationLabel: '',
    contextHash: 'hash-sensitive'
  };
}

function makeCandidate(id: string, topic: string, title: string, evidenceCount: number): RecCandidate {
  let evidence: RecEvidence[] = [];
  for (let i = 0; i < evidenceCount; i++) {
    evidence.push({ ref: 'meal-m' + i.toString(), label: 'ref' + i.toString() });
  }
  return {
    id: id, scenarioId: MEAL_SCENARIO_ID, title: title, desc: 'd', reason: 'r',
    topic: topic, evidence: evidence, category: 'food', generatedBy: 'rule-template'
  };
}
