// 健康领域注册项（docs/PersonalIntelligenceLoopArchitecture.md §7.2）。
// 首期范围：饮食记录、营养信息来源标记、用户明确表达的饮食偏好与经确认的生活目标。
// 不推导临床判断、疾病或医疗处置。餐食账本仍由健康 Agent 的专用存储权威写入，
// Memory Core 只保存与餐食记录关联的情景记忆，不复制可独立编辑的餐食账本。

import { PI_CONFIRMATION_NONE, PI_CONFIRMATION_USER_CONFIRMED, PI_CONTRACT_SCHEMA_VERSION,
  PI_DOMAIN_HEALTH, PI_FORMATION_EVIDENCE_INFERRED, PI_FORMATION_EXPLICIT, PI_GOAL_COMPLETED, PI_GOAL_CONFIRMED,
  PI_GOAL_PLANNING, PI_GOAL_ACTIVE, PI_MEMORY_EPISODIC, PI_MEMORY_GOAL, PI_MEMORY_PATTERN, PI_MEMORY_PREFERENCE,
  PI_NAMESPACE_HEALTH_AGENT, PI_PURPOSE_CREATE_EVENT, PI_PURPOSE_DERIVE_MEMORY, PI_PURPOSE_STORE_EVIDENCE,
  PI_SENSITIVITY_SENSITIVE, PI_STRATEGY_GOAL, PI_STRATEGY_MODE_SHADOW,
  PI_STRATEGY_PATTERN, PI_SUBJECT_SELF } from '../../contracts/PiContractValues';
import { piBaseCandidate } from '../../contracts/PiContractTypes';
import type { PiEventInput, PiEvaluationPolicy, PiGoal, PiMemoryCandidateInput, PiProactiveCandidate, PiProactiveStrategy, PiTrigger, PiTriggerContext } from '../../contracts/PiContractTypes';
import { PI_GOAL_TRANSITION, PI_GOAL_UPSERT, piEmptyEventInputs } from '../PiDomainAdapter';
import type { PiDomainAdapter, PiDomainBusinessRecord, PiDomainDefinition, PiDomainEvent, PiGoalCommand, PiValidity } from '../PiDomainAdapter';
import { piClamp01, piDefaultEvaluationPolicy } from '../../proactive/PiScoring';

export const PI_HEALTH_MEAL_OBSERVED: string = 'health.meal_observed';
export const PI_HEALTH_MEAL_LOGGED: string = 'health.meal_logged';
export const PI_HEALTH_MEAL_CORRECTED: string = 'health.meal_corrected';
export const PI_HEALTH_NUTRITION_ESTIMATED: string = 'health.nutrition_estimated';
export const PI_HEALTH_PREFERENCE_EXPRESSED: string = 'health.preference_expressed';
export const PI_HEALTH_GOAL_CREATED: string = 'health.goal_created';
export const PI_HEALTH_GOAL_UPDATED: string = 'health.goal_updated';
export const PI_HEALTH_GOAL_COMPLETED: string = 'health.goal_completed';
export const PI_HEALTH_MEAL_PATTERN_OBSERVED: string = 'health.meal_pattern_observed';

export const PI_HEALTH_RECORD_MEAL_LOGGED: string = 'meal.logged';
export const PI_HEALTH_RECORD_MEAL_CORRECTED: string = 'meal.corrected';

export const PI_HEALTH_STRATEGY_PATTERN: string = 'health.pattern.meal_window';
export const PI_HEALTH_STRATEGY_GOAL: string = 'health.goal.review';

export const PI_HEALTH_PREDICATE_MEAL: string = 'health.meal';
export const PI_HEALTH_PREDICATE_PREFERENCE: string = 'health.diet.preference';
export const PI_HEALTH_PREDICATE_PATTERN: string = 'health.meal_pattern';
export const PI_HEALTH_PREDICATE_GOAL: string = 'health.goal';

/** 低于该样本数不形成规律记忆，也不生成回顾候选。 */
export const PI_HEALTH_MIN_PATTERN_SAMPLES: number = 3;

const DAY_MS: number = 24 * 60 * 60 * 1000;
const REVIEW_WINDOW_DAYS: number = 7;

export interface PiMealPayload {
  recordId: string;
  eatenAt: string;
  category: string;
  foods: string[];
  /** 与 foods 一一对应：user | estimate | source | unknown。估算值不得被转写为用户陈述。 */
  nutritionSources: string[];
}

