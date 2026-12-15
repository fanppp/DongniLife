import { common } from '@kit.AbilityKit';
import type { RecommendationPort } from '../ports/recommend/RecommendationPort';
import { copyRecCandidate, REC_TRIGGER_MEAL_LOGGED, REC_TRIGGER_TRIP_PLANNED } from '../recommend/RecTypes';
import type { RecCandidate, RecContext, RecEvidence, RecPoolItem, RecScenario, RecScenarioDeps, RecSignal, RecTrigger, RecMealEntry } from '../recommend/RecTypes';
import type { IntelligenceCard, IntelligenceProposal } from './IntelligenceRecommendations';
import { HarmonyIntelligenceRuntime } from './HarmonyIntelligenceRuntime';
import type { IntelligenceObservation } from './IntelligenceMemory';
import { personalIntelligenceSession } from './IntelligenceSession';
import { AppLogger } from '../utils/AppLogger';
import { HealthMealService } from '../services/health/HealthMealService';
import { findFeedbackCard } from './FeedbackCardLookup';
import { RecSignals } from '../recommend/RecSignals';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { ExpressRecordService } from '../services/records/ExpressRecordService';
import { recordOwnerKey } from '../domain/records/RecordOwnerKey';
import { PI_DOMAIN_HEALTH, PI_DOMAIN_TRAVEL, PI_PURPOSE_PERSONALIZE_RECOMMENDATION } from './contracts/PiContractValues';
import type { PiEventQuery, PiEvaluationResult, PiProactiveCandidate, PiTrigger, PiTriggerContext } from './contracts/PiContractTypes';
import { PiDomainRegistry } from './domains/PiDomainAdapter';
import { piCreateDomainRegistry } from './domains/PiDomainCatalog';
import { ProactiveEngine } from './proactive/ProactiveEngine';
import type { PiDeliveryInput, PiProactiveEnvironment } from './proactive/ProactiveEngine';
import { PiScenarioStrategy } from './proactive/PiScenarioStrategy';
import { PiDomainEventPublisher } from './PiDomainEventPublisher';
import { piProposalOf } from './PiProposalMapping';

const MODULE: string = 'PersonalIntelligence';
const EVENT_CONTEXT_LIMIT: number = 50;

export interface PiProactiveOptions {
  /** 领域注册表：新增领域只在这里登记，不改本适配器。 */
  registry?: PiDomainRegistry;
  /** 用户是否开启了某领域的主动服务；关闭后该领域候选在资格阶段即被抑制。 */
  domainEnabled?: (domain: string) => boolean;
}

/** 既有场景 ID 到 HAR 候选领域的映射；领域策略的投递领域由策略自己声明。 */
export function piDeliveryDomainOf(scenarioId: string): string {
  if (scenarioId === 'meal') return 'eat';
  if (scenarioId === 'trip') return 'travel';
  return 'live';
}

export function piTriggerOf(trigger: RecTrigger): PiTrigger {
  const mapped: PiTrigger = { kind: trigger.kind, scenarioId: trigger.scenarioId, firedAt: trigger.firedAt,
    payload: trigger.payload };
  return mapped;
}

