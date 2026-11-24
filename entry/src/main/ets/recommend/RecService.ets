import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { dataManagerInfo, dataManagerWarn } from '../datamanager/DataManagerLog';
import { RecStore } from './RecStore';
import { recToSafeContext, recSafeContextToJson, recSafeContextLeaks } from './RecSafe';
import { recRankAndFilter, RecRankInput } from './RecRanker';
import { recIsMealSlot } from './RecTime';
import {
  RecAuditItem,
  RecAuditRecord,
  RecAuditSafeDigest,
  RecCandidate,
  RecContext,
  RecPoolDocument,
  RecPoolItem,
  RecSafeContext,
  RecScenario,
  RecScenarioDeps,
  RecTrigger
} from './RecTypes';

// 编排器（设计稿 §4）：串行触发 → 幂等判重 → 装配 → 脱敏 → 生成 → 排序 → 写池 → 审计。
// 实施注意清单（§11.5）在此落实：
//   - toSafeContext 是所有外发模型请求的唯一入口；
//   - Jev decide 的 state 只由 RecSafeContext 构造（buildDecisionState）；
//   - 请求构造层不接收/引用 RecCandidate（函数签名层面隔离）；
//   - 审计只存白名单摘要（RecAuditSafeDigest），不存 state 全文。

const MODULE = 'RecService';
// 每餐段最多 1 条在池（§7.1）
const MAX_ITEMS_PER_SCENARIO = 1;

export interface RecServiceConfig {
  filesDir: string;
  jevApiKey: string;      // '' = 不启用 Jev，纯规则
  jevBaseUrl: string;
}

export interface RecRunOutcome {
  triggered: boolean;
  reused: boolean;
  runId: string;
  poolCount: number;
  cooldownFiltered: string[];
  decisionBackend: string;
  desensitizeOk: boolean;
  auditPersisted: boolean;
}

export type RecServiceFactory = (storage: DataManagerStorage, filesDir: string,
  deps: (scenarioId: string) => RecScenarioDeps, clock: () => number) => RecService;

export class RecService {
  private storage: DataManagerStorage;
  private store: RecStore;
  private scenarios: RecScenario[] = [];
  private depsProvider: (scenarioId: string) => RecScenarioDeps;
  private inFlight: string[] = [];
  private filesDir: string;
  // 单一时钟源：默认 Date.now（真机行为不变）；测试注入固定时钟消除时间源混用。
  private clock: () => number;

  // P1 精排关闭（设计稿 §6.2）：排序纯端侧规则，不持有决策客户端。
  // Jev→Rule 回退链由 recDecideWithFallback + FakeJevClient 独立评测（MealEvalCases）。
  constructor(storage: DataManagerStorage, filesDir: string,
    depsProvider: (scenarioId: string) => RecScenarioDeps, clock: () => number = Date.now) {
    this.storage = storage;
    this.filesDir = filesDir;
    this.store = new RecStore(filesDir, storage);
    this.depsProvider = depsProvider;
    this.clock = clock;
  }

  register(scenario: RecScenario): void {
    for (let i = 0; i < this.scenarios.length; i++) {
      if (this.scenarios[i].id === scenario.id) {
        throw new Error('rec scenario already registered: ' + scenario.id);
      }
    }
    this.scenarios.push(scenario);
  }

  /** 当前池内有效推荐（读前 prune），供 UI 消费。 */
  poolItems(): RecPoolItem[] {
    return this.store.loadPool(this.clock()).items;
  }

  /**
   * 处理一次触发信号。串行化：同幂等键 in-flight 时直接跳过。
   * 返回本次运行结果（用于测试断言与日志）。
   */
  async onTrigger(trigger: RecTrigger, canContinue?: () => boolean): Promise<RecRunOutcome> {
    if (canContinue !== undefined && !canContinue()) return this.noRun('cancelled');
    let scenario = this.findScenario(trigger);
    if (scenario === null) {
      return this.noRun('no-scenario');
    }
    let matched = scenario.match(trigger);
    if (matched === null) {
      return this.noRun('not-matched');
    }
    // 装配上下文（先装配才能算幂等键——contextHash 装配阶段预计算，无循环）
    let deps = this.depsProvider(scenario.id);
    let ctx = await scenario.assemble(deps, matched);
    if (canContinue !== undefined && !canContinue()) return this.noRun('cancelled');

    let idempotencyKey = [scenario.id, ctx.timeSlot, ctx.businessDate, ctx.contextHash].join('|');
    if (this.inFlight.indexOf(idempotencyKey) >= 0) {
      return this.noRun('in-flight');
    }
    let nowMs = this.clock();
    let nowIso = new Date(nowMs).toISOString();
    let pool = this.store.loadPool(nowMs);
    // 已生成门槛：池内存在本场景有效推荐且 scenario_hash 未变 → 复用不重算
    let storedHash = this.store.readScenarioHash(pool, scenario.id);
    if (storedHash === ctx.contextHash && this.hasLiveItemsForScenario(pool, scenario.id)) {
      return {
        triggered: true, reused: true, runId: '', poolCount: pool.items.length,
        cooldownFiltered: [], decisionBackend: 'none', desensitizeOk: true, auditPersisted: true
      };
    }

    this.inFlight.push(idempotencyKey);
    try {
      return await this.runPipeline(scenario, ctx, matched, idempotencyKey, pool, nowMs, nowIso, canContinue);
    } finally {
      let idx = this.inFlight.indexOf(idempotencyKey);
      if (idx >= 0) { this.inFlight.splice(idx, 1); }
    }
  }