export interface PiHealthGoalPayload {
  goalKind: string;
  target: string;
  period: string;
}

interface PiMealRaw { recordId?: string; eatenAt?: string; category?: string; foods?: string[]; nutritionSources?: string[]; }
interface PiHealthGoalRaw { goalKind?: string; target?: string; period?: string; }
interface PiPatternRaw { sampleCount?: number; windowEnd?: string; summary?: string; }
interface PiStatementRaw { statement?: string; }

function healthPurposes(): string[] {
  // 健康记忆默认只在健康领域用途内使用：不进入主 Agent 上下文，也不用于个性化推荐排序。
  return [PI_PURPOSE_STORE_EVIDENCE, PI_PURPOSE_CREATE_EVENT, PI_PURPOSE_DERIVE_MEMORY];
}

/** Goal ID = 领域 + 上下文键，与承载载荷的 goal 记忆一一对应。 */
export function piMealGoalId(goalKey: string): string {
  return PI_DOMAIN_HEALTH + ':' + PI_HEALTH_PREDICATE_GOAL + ':' + goalKey; }

export function piMealContextKey(recordId: string): string { return 'meal:' + recordId; }

/** 餐食业务记录进入公共契约的唯一构造点；记录 ID 即幂等键，重复确认不会生成重复事件。 */
export function piMealRecord(recordId: string, eatenAt: string, category: string, foods: string[],
  nutritionSources: string[], recordedAt: string, corrected: boolean): PiDomainBusinessRecord {
  const meal: PiMealPayload = { recordId: recordId, eatenAt: eatenAt, category: category, foods: foods,
    nutritionSources: nutritionSources };
  const record: PiDomainBusinessRecord = { domain: PI_DOMAIN_HEALTH,
    kind: corrected ? PI_HEALTH_RECORD_MEAL_CORRECTED : PI_HEALTH_RECORD_MEAL_LOGGED,
    recordId: piMealContextKey(recordId), revision: recordedAt, occurredAt: eatenAt, recordedAt: recordedAt,
    attributes: JSON.stringify(meal) };
  return record;
}

function parseMeal(payload: string): PiMealPayload | null {
  let raw: PiMealRaw;
  try { raw = JSON.parse(payload) as PiMealRaw; } catch (_) { return null; }
  if (raw === null || typeof raw !== 'object' || typeof raw.recordId !== 'string' || !raw.recordId.trim() ||
    typeof raw.eatenAt !== 'string' || !Number.isFinite(Date.parse(raw.eatenAt)) || typeof raw.category !== 'string' ||
    !Array.isArray(raw.foods) || raw.foods.length === 0) return null;
  const foods: string[] = [];
  for (let i = 0; i < raw.foods.length; i++) {
    if (typeof raw.foods[i] !== 'string' || !raw.foods[i].trim()) return null;
    foods.push(raw.foods[i].trim());
  }
  const sources: string[] = [];
  for (let i = 0; i < foods.length; i++) {
    sources.push(raw.nutritionSources !== undefined && typeof raw.nutritionSources[i] === 'string' ? raw.nutritionSources[i] : 'unknown');
  }
  const meal: PiMealPayload = { recordId: raw.recordId.trim(), eatenAt: raw.eatenAt, category: raw.category, foods: foods,
    nutritionSources: sources };
  return meal;
}

function mealCategoryLabel(category: string): string {
  if (category === 'breakfast') return '早餐';
  if (category === 'lunch') return '午餐';
  if (category === 'dinner') return '晚餐';
  if (category === 'late') return '夜宵';
  if (category === 'snack') return '加餐';
  return '一餐';
}

function localMinute(iso: string): string {
  const date = new Date(iso);
  const pad = (value: number): string => value.toString().padStart(2, '0');
  return date.getFullYear().toString() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate()) + ' ' +
    pad(date.getHours()) + ':' + pad(date.getMinutes());
}

