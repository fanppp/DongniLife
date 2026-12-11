// Proactive Intelligence 的确定性评分（docs/PersonalIntelligenceLoopArchitecture.md §8.2 / §8.3）。
// 纯函数、可解释、无外部依赖：意图评分与五阶段投递判断。权重、窗口和阈值全部来自领域策略配置。

import type { PiEvaluationPolicy, PiEvaluationResult, PiProactiveCandidate, PiScoreFactors } from '../contracts/PiContractTypes';
import { PI_REASON_DOMAIN_SERVICE_DISABLED, PI_REASON_INSUFFICIENT_EVIDENCE, PI_REASON_LOW_INTENT,
  PI_REASON_LOW_RELEVANCE, PI_REASON_LOW_UTILITY, PI_REASON_OK, PI_REASON_OUTSIDE_WINDOW,
  PI_REASON_PURPOSE_NOT_AUTHORIZED, PI_REASON_QUIET_HOURS, PI_REASON_SENSITIVE_NOT_CONFIRMED,
  PI_REASON_COOLING_DOWN, PI_SENSITIVITY_ORDINARY, PI_STAGE_ELIGIBILITY, PI_STAGE_INTENT, PI_STAGE_RELEVANCE,
  PI_STAGE_TIMING, PI_STAGE_UTILITY, PI_SUBJECT_SELF } from '../contracts/PiContractValues';

const DAY_MS: number = 24 * 60 * 60 * 1000;

// —— 潜在意图评分 ——

export interface PiIntentEvent {
  eventId: string;
  eventType: string;
  entityKey: string;
  occurredAt: string;
  confidence: number;
  subjectRef: string;
}

export interface PiIntentPolicy {
  weights: Record<string, number>;
  halfLifeDays: number;
  windowDays: number;
  minEvents: number;
  minEventTypes: number;
  scale: number;
  conflictTypes: string[];
  conflictPenalty: number;
}

export interface PiIntentOutcome {
  entityKey: string;
  score: number;
  eventIds: string[];
  eventTypes: string[];
}

export function piClamp01(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.max(0, Math.min(1, value));
}

/**
 * intentScore = sum(weight(eventType) * recency(eventTime) * evidenceQuality)
 *               * entityConsistency * behaviorDiversity - conflictPenalty
 * 事件先按主体实体聚合；主体不是本人或超出观察窗口的事件一律不计入。
 * 未登记权重的行为类型不参与评分；登记为冲突类型的事件（如行程取消）只扣分，不构成支持证据。
 */
export function piDetectIntent(events: PiIntentEvent[], policy: PiIntentPolicy, now: string): PiIntentOutcome[] {
  const nowMs = Date.parse(now);
  if (!Number.isFinite(nowMs)) throw new Error('Invalid intent evaluation time');
  const windowStart = nowMs - policy.windowDays * DAY_MS;
  const groups = new Map<string, PiIntentEvent[]>();
  for (let i = 0; i < events.length; i++) {
    const event = events[i];
    const at = Date.parse(event.occurredAt);
    if (event.subjectRef !== PI_SUBJECT_SELF || !Number.isFinite(at) || at < windowStart || at > nowMs ||
      !event.entityKey.trim()) continue;
    let group = groups.get(event.entityKey);
    if (group === undefined) { group = []; groups.set(event.entityKey, group); }
    group.push(event);
  }
  const outcomes: PiIntentOutcome[] = [];
  groups.forEach((group: PiIntentEvent[], entityKey: string): void => {
    const seen = new Set<string>();
    const types = new Set<string>();
    const eventIds: string[] = [];
    let base = 0;
    let conflicts = 0;
    let supporting = 0;
    for (let i = 0; i < group.length; i++) {
      const event = group[i];
      if (seen.has(event.eventId)) continue;
      seen.add(event.eventId);
      const isConflict = policy.conflictTypes.indexOf(event.eventType) >= 0;
      const weight = policy.weights[event.eventType];
      if (isConflict) { conflicts += 1; continue; }
      if (weight === undefined) continue;
      const ageDays = (nowMs - Date.parse(event.occurredAt)) / DAY_MS;
      base += weight * Math.pow(0.5, ageDays / policy.halfLifeDays) * piClamp01(event.confidence);
      types.add(event.eventType);
      supporting += 1;
      eventIds.push(event.eventId);
    }
    // 单次或单一类型的行为只保留为行为事件，不形成意图候选。
    if (supporting < policy.minEvents || types.size < policy.minEventTypes) return;
    const eventTypes: string[] = [];
    types.forEach((type: string): void => { eventTypes.push(type); });
    const diversity = Math.min(1, types.size / policy.minEventTypes);
    const score = piClamp01(base / policy.scale * diversity - conflicts * policy.conflictPenalty);
    outcomes.push({ entityKey: entityKey, score: score, eventIds: eventIds.sort(), eventTypes: eventTypes.sort() });
  });
  return outcomes.sort((a: PiIntentOutcome, b: PiIntentOutcome): number => b.score - a.score ||
    (a.entityKey < b.entityKey ? -1 : a.entityKey > b.entityKey ? 1 : 0));
}