  private async runPipeline(scenario: RecScenario, ctx: RecContext, trigger: RecTrigger,
    idempotencyKey: string, pool: RecPoolDocument,
    nowMs: number, nowIso: string, canContinue?: () => boolean): Promise<RecRunOutcome> {
    // 1. 端侧规则候选（原文只在端侧模板用）
    let candidates = scenario.ruleCandidates(ctx);

    // 2. 脱敏边界：SafeContext 是唯一外发形态；脱敏自检
    let safe = recToSafeContext(ctx);
    let desensitizeOk = this.verifyDesensitize(safe, ctx);

    // 3. 排序 + 冷却过滤（粗排；P1 精排关闭 → decisionBackend='rule'/'none'）
    let fb = this.store.loadFeedback();
    let rankInputs: RecRankInput[] = [];
    for (let i = 0; i < candidates.length; i++) {
      rankInputs.push({
        candidate: candidates[i],
        slotFit: recIsMealSlot(ctx.timeSlot) ? 1.0 : 0.5,
        recencyMs: this.latestEvidenceMs(ctx)
      });
    }
    let ranked = recRankAndFilter(rankInputs, fb, nowMs, nowIso,
      (candidate: RecCandidate): string => scenario.expiresAt(ctx, candidate));
    let finalItems = ranked.items.slice(0, MAX_ITEMS_PER_SCENARIO);
    if (canContinue !== undefined && !canContinue()) return this.noRun('cancelled');

    // 4. 写池（替换本场景旧项，保留其他场景项）
    let otherItems: RecPoolItem[] = [];
    for (let i = 0; i < pool.items.length; i++) {
      if (pool.items[i].candidate.scenarioId !== scenario.id) { otherItems.push(pool.items[i]); }
    }
    let nextHashes: Record<string, string> = pool.scenario_hashes;
    nextHashes[scenario.id] = ctx.contextHash;
    this.store.writePool({
      generated_at: nowIso,
      scenario_hashes: nextHashes,
      items: otherItems.concat(finalItems)
    }, nowMs);

    // 5. 审计（只存白名单摘要，不存 state 全文；runId 存在性探测）
    let runId = this.store.allocateRunId(scenario.id, nowMs);
    let auditItems: RecAuditItem[] = [];
    for (let i = 0; i < finalItems.length; i++) {
      let c = finalItems[i].candidate;
      auditItems.push({
        candidateId: c.id, title: c.title, topic: c.topic,
        generatedBy: c.generatedBy,
        evidenceRefs: c.evidence.map((e): string => e.ref)
      });
    }
    let record: RecAuditRecord = {
      runId: runId,
      scenarioId: scenario.id,
      triggerKind: trigger.kind,
      firedAt: trigger.firedAt,
      idempotencyKey: idempotencyKey,
      contextHash: ctx.contextHash,
      businessDate: ctx.businessDate,
      safeDigest: this.safeDigest(safe),
      decisionBackend: 'rule',
      decisionElapsedMs: 0,
      cooldownFiltered: ranked.cooldownFiltered,
      candidates: auditItems,
      finalPoolCount: finalItems.length,
      llmUsed: false,
      llmBatchDropped: false,
      desensitizeCheckPassed: desensitizeOk,
      generatedAt: nowIso
    };
    let auditPersisted = this.store.writeAudit(record);
    dataManagerInfo(MODULE + ' run: scenario=' + scenario.id + ' trigger=' + trigger.kind +
      ' pool=' + finalItems.length.toString() + ' cooldownFiltered=' + ranked.cooldownFiltered.length +
      ' desensitizeOk=' + desensitizeOk);

    return {
      triggered: true, reused: false, runId: runId, poolCount: finalItems.length,
      cooldownFiltered: ranked.cooldownFiltered, decisionBackend: 'rule',
      desensitizeOk: desensitizeOk, auditPersisted: auditPersisted
    };
  }