const HEALTH_DEFINITION: PiDomainDefinition = { domainId: PI_DOMAIN_HEALTH, schemaVersion: PI_CONTRACT_SCHEMA_VERSION,
  eventTypes: [PI_HEALTH_MEAL_OBSERVED, PI_HEALTH_MEAL_LOGGED, PI_HEALTH_MEAL_CORRECTED, PI_HEALTH_NUTRITION_ESTIMATED,
    PI_HEALTH_PREFERENCE_EXPRESSED, PI_HEALTH_GOAL_CREATED, PI_HEALTH_GOAL_UPDATED, PI_HEALTH_GOAL_COMPLETED,
    PI_HEALTH_MEAL_PATTERN_OBSERVED],
  memoryPredicates: [PI_HEALTH_PREDICATE_MEAL, PI_HEALTH_PREDICATE_PREFERENCE, PI_HEALTH_PREDICATE_PATTERN,
    PI_HEALTH_PREDICATE_GOAL],
  sensitivity: PI_SENSITIVITY_SENSITIVE, purposes: healthPurposes() };

export class PiHealthDomain implements PiDomainAdapter {
  definition(): PiDomainDefinition { return HEALTH_DEFINITION; }

  mapBusinessRecord(record: PiDomainBusinessRecord): PiEventInput[] {
    const meal = parseMeal(record.attributes);
    if (meal === null || meal.recordId !== record.recordId.substring(5)) return piEmptyEventInputs();
    const corrected = record.kind === PI_HEALTH_RECORD_MEAL_CORRECTED;
    if (!corrected && record.kind !== PI_HEALTH_RECORD_MEAL_LOGGED) return piEmptyEventInputs();
    const input: PiEventInput = { namespace: PI_NAMESPACE_HEALTH_AGENT,
      idempotencyKey: piMealContextKey(meal.recordId),
      domain: PI_DOMAIN_HEALTH, eventType: corrected ? PI_HEALTH_MEAL_CORRECTED : PI_HEALTH_MEAL_LOGGED,
      subjectRef: PI_SUBJECT_SELF, actorRef: PI_SUBJECT_SELF,
      content: (corrected ? '用户修改了已记录的一餐：' : '用户确认记录的一餐：') + mealCategoryLabel(meal.category) + '（' +
        meal.foods.join('、') + '），' + localMinute(meal.eatenAt),
      occurredAt: meal.eatenAt, recordedAt: record.recordedAt, confidence: 1, sensitivity: PI_SENSITIVITY_SENSITIVE,
      purposes: healthPurposes(), payloadVersion: PI_CONTRACT_SCHEMA_VERSION, payload: JSON.stringify(meal),
      objectRefs: [piMealContextKey(meal.recordId)] };
    return [input];
  }

  accepts(eventType: string, payloadVersion: number): boolean {
    return HEALTH_DEFINITION.eventTypes.indexOf(eventType) >= 0 && payloadVersion === PI_CONTRACT_SCHEMA_VERSION;
  }

  coreEventType(eventType: string): string {
    return eventType === PI_HEALTH_MEAL_LOGGED || eventType === PI_HEALTH_MEAL_CORRECTED ? 'meal_recorded' : 'source_recorded';
  }