// —— 五阶段投递判断 ——

export interface PiEvaluationEnvironment {
  now: string;
  domainServiceEnabled: boolean;
  purposeAllowed: boolean;
  /** 同一主题近期已曝光：降低效用，不直接抑制。 */
  repeated: boolean;
  /** 用户对同一主题给出过"不感兴趣"且仍在冷却期：直接抑制。 */
  coolingDown: boolean;
}

export function piDefaultEvaluationPolicy(domain: string): PiEvaluationPolicy {
  const policy: PiEvaluationPolicy = { domain: domain, minIntent: 0, minRelevance: 0, minUtility: 0,
    quietStartHour: -1, quietEndHour: -1, interruptionCost: 0.1, sensitivityPenalty: 0.2 };
  return policy;
}

function fail(candidate: PiProactiveCandidate, stage: string, reason: string, scores: PiScoreFactors): PiEvaluationResult {
  const result: PiEvaluationResult = { candidate: candidate, stage: stage, reason: reason, passed: false,
    utility: 0, scores: scores, shadow: false };
  return result;
}

/**
 * Eligibility → Intent → Relevance → Timing → Utility。任一阶段失败即停止并给出原因码。
 * utility = P(need) * serviceValue * confidence * timingFit - interruptionCost - repetitionPenalty - sensitivityPenalty
 */
export function piEvaluateCandidate(candidate: PiProactiveCandidate, policy: PiEvaluationPolicy,
  env: PiEvaluationEnvironment): PiEvaluationResult {
  const factors = candidate.factors;
  const scores: PiScoreFactors = { relevance: piClamp01(candidate.relevance), utility: 0,
    confidence: piClamp01(factors.confidence), urgency: piClamp01(candidate.urgency), timing: piClamp01(factors.timingFit),
    interruptionCost: piClamp01(policy.interruptionCost + factors.interruptionCost) };
  if (candidate.evidenceIds.length === 0) return fail(candidate, PI_STAGE_ELIGIBILITY, PI_REASON_INSUFFICIENT_EVIDENCE, scores);
  if (!env.purposeAllowed) return fail(candidate, PI_STAGE_ELIGIBILITY, PI_REASON_PURPOSE_NOT_AUTHORIZED, scores);
  if (!env.domainServiceEnabled) return fail(candidate, PI_STAGE_ELIGIBILITY, PI_REASON_DOMAIN_SERVICE_DISABLED, scores);
  if (candidate.sensitivity !== PI_SENSITIVITY_ORDINARY && !candidate.userConfirmed) {
    return fail(candidate, PI_STAGE_ELIGIBILITY, PI_REASON_SENSITIVE_NOT_CONFIRMED, scores);
  }
  if (candidate.intentScore < policy.minIntent) return fail(candidate, PI_STAGE_INTENT, PI_REASON_LOW_INTENT, scores);
  if (candidate.relevance < policy.minRelevance) return fail(candidate, PI_STAGE_RELEVANCE, PI_REASON_LOW_RELEVANCE, scores);
  const nowMs = Date.parse(env.now);
  const fromMs = Date.parse(candidate.validFrom);
  const untilMs = Date.parse(candidate.expiresAt);
  if (!Number.isFinite(nowMs) || !Number.isFinite(fromMs) || !Number.isFinite(untilMs) || nowMs < fromMs || nowMs >= untilMs) {
    return fail(candidate, PI_STAGE_TIMING, PI_REASON_OUTSIDE_WINDOW, scores);
  }
  if (policy.quietStartHour >= 0 && policy.quietEndHour >= 0 && piInQuietHours(nowMs, policy)) {
    return fail(candidate, PI_STAGE_TIMING, PI_REASON_QUIET_HOURS, scores);
  }
  // 用户明确表示不感兴趣的主题在冷却期内不再打扰，与无关领域互不影响。
  if (env.coolingDown) return fail(candidate, PI_STAGE_UTILITY, PI_REASON_COOLING_DOWN, scores);
  const sensitivityPenalty = candidate.sensitivity === PI_SENSITIVITY_ORDINARY ? 0 : policy.sensitivityPenalty;
  const utility = factors.need * factors.serviceValue * factors.confidence * factors.timingFit -
    scores.interruptionCost - factors.repetitionPenalty - (env.repeated ? factors.repetitionPenalty + 0.5 : 0) - sensitivityPenalty;
  scores.utility = piClamp01(utility);
  if (utility < policy.minUtility) return fail(candidate, PI_STAGE_UTILITY, PI_REASON_LOW_UTILITY, scores);
  const result: PiEvaluationResult = { candidate: candidate, stage: PI_STAGE_UTILITY, reason: PI_REASON_OK, passed: true,
    utility: utility, scores: scores, shadow: false };
  return result;
}

function piInQuietHours(nowMs: number, policy: PiEvaluationPolicy): boolean {
  const hour = new Date(nowMs).getHours();
  if (policy.quietStartHour < policy.quietEndHour) return hour >= policy.quietStartHour && hour < policy.quietEndHour;
  return hour >= policy.quietStartHour || hour < policy.quietEndHour;
}