  /** 决策 state 只由 RecSafeContext 构造（实施清单第2条；请求构造层不引用 RecCandidate）。 */
  static buildDecisionState(safe: RecSafeContext): string {
    return recSafeContextToJson(safe);
  }

  /** 脱敏自检：SafeContext JSON 不得含任何原文子串。 */
  private verifyDesensitize(safe: RecSafeContext, ctx: RecContext): boolean {
    let sensitive: string[] = [];
    for (let i = 0; i < ctx.meals.length; i++) { sensitive.push(ctx.meals[i].text); }
    for (let i = 0; i < ctx.profileLines.length; i++) { sensitive.push(ctx.profileLines[i]); }
    for (let i = 0; i < ctx.eatEvents.length; i++) { sensitive.push(ctx.eatEvents[i].summary); }
    // 只检查长度≥4的子串（短串可能巧合命中标签，误报）
    let needles = sensitive.filter((s: string): boolean => s.length >= 4);
    let leaks = recSafeContextLeaks(safe, needles);
    if (leaks.length > 0) {
      dataManagerWarn(MODULE + ' desensitize LEAK: ' + leaks.length + ' substrings');
      return false;
    }
    return true;
  }

  private safeDigest(safe: RecSafeContext): RecAuditSafeDigest {
    return {
      timeSlot: safe.timeSlot,
      nutritionTagCount: safe.nutritionTags.length,
      preferenceTagCount: safe.preferenceTags.length,
      evidenceRefCount: safe.evidenceRefs.length,
      mealCount: safe.mealCount,
      safeContextHash: this.storage.sha256Text(recSafeContextToJson(safe)),
      locationLabelPresent: safe.locationLabel.length > 0
    };
  }

  private latestEvidenceMs(ctx: RecContext): number {
    let latest = 0;
    for (let i = 0; i < ctx.meals.length; i++) {
      let ms = new Date(ctx.meals[i].createdAt).getTime();
      if (!isNaN(ms) && ms > latest) { latest = ms; }
    }
    return latest;
  }

  private hasLiveItemsForScenario(pool: RecPoolDocument, scenarioId: string): boolean {
    for (let i = 0; i < pool.items.length; i++) {
      if (pool.items[i].candidate.scenarioId === scenarioId) { return true; }
    }
    return false;
  }

  private findScenario(trigger: RecTrigger): RecScenario | null {
    for (let i = 0; i < this.scenarios.length; i++) {
      if (this.scenarios[i].id === trigger.scenarioId) { return this.scenarios[i]; }
    }
    return null;
  }

  private noRun(reason: string): RecRunOutcome {
    return {
      triggered: false, reused: false, runId: '', poolCount: 0,
      cooldownFiltered: [], decisionBackend: 'none', desensitizeOk: true, auditPersisted: true
    };
  }

  /** 反馈入口（UI/桌面卡片回调走这里；写池状态 + feedback.json 累计）。 */
  async recordFeedback(poolItemId: string, kind: string): Promise<void> {
    let nowMs = this.clock();
    let pool = this.store.loadPool(nowMs);
    let topic = '';
    let matchedCandidate: RecCandidate | null = null;
    let items: RecPoolItem[] = [];
    for (let i = 0; i < pool.items.length; i++) {
      let item = pool.items[i];
      if (item.candidate.id === poolItemId) {
        topic = item.candidate.topic;
        matchedCandidate = item.candidate;
        let updated: RecPoolItem = {
          candidate: item.candidate, score: item.score, createdAt: item.createdAt,
          expiresAt: item.expiresAt, state: kind
        };
        items.push(updated);
      } else {
        items.push(item);
      }
    }
    if (topic.length > 0) {
      this.store.writePool({
        generated_at: pool.generated_at, scenario_hashes: pool.scenario_hashes, items: items
      }, nowMs);
      await this.store.recordFeedback(topic, poolItemId, kind, nowMs);
      // 反馈钩子：按 scenarioId 路由（express 在 completed 时消费信号）。
      if (matchedCandidate !== null) {
        let scenario = this.findScenarioById(matchedCandidate.scenarioId);
        if (scenario !== null && scenario.onFeedback !== undefined) {
          let hook = scenario.onFeedback;
          try {
            hook(kind, matchedCandidate);
          } catch (e) {
            dataManagerWarn(MODULE + ' onFeedback hook failed: ' + (e as Error).message);
          }
        }
      }
    }
  }

  private findScenarioById(scenarioId: string): RecScenario | null {
    for (let i = 0; i < this.scenarios.length; i++) {
      if (this.scenarios[i].id === scenarioId) { return this.scenarios[i]; }
    }
    return null;
  }
}