  formCandidates(event: PiDomainEvent): PiMemoryCandidateInput[] {
    const candidates: PiMemoryCandidateInput[] = [];
    if (event.subjectRef !== PI_SUBJECT_SELF) return candidates;
    if (event.eventType === PI_HEALTH_MEAL_LOGGED || event.eventType === PI_HEALTH_MEAL_CORRECTED) {
      const meal = parseMeal(event.payload);
      if (meal !== null) candidates.push(this.mealCandidate(meal, event));
      return candidates;
    }
    if (event.eventType === PI_HEALTH_PREFERENCE_EXPRESSED) {
      const statement = piParseStatement(event.payload);
      if (statement.length === 0) return candidates;
      const preference: PiMemoryCandidateInput = { memoryType: PI_MEMORY_PREFERENCE, domain: PI_DOMAIN_HEALTH,
        subjectRef: PI_SUBJECT_SELF, predicate: PI_HEALTH_PREDICATE_PREFERENCE, contextKey: PI_HEALTH_PREDICATE_PREFERENCE,
        value: statement, content: statement, formationMode: PI_FORMATION_EXPLICIT, confirmation: PI_CONFIRMATION_USER_CONFIRMED,
        confidence: event.confidence, validFrom: event.recordedAt, sensitivity: PI_SENSITIVITY_SENSITIVE,
        purposes: healthPurposes(), derivation: 'health.diet_preference/v1' };
      candidates.push(preference);
      return candidates;
    }
    if (event.eventType === PI_HEALTH_MEAL_PATTERN_OBSERVED) {
      const pattern = piParseMealPattern(event.payload);
      // 样本数量未达到注册策略时不生成规律记忆；单次餐食不会变成稳定偏好。
      if (pattern === null || pattern.sampleCount < PI_HEALTH_MIN_PATTERN_SAMPLES) return candidates;
      const candidate: PiMemoryCandidateInput = { memoryType: PI_MEMORY_PATTERN, domain: PI_DOMAIN_HEALTH,
        subjectRef: PI_SUBJECT_SELF, predicate: PI_HEALTH_PREDICATE_PATTERN,
        contextKey: PI_HEALTH_PREDICATE_PATTERN + ':' + pattern.windowEnd, value: pattern.summary,
        content: '在 ' + pattern.windowEnd + ' 之前的一段时间内，确认记录的饮食呈现：' + pattern.summary,
        formationMode: PI_FORMATION_EVIDENCE_INFERRED, confirmation: PI_CONFIRMATION_NONE, confidence: event.confidence,
        validFrom: event.recordedAt,
        validUntil: new Date(Date.parse(pattern.windowEnd) + REVIEW_WINDOW_DAYS * DAY_MS).toISOString(),
        sensitivity: PI_SENSITIVITY_SENSITIVE, purposes: healthPurposes(), derivation: 'health.meal_pattern/v1' };
      candidates.push(candidate);
      return candidates;
    }
    if (event.eventType === PI_HEALTH_GOAL_CREATED || event.eventType === PI_HEALTH_GOAL_UPDATED) {
      const goal = piParseHealthGoal(event.payload);
      if (goal === null) return candidates;
      const candidate: PiMemoryCandidateInput = { memoryType: PI_MEMORY_GOAL, domain: PI_DOMAIN_HEALTH,
        subjectRef: PI_SUBJECT_SELF, predicate: PI_HEALTH_PREDICATE_GOAL,
        contextKey: PI_HEALTH_PREDICATE_GOAL + ':' + event.idempotencyKey, value: JSON.stringify(goal),
        content: '用户确认的健康生活目标：' + goal.target + '（' + goal.period + '）', formationMode: PI_FORMATION_EXPLICIT,
        confirmation: PI_CONFIRMATION_USER_CONFIRMED, confidence: event.confidence, validFrom: event.recordedAt,
        sensitivity: PI_SENSITIVITY_SENSITIVE, purposes: healthPurposes(), derivation: 'health.goal/v1' };
      candidates.push(candidate);
    }
    return candidates;
  }

  private mealCandidate(meal: PiMealPayload, event: PiDomainEvent): PiMemoryCandidateInput {
    const estimated = meal.nutritionSources.indexOf('estimate') >= 0;
    const candidate: PiMemoryCandidateInput = { memoryType: PI_MEMORY_EPISODIC, domain: PI_DOMAIN_HEALTH,
      subjectRef: PI_SUBJECT_SELF, predicate: PI_HEALTH_PREDICATE_MEAL, contextKey: piMealContextKey(meal.recordId),
      value: JSON.stringify([meal.eatenAt, meal.category, meal.foods, estimated ? 'estimated' : 'user']),
      content: (event.eventType === PI_HEALTH_MEAL_CORRECTED ? '用户修改了已记录的一餐：' : '用户确认记录的一餐：') +
        mealCategoryLabel(meal.category) + '（' + meal.foods.join('、') + '），' + localMinute(meal.eatenAt),
      formationMode: PI_FORMATION_EXPLICIT, confirmation: PI_CONFIRMATION_USER_CONFIRMED, confidence: event.confidence,
      validFrom: event.recordedAt, sensitivity: PI_SENSITIVITY_SENSITIVE, purposes: healthPurposes(),
      derivation: 'health.meal_episodic/v1' };
    return candidate;
  }