export class IntelligenceRecommendationAdapter implements RecommendationPort {
  private runtime: HarmonyIntelligenceRuntime | undefined;
  private readonly unsubscribe: () => void;
  private tail: Promise<void> = Promise.resolve();
  private readonly context: () => common.Context;
  private readonly dependencies: (id: string) => RecScenarioDeps;
  private readonly prepare: () => Promise<void>;
  private readonly registry: PiDomainRegistry;
  private readonly domainEnabled: (domain: string) => boolean;
  private readonly bridges: PiScenarioStrategy[];
  private engine: ProactiveEngine | undefined;
  private engineRuntime: HarmonyIntelligenceRuntime | undefined;
  private evidenceSources: Map<string, string> | undefined;
  private readonly unsubscribeChanges: () => void;
  // 本次触发内处于冷却期的话题；每次触发重新读取，避免逐个候选查询。
  private coolingTopics: Set<string> | undefined;
  constructor(context: () => common.Context, scenarios: RecScenario[],
    dependencies: (id: string) => RecScenarioDeps, onClear: () => void, prepare: () => Promise<void>,
    options: PiProactiveOptions = piDefaultProactiveOptions()) {
    this.context = context; this.dependencies = dependencies;
    this.prepare = prepare; this.registry = options.registry ?? piCreateDomainRegistry();
    this.domainEnabled = options.domainEnabled ?? ((): boolean => true);
    this.bridges = [];
    for (let i = 0; i < scenarios.length; i++) {
      this.bridges.push(new PiScenarioStrategy(scenarios[i], (): RecScenarioDeps => this.dependencies(scenarios[i].id),
        piDeliveryDomainOf(scenarios[i].id)));
    }
    this.unsubscribe = personalIntelligenceSession.onInvalidate((): void => {
      this.runtime = undefined; this.engine = undefined; this.engineRuntime = undefined; onClear();
    });
    // 业务记录保存、修改或删除后立即重新决策，不必等到界面刷新。
    this.unsubscribeChanges = PiDomainEventPublisher.addListener((domain: string): void => { this.onDomainDataChanged(domain); });
  }
  private serial(work: () => Promise<void>): Promise<void> {
    const pending = this.tail.then(work); this.tail = pending.catch((): void => {}); return pending;
  }
  onTrigger(trigger: RecTrigger, canContinue: () => boolean = (): boolean => true): Promise<void> {
    return this.serial(async (): Promise<void> => {
      if (!canContinue()) return;
      const runtime = await HarmonyIntelligenceRuntime.open(this.context());
      const ownsLegacy = HarmonyIntelligenceRuntime.mayImportLocalData(this.context());
      if (ownsLegacy) {
        HealthMealService.authorizeLegacyMigration(this.context().filesDir);
        ExpressRecordService.importLegacy(this.context().filesDir, new DataManagerStorage(), recordOwnerKey(personalIntelligenceSession.require()));
      }
      const meals = HealthMealService.forDirectory(this.context().filesDir);
      await meals.list();
      // 身份漂移修复：只合并归属检查明确列出的历史分区（归属未知的目录保留原状）。
      const partitions = HarmonyIntelligenceRuntime.foreignMealPartitions(this.context());
      if (partitions.length > 0) await meals.mergeOtherPartitions(partitions);
      if (ownsLegacy) await this.prepare();
      this.runtime = runtime;
      this.evidenceSources = undefined;
      this.coolingTopics = undefined;
      // 业务存储在运行时不可用时登记的领域事件，先重放进认知链路再做决策。
      try {
        const replay = await runtime.data.drain();
        if (replay.pending > 0) AppLogger.warn(MODULE, 'Life events waiting for replay: ' + replay.pending.toString());
      } catch (error) {
        AppLogger.warnCause(MODULE, 'Life event replay will retry on next refresh', error as Error);
      }
      try {
        if (runtime.goals !== undefined) await runtime.goals.reconcile(runtime.now());
      } catch (error) {
        AppLogger.warnCause(MODULE, 'Goal reconciliation skipped', error as Error);
      }
      if (!canContinue()) return;
      const outcome = await this.engineFor(runtime).onTrigger(piTriggerOf(trigger), runtime.now(), canContinue);
      if (outcome.matched === 0) { await runtime.recommendations.refresh(); return; }
      AppLogger.debug(MODULE, 'proactive trigger=' + trigger.kind + ' generated=' + outcome.generated.toString() +
        ' delivered=' + outcome.delivered.toString() + ' suppressed=' + outcome.suppressed.toString());
      await runtime.events.flush();
    });
  }
  /** 主动引擎跟随运行时实例：账号切换或会话失效后用新的注册表环境重建。 */
  private engineFor(runtime: HarmonyIntelligenceRuntime): ProactiveEngine {
    if (this.engine !== undefined && this.engineRuntime === runtime) return this.engine;
    const environment: PiProactiveEnvironment = {
      context: async (domain: string, trigger: PiTrigger, now: string): Promise<PiTriggerContext> =>
        this.contextOf(runtime, domain, trigger, now),
      resolveEvidence: async (candidate: PiProactiveCandidate): Promise<string[]> => this.resolveEvidence(runtime, candidate),
      allows: (domain: string): boolean => this.domainEnabled(domain),
      // 首期未提供按领域关闭个性化的设置：记忆用于推荐视为已授权，接入设置后在此处接入。
      purposeAllowed: (_domain: string): boolean => true,
      isRepeated: async (_topic: string): Promise<boolean> => false,
      isCoolingDown: async (topic: string): Promise<boolean> => this.isCoolingDown(runtime, topic),
      deliver: async (inputs: PiDeliveryInput[]): Promise<void> => this.deliver(runtime, inputs),
      record: (result: PiEvaluationResult): void => this.record(result)
    };
    this.engine = new ProactiveEngine(this.registry, environment, this.bridges);
    this.engineRuntime = runtime;
    return this.engine;
  }
  private async contextOf(runtime: HarmonyIntelligenceRuntime, domain: string, trigger: PiTrigger,
    now: string): Promise<PiTriggerContext> {
    const context: PiTriggerContext = { trigger: trigger, now: now, domain: domain, events: [], memories: [], goals: [],
      profile: [] };
    // 未登记为认知领域的场景（餐食、快递）只走端侧规则，不查询事件与记忆。
    if (this.registry.forDomain(domain) === undefined) return context;
    try {
      const eventQuery: PiEventQuery = { domain: domain, limit: EVENT_CONTEXT_LIMIT };
      context.events = (await runtime.data.queryEvents(eventQuery)).items;
      // Memory Service 或 Goal 状态机不可用时，策略在部分数据上运行。
      if (runtime.memoryService !== undefined) {
        context.memories = await runtime.memoryService.memories(domain);
        context.profile = await runtime.memoryService.profile(domain, PI_PURPOSE_PERSONALIZE_RECOMMENDATION);
      }
      if (runtime.goals !== undefined) context.goals = await runtime.goals.goals(domain);
    } catch (error) {
      AppLogger.warnCause(MODULE, 'Proactive context is incomplete; strategies run with partial data', error as Error);
    }
    return context;
  }
  /** 场景候选携带宿主侧证据引用，这里把本次触发的有限上下文登记为证据并解析为来源 ID。 */
  private async resolveEvidence(runtime: HarmonyIntelligenceRuntime, candidate: PiProactiveCandidate): Promise<string[]> {
    if (candidate.evidenceRefs.length === 0) return candidate.evidenceIds.slice();
    const sources = await this.sourcesOf(runtime, candidate.strategyId);
    const ids: string[] = [];
    // 依据标签与解析后的证据 ID 一一对应：解析不到的证据连同它的标签一起丢弃。
    const labels: string[] = [];
    for (let i = 0; i < candidate.evidenceRefs.length; i++) {
      const sourceId = sources.get(candidate.evidenceRefs[i]);
      if (sourceId !== undefined && ids.indexOf(sourceId) < 0) {
        ids.push(sourceId);
        labels.push(i < candidate.evidenceLabels.length ? candidate.evidenceLabels[i] : '');
      }
    }
    candidate.evidenceLabels = labels;
    return ids;
  }
  private async sourcesOf(runtime: HarmonyIntelligenceRuntime, strategyId: string): Promise<Map<string, string>> {
    if (this.evidenceSources !== undefined) return this.evidenceSources;
    const sources = new Map<string, string>();
    for (let i = 0; i < this.bridges.length; i++) {
      const snapshot = this.bridges[i].lastSnapshot();
      if (this.bridges[i].id !== strategyId || snapshot === undefined) continue;
      await this.importEvidence(runtime, snapshot, sources);
    }
    this.evidenceSources = sources;
    return sources;
  }
  private async importEvidence(runtime: HarmonyIntelligenceRuntime, snapshot: RecContext,
    sources: Map<string, string>): Promise<void> {
    const observations: IntelligenceObservation[] = [];
    snapshot.meals.forEach((meal: RecMealEntry): void => { observations.push({ key: 'meal-' + meal.id, content: meal.text,
      domain: 'eat', occurredAt: new Date(meal.createdAt).toISOString(), sensitive: false, evidenceOnly: true }); });
    snapshot.signals.forEach((signal: RecSignal): void => { observations.push({ key: 'signal-' + signal.id, content: JSON.stringify(signal),
      domain: signal.kind === 'trip' ? 'travel' : 'live', occurredAt: new Date(signal.detectedAt).toISOString(), sensitive: false, evidenceOnly: true }); });
    if (snapshot.profileLines.length > 0) observations.push({ key: 'profile-diet', content: snapshot.profileLines.join('\n'),
      domain: 'eat', occurredAt: snapshot.businessDate + 'T00:00:00.000Z', sensitive: false, evidenceOnly: true });
    const namespace = 'scenario-' + snapshot.scenarioId;
    // These inputs are bounded, fallible candidate context. Absence is not evidence of source deletion.
    for (let i = 0; i < observations.length; i++) {
      sources.set(observations[i].key, await runtime.memory.upsertEvidence(namespace, observations[i]));
    }
    for (let i = 0; i < snapshot.eatEvents.length; i++) {
      const id = await runtime.memory.sourceFor('indexed-events', snapshot.eatEvents[i].eventId);
      if (id !== undefined) sources.set('event-' + snapshot.eatEvents[i].eventId, id);
    }
  }
  private async deliver(runtime: HarmonyIntelligenceRuntime, inputs: PiDeliveryInput[]): Promise<void> {
    const groups = new Map<string, IntelligenceProposal[]>();
    const scenarioIds: string[] = [];
    for (let i = 0; i < inputs.length; i++) {
      const candidate = inputs[i].candidate;
      const proposal = piProposalOf(inputs[i]);
      let group = groups.get(candidate.scenarioId);
      if (group === undefined) { group = []; groups.set(candidate.scenarioId, group); scenarioIds.push(candidate.scenarioId); }
      group.push(proposal);
    }
    for (let i = 0; i < scenarioIds.length; i++) {
      await runtime.recommendations.evaluate(scenarioIds[i], groups.get(scenarioIds[i]) ?? []);
    }
    for (let i = 0; i < inputs.length; i++) this.audit(inputs[i].result, true);
  }
  private async isCoolingDown(runtime: HarmonyIntelligenceRuntime, topic: string): Promise<boolean> {
    if (topic.length === 0) return false;
    if (this.coolingTopics === undefined) {
      this.coolingTopics = new Set<string>(await runtime.recommendations.coolingTopics(runtime.now()));
    }
    return this.coolingTopics.has(topic);
  }
  /** 业务记录变化后的重新决策：沿用对应场景的既有触发类型，重复触发由场景与核心的幂等吸收。 */
  private onDomainDataChanged(domain: string): void {
    if (this.runtime === undefined) return;
    const scenarioId = domain === PI_DOMAIN_HEALTH ? 'meal' : domain === PI_DOMAIN_TRAVEL ? 'trip' : '';
    if (scenarioId.length === 0) return;
    const trigger: RecTrigger = { kind: scenarioId === 'meal' ? REC_TRIGGER_MEAL_LOGGED : REC_TRIGGER_TRIP_PLANNED,
      scenarioId: scenarioId, firedAt: new Date().toISOString(), payload: '' };
    this.onTrigger(trigger).catch((error: Error): void => {
      AppLogger.warnCause(MODULE, 'Data-change re-evaluation will retry on next refresh', error);
    });
  }
  private audit(result: PiEvaluationResult, passed: boolean): void {
    const log = this.runtime === undefined ? undefined : this.runtime.decisions;
    if (log === undefined) return;
    log.record(result, passed).catch((error: Error): void => {
      AppLogger.warnCause(MODULE, 'Proactive decision audit failed', error);
    });
  }
  private record(result: PiEvaluationResult): void {
    // 审计只保留原因码、阶段与证据数量，不记录原文或模型内部推理。
    AppLogger.debug(MODULE, 'proactive decision strategy=' + result.candidate.strategyId + ' stage=' + result.stage +
      ' reason=' + result.reason + ' evidence=' + result.candidate.evidenceIds.length.toString() +
      (result.shadow ? ' shadow' : ''));
    this.audit(result, result.passed && !result.shadow);
  }
  poolItems(): RecPoolItem[] {
    if (this.runtime === undefined) return [];
    return this.runtime.recommendations.items().map((card: IntelligenceCard): RecPoolItem => this.toPoolItem(card));
  }
  historyItems(): RecPoolItem[] {
    if (this.runtime === undefined) return [];
    return this.runtime.recommendations.historyItems().map((card: IntelligenceCard): RecPoolItem => this.toPoolItem(card));
  }
  private toPoolItem(card: IntelligenceCard): RecPoolItem {
    // 依据标签来自候选声明的人类可读说明；没有说明的证据保留空标签，由界面决定是否展示。
    const proposal = card.proposal;
    const evidence: RecEvidence[] = [];
    for (let i = 0; i < proposal.evidenceIds.length; i++) {
      const label = proposal.evidenceLabels !== undefined && i < proposal.evidenceLabels.length ? proposal.evidenceLabels[i] : '';
      evidence.push({ ref: proposal.evidenceIds[i], label: label });
    }
    let candidate: RecCandidate = copyRecCandidate({ id: card.proposal.key, scenarioId: card.proposal.scenarioId, title: card.proposal.title, desc: card.proposal.desc,
      reason: card.proposal.reason, topic: card.proposal.key, category: card.proposal.domain, generatedBy: 'personal-intelligence',
      evidence: evidence,
      actions: card.proposal.actions });
    return {
      candidate: candidate,
      score: 1, createdAt: card.feedbackAt ?? card.createdAt, expiresAt: card.proposal.expiresAt, state: card.state };
  }
  recordFeedback(poolItemId: string, kind: string): Promise<void> {
    return this.serial(async (): Promise<void> => {
      const runtime = await HarmonyIntelligenceRuntime.open(this.context());
      const before = findFeedbackCard(runtime.recommendations.items().concat(runtime.recommendations.historyItems()), poolItemId);
      await runtime.recommendations.feedback(before === undefined ? poolItemId : before.id, kind);
      if (before !== undefined && before.proposal.scenarioId === 'express') {
        try {
          const signalId = before.proposal.key.startsWith('express-') ? before.proposal.key.substring('express-'.length) : before.proposal.key;
          const storage = new DataManagerStorage();
          new RecSignals(ExpressRecordService.dataDirectory(this.context().filesDir, storage, recordOwnerKey(personalIntelligenceSession.require())), storage).setExpressRecordStatus(signalId,
            kind === 'completed' ? '已完成' : kind === 'dismissed' ? '不感兴趣' : '待取件');
        } catch (error) { AppLogger.warnCause(MODULE, 'Pickup history status update will retry', error as Error); }
      }
      try { await runtime.events.flush(); } catch (error) {
        // Feedback is already committed. Durable events will retry on refresh;
        // a downstream retry must not make a successful click appear to fail.
        AppLogger.warnCause(MODULE, 'Feedback saved; event processing will retry', error as Error);
      }
      // Core feedback controls visibility. Do not destructively consume source
      // signals: users must be able to undo a mistaken completion.
    });
  }
  dispose(): void { this.unsubscribe(); this.unsubscribeChanges(); this.runtime = undefined; this.engine = undefined; this.engineRuntime = undefined; }
}

function piDefaultProactiveOptions(): PiProactiveOptions {
  const options: PiProactiveOptions = {};
  return options;
}