  goalCommand(event: PiDomainEvent): PiGoalCommand | undefined {
    if (event.subjectRef !== PI_SUBJECT_SELF) return undefined;
    if (event.eventType === PI_HEALTH_GOAL_CREATED || event.eventType === PI_HEALTH_GOAL_UPDATED) {
      const goal = piParseHealthGoal(event.payload);
      if (goal === null) return undefined;
      const command: PiGoalCommand = { domain: PI_DOMAIN_HEALTH, goalId: piMealGoalId(event.idempotencyKey), action: PI_GOAL_UPSERT,
        goalKind: goal.goalKind, title: goal.target, desiredOutcome: '在 ' + goal.period + ' 内达到：' + goal.target,
        status: PI_GOAL_CONFIRMED, evidenceIds: event.evidenceIds.slice() };
      return command;
    }
    if (event.eventType === PI_HEALTH_GOAL_COMPLETED) {
      const command: PiGoalCommand = { domain: PI_DOMAIN_HEALTH, goalId: piMealGoalId(event.idempotencyKey), action: PI_GOAL_TRANSITION,
        goalKind: PI_HEALTH_PREDICATE_GOAL, title: '', desiredOutcome: '', status: PI_GOAL_COMPLETED, evidenceIds: [] };
      return command;
    }
    return undefined;
  }

  /** 餐食情景记忆作为历史长期保留；规律与目标按各自的复核窗口失效。 */
  validity(memoryType: string, event: PiDomainEvent): PiValidity {
    const validity: PiValidity = { validFrom: event.recordedAt };
    if (memoryType === PI_MEMORY_PATTERN) {
      const pattern = piParseMealPattern(event.payload);
      if (pattern !== null) {
        validity.validUntil = new Date(Date.parse(pattern.windowEnd) + REVIEW_WINDOW_DAYS * DAY_MS).toISOString();
      }
    }
    return validity;
  }

  createStrategies(): PiProactiveStrategy[] {
    return [new PiHealthPatternStrategy(), new PiHealthGoalStrategy()];
  }
}

export function piParseStatement(payload: string): string {
  let raw: PiStatementRaw;
  try { raw = JSON.parse(payload) as PiStatementRaw; } catch (_) { return ''; }
  if (raw === null || typeof raw !== 'object' || typeof raw.statement !== 'string') return '';
  return raw.statement.trim();
}

export interface PiMealPattern { sampleCount: number; windowEnd: string; summary: string; }

export function piParseMealPattern(payload: string): PiMealPattern | null {
  let raw: PiPatternRaw;
  try { raw = JSON.parse(payload) as PiPatternRaw; } catch (_) { return null; }
  if (raw === null || typeof raw !== 'object' || typeof raw.sampleCount !== 'number' || !Number.isSafeInteger(raw.sampleCount) ||
    typeof raw.windowEnd !== 'string' || !Number.isFinite(Date.parse(raw.windowEnd)) || typeof raw.summary !== 'string' ||
    !raw.summary.trim()) return null;
  const pattern: PiMealPattern = { sampleCount: raw.sampleCount, windowEnd: new Date(raw.windowEnd).toISOString(),
    summary: raw.summary.trim() };
  return pattern;
}

export function piParseHealthGoal(payload: string): PiHealthGoalPayload | null {
  let raw: PiHealthGoalRaw;
  try { raw = JSON.parse(payload) as PiHealthGoalRaw; } catch (_) { return null; }
  if (raw === null || typeof raw !== 'object' || typeof raw.goalKind !== 'string' || typeof raw.target !== 'string' ||
    !raw.target.trim() || typeof raw.period !== 'string') return null;
  const goal: PiHealthGoalPayload = { goalKind: raw.goalKind, target: raw.target.trim(), period: raw.period };
  return goal;
}

// —— Pattern-driven：基于用户确认记录的周期回顾 ——

class PiHealthPatternStrategy implements PiProactiveStrategy {
  readonly id: string = PI_HEALTH_STRATEGY_PATTERN;
  readonly kind: string = PI_STRATEGY_PATTERN;
  readonly domain: string = PI_DOMAIN_HEALTH;
  readonly version: string = '1';
  readonly mode: string = PI_STRATEGY_MODE_SHADOW;
  readonly policy: PiEvaluationPolicy = piDefaultEvaluationPolicy(PI_DOMAIN_HEALTH);

  match(trigger: PiTrigger): boolean {
    return trigger.scenarioId === 'meal' || trigger.scenarioId === PI_DOMAIN_HEALTH ||
      trigger.kind === 'meal_logged' || trigger.kind === 'time_window' || trigger.kind === 'manual_refresh';
  }

  async evaluate(context: PiTriggerContext): Promise<PiProactiveCandidate[]> {
    const candidates: PiProactiveCandidate[] = [];
    const sinceMs = Date.parse(context.now) - REVIEW_WINDOW_DAYS * DAY_MS;
    const evidenceIds: string[] = [];
    for (let i = 0; i < context.memories.length; i++) {
      const memory = context.memories[i];
      if (memory.memoryType !== PI_MEMORY_EPISODIC || memory.predicate !== PI_HEALTH_PREDICATE_MEAL) continue;
      if (Date.parse(memory.validFrom) < sinceMs) continue;
      evidenceIds.push(memory.memoryId);
    }
    if (evidenceIds.length < PI_HEALTH_MIN_PATTERN_SAMPLES) return candidates;
    const candidate = piBaseCandidate(this.id, this.kind, this.domain, context.now);
    candidate.candidateId = this.id + ':' + context.now.substring(0, 10);
    candidate.title = '看看最近的饮食记录';
    candidate.desc = '近 ' + REVIEW_WINDOW_DAYS.toString() + ' 天你确认记录了 ' + evidenceIds.length.toString() +
      ' 餐，可以让健康助手整理一份回顾。';
    candidate.reason = '基于你确认的用餐记录';
    candidate.subjectKey = 'meal_window';
    candidate.dedupeKey = 'health:meal_review:' + context.now.substring(0, 10);
    candidate.topic = 'health-meal-review';
    candidate.evidenceIds = evidenceIds.slice(0, 8);
    candidate.intentScore = 0.8;
    candidate.relevance = 0.8;
    candidate.factors.serviceValue = 0.7;
    candidate.sensitivity = PI_SENSITIVITY_SENSITIVE;
    candidate.expiresAt = new Date(Date.parse(context.now) + DAY_MS).toISOString();
    candidate.agentId = 'health';
    candidate.message = '帮我回顾一下最近几天的饮食记录';
    candidates.push(candidate);
    return candidates;
  }
}

// —— Goal-driven：已确认健康目标的回顾提醒 ——

class PiHealthGoalStrategy implements PiProactiveStrategy {
  readonly id: string = PI_HEALTH_STRATEGY_GOAL;
  readonly kind: string = PI_STRATEGY_GOAL;
  readonly domain: string = PI_DOMAIN_HEALTH;
  readonly version: string = '1';
  readonly mode: string = PI_STRATEGY_MODE_SHADOW;
  readonly policy: PiEvaluationPolicy = piDefaultEvaluationPolicy(PI_DOMAIN_HEALTH);

  match(trigger: PiTrigger): boolean {
    return trigger.scenarioId === 'meal' || trigger.scenarioId === PI_DOMAIN_HEALTH ||
      trigger.kind === 'meal_logged' || trigger.kind === 'time_window' || trigger.kind === 'manual_refresh';
  }

  async evaluate(context: PiTriggerContext): Promise<PiProactiveCandidate[]> {
    const candidates: PiProactiveCandidate[] = [];
    for (let i = 0; i < context.goals.length; i++) {
      const goal: PiGoal = context.goals[i];
      if (goal.status !== PI_GOAL_CONFIRMED && goal.status !== PI_GOAL_PLANNING && goal.status !== PI_GOAL_ACTIVE) continue;
      const candidate = piBaseCandidate(this.id, this.kind, this.domain, context.now);
      candidate.candidateId = this.id + ':' + goal.goalId;
      candidate.title = '回顾一下饮食目标';
      candidate.desc = '你设定过目标「' + goal.title + '」，可以看看最近的进展。';
      candidate.reason = '你确认过的健康目标';
      candidate.subjectKey = goal.goalId;
      candidate.dedupeKey = 'health:goal_review:' + goal.goalId;
      candidate.topic = 'health-goal-review-' + goal.goalId;
      candidate.evidenceIds = goal.evidenceIds.slice();
      candidate.intentScore = 0.8;
      candidate.relevance = 0.9;
      candidate.factors.serviceValue = 0.6;
      candidate.sensitivity = PI_SENSITIVITY_SENSITIVE;
      candidate.urgency = piClamp01(goal.targetAt === undefined ? 0.3 : 0.6);
      candidate.expiresAt = new Date(Date.parse(context.now) + DAY_MS).toISOString();
      candidate.agentId = 'health';
      candidates.push(candidate);
    }
    return candidates;
  }
}
