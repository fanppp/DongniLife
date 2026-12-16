// 旅游领域注册项（docs/PersonalIntelligenceLoopArchitecture.md §7.1）。
// 扩展点：事件类型、payload schema、记忆提炼规则、生命周期、Goal 状态机与主动触发策略。
// 本文件只依赖公共契约与确定性评分，不依赖旅游 Agent、行程存储或任何平台 API。

import { PI_CONFIRMATION_USER_CONFIRMED, PI_CONFIRMATION_USER_CORRECTED, PI_CONTRACT_SCHEMA_VERSION, PI_DOMAIN_TRAVEL,
  PI_FORMATION_EXPLICIT, PI_FORMATION_STATE_DERIVED, PI_GOAL_ABANDONED, PI_GOAL_ACTIVE, PI_GOAL_COMPLETED, PI_GOAL_CONFIRMED,
  PI_GOAL_PLANNING, PI_MEMORY_GOAL, PI_MEMORY_PREFERENCE, PI_MEMORY_STATE, PI_NAMESPACE_TRAVEL_AGENT, PI_PURPOSE_CREATE_EVENT,
  PI_PURPOSE_DERIVE_MEMORY, PI_PURPOSE_PERSONALIZE_RECOMMENDATION, PI_PURPOSE_SHARE_WITH_AGENT, PI_PURPOSE_STORE_EVIDENCE,
  PI_SENSITIVITY_PERSONAL, PI_STRATEGY_MODE_SHADOW, PI_STRATEGY_OPPORTUNITY, PI_STRATEGY_STATE, PI_SUBJECT_SELF } from '../../contracts/PiContractValues';
import { piBaseCandidate } from '../../contracts/PiContractTypes';
import type { PiEventInput, PiEvaluationPolicy, PiGoal, PiMemoryCandidateInput, PiProactiveCandidate, PiProactiveStrategy, PiTrigger, PiTriggerContext } from '../../contracts/PiContractTypes';
import { PI_GOAL_TRANSITION, PI_GOAL_UPSERT, piEmptyEventInputs } from '../PiDomainAdapter';
import type { PiDomainAdapter, PiDomainBusinessRecord, PiDomainDefinition, PiDomainEvent, PiGoalCommand, PiValidity } from '../PiDomainAdapter';
import { piClamp01, piDefaultEvaluationPolicy, piDetectIntent } from '../../proactive/PiScoring';
import type { PiIntentEvent, PiIntentPolicy } from '../../proactive/PiScoring';

export const PI_TRAVEL_CONTENT_VIEWED: string = 'travel.content_viewed';
export const PI_TRAVEL_PLACE_SEARCHED: string = 'travel.place_searched';
export const PI_TRAVEL_PLACE_SAVED: string = 'travel.place_saved';
export const PI_TRAVEL_TRANSPORT_CONSIDERED: string = 'travel.transport_considered';
export const PI_TRAVEL_BOOKING_OBSERVED: string = 'travel.booking_observed';
export const PI_TRAVEL_TRIP_PROPOSED: string = 'travel.trip_proposed';
export const PI_TRAVEL_TRIP_CONFIRMED: string = 'travel.trip_confirmed';
export const PI_TRAVEL_TRIP_CHANGED: string = 'travel.trip_changed';
export const PI_TRAVEL_TRIP_STARTED: string = 'travel.trip_started';
export const PI_TRAVEL_TRIP_COMPLETED: string = 'travel.trip_completed';
export const PI_TRAVEL_TRIP_CANCELLED: string = 'travel.trip_cancelled';
/** 用户明确表达或纠正的长期旅行偏好，例如“以后旅行都十点出门”。 */
export const PI_TRAVEL_PREFERENCE_EXPRESSED: string = 'travel.preference_expressed';

export const PI_TRAVEL_RECORD_TRIP_CONFIRMED: string = 'trip.confirmed';
export const PI_TRAVEL_RECORD_TRIP_CANCELLED: string = 'trip.cancelled';
export const PI_TRAVEL_RECORD_PREFERENCE_EXPRESSED: string = 'preference.expressed';

/** 偏好记忆的谓词前缀，后面接偏好键；同一键的新表达取代旧值。 */
export const PI_TRAVEL_PREDICATE_PREFERENCE: string = 'travel.preference.';
const PI_TRAVEL_PREFERENCE_CONTEXT_KEY: string = 'travel-preference';
const PI_TRAVEL_PREFERENCE_SOURCE_PREFIX: string = 'travel-preference:';

export const PI_TRAVEL_STRATEGY_STATE: string = 'travel.state.trip_upcoming';
export const PI_TRAVEL_STRATEGY_OPPORTUNITY: string = 'travel.opportunity.destination_intent';

export const PI_TRAVEL_PREDICATE_TRIP: string = 'travel.trip';
export const PI_TRAVEL_PREDICATE_TRIP_STATUS: string = 'travel.trip_status';

const DAY_MS: number = 24 * 60 * 60 * 1000;
const TRIP_REVIEW_WINDOW_DAYS: number = 7;
const UPCOMING_WINDOW_DAYS: number = 2;
const DESTINATION_MAX_LENGTH: number = 20;
const DATE_PATTERN: RegExp = new RegExp('^\\d{4}-\\d{2}-\\d{2}$');

export interface PiTripPayload {
  tripId: string;
  destination: string;
  startDate: string;
  endDate: string;
  bookingStatus: string;
  travelers: string[];
  interests: string[];
  constraints: string[];
  itineraryRefs: string[];
}

interface PiTripRaw { tripId?: string; destination?: string; startDate?: string; endDate?: string; bookingStatus?: string;
  travelers?: string[]; interests?: string[]; constraints?: string[]; itineraryRefs?: string[]; }
interface PiDestinationRaw { destination?: string; }
/** 用户表达的旅行偏好：偏好键、取值、给用户看的说明，以及是否为纠正。 */
export interface PiTravelPreferencePayload {
  key: string;
  value: string;
  text: string;
  corrected: boolean;
}
interface PiTravelPreferenceRaw { key?: string; value?: string; text?: string; corrected?: boolean; }

function validLocalDate(text: string): boolean {
  if (!DATE_PATTERN.test(text)) return false;
  const parsed = new Date(text + 'T00:00:00');
  if (!Number.isFinite(parsed.getTime())) return false;
  const month = (parsed.getMonth() + 1).toString().padStart(2, '0');
  const day = parsed.getDate().toString().padStart(2, '0');
  return parsed.getFullYear().toString() + '-' + month + '-' + day === text;
}

function stringList(raw: string[] | undefined): string[] {
  const values: string[] = [];
  if (raw === undefined) return values;
  for (let i = 0; i < raw.length; i++) {
    if (typeof raw[i] === 'string' && raw[i].trim().length > 0) values.push(raw[i].trim());
  }
  return values;
}

function startOfLocalDayIso(date: string): string {
  return new Date(date + 'T00:00:00').toISOString();
}

function endOfLocalDayIso(date: string): string {
  return new Date(date + 'T23:59:59.999').toISOString();
}

function travelPurposes(): string[] {
  return [PI_PURPOSE_STORE_EVIDENCE, PI_PURPOSE_CREATE_EVENT, PI_PURPOSE_DERIVE_MEMORY,
    PI_PURPOSE_PERSONALIZE_RECOMMENDATION, PI_PURPOSE_SHARE_WITH_AGENT];
}

/** Goal ID = 领域 + 上下文键，与承载载荷的 goal 记忆一一对应。 */
export function piTripGoalId(tripId: string): string { return PI_DOMAIN_TRAVEL + ':' + piTripContextKey(tripId); }

export function piTripContextKey(tripId: string): string { return 'trip:' + tripId; }

export function piTripCancelledKey(tripId: string): string { return 'trip-cancelled:' + tripId; }

/** 用户确认的行程 payload 的中立构造点；旅游 Agent 工具与分享链路都经这里进入公共契约。 */
export function piTripConfirmedRecord(tripId: string, destination: string, startDate: string, endDate: string,
  occurredAt: string, recordedAt: string): PiDomainBusinessRecord {
  const trip: PiTripPayload = { tripId: tripId, destination: destination, startDate: startDate, endDate: endDate,
    bookingStatus: 'confirmed', travelers: [], interests: [], constraints: [], itineraryRefs: [] };
  const record: PiDomainBusinessRecord = { domain: PI_DOMAIN_TRAVEL, kind: PI_TRAVEL_RECORD_TRIP_CONFIRMED,
    recordId: piTripContextKey(tripId),
    revision: recordedAt, occurredAt: occurredAt, recordedAt: recordedAt, attributes: JSON.stringify(trip) };
  return record;
}

export function piTripCancelledRecord(tripId: string, destination: string, startDate: string, endDate: string,
  occurredAt: string): PiDomainBusinessRecord {
  const record: PiDomainBusinessRecord = { domain: PI_DOMAIN_TRAVEL, kind: PI_TRAVEL_RECORD_TRIP_CANCELLED,
    recordId: piTripContextKey(tripId),
    revision: occurredAt, occurredAt: occurredAt, recordedAt: occurredAt, attributes: JSON.stringify({ tripId: tripId,
    destination: destination, startDate: startDate, endDate: endDate } as PiTripRaw) };
  return record;
}

/** 偏好键对应的来源键：同一键的新表达覆盖旧来源，旧值随之退出有效记忆。 */
export function piTravelPreferenceSourceKey(key: string): string {
  return PI_TRAVEL_PREFERENCE_SOURCE_PREFIX + key;
}

/** 用户表达或纠正旅行偏好的中立构造点；旅游 Agent 的偏好工具经这里进入公共契约。 */
export function piTravelPreferenceRecord(key: string, value: string, text: string, corrected: boolean,
  occurredAt: string): PiDomainBusinessRecord {
  const preference: PiTravelPreferencePayload = { key: key, value: value, text: text, corrected: corrected };
  const record: PiDomainBusinessRecord = { domain: PI_DOMAIN_TRAVEL, kind: PI_TRAVEL_RECORD_PREFERENCE_EXPRESSED,
    recordId: piTravelPreferenceSourceKey(key), revision: occurredAt, occurredAt: occurredAt, recordedAt: occurredAt,
    attributes: JSON.stringify(preference) };
  return record;
}

/** 逐字段校验偏好表达；键或内容缺失时返回 null，不形成记忆。 */
export function piParseTravelPreference(payload: string): PiTravelPreferencePayload | null {
  let raw: PiTravelPreferenceRaw;
  try { raw = JSON.parse(payload) as PiTravelPreferenceRaw; } catch (_) { return null; }
  if (raw === null || typeof raw !== 'object') return null;
  const key = typeof raw.key === 'string' ? raw.key.trim() : '';
  const value = typeof raw.value === 'string' ? raw.value.trim() : '';
  const text = typeof raw.text === 'string' ? raw.text.trim() : '';
  if (key.length === 0 || value.length === 0 || text.length === 0) return null;
  const preference: PiTravelPreferencePayload = { key: key, value: value, text: text, corrected: raw.corrected === true };
  return preference;
}

/** 逐字段校验行程 payload；任何缺失或非法字段都返回 null，调用方不得把它写入 active Memory。 */
export function piParseTripPayload(payload: string): PiTripPayload | null {
  let raw: PiTripRaw;
  try { raw = JSON.parse(payload) as PiTripRaw; } catch (_) { return null; }
  if (raw === null || typeof raw !== 'object') return null;
  if (typeof raw.tripId !== 'string' || !raw.tripId.trim() || typeof raw.destination !== 'string' ||
    !raw.destination.trim() || raw.destination.length > DESTINATION_MAX_LENGTH || typeof raw.startDate !== 'string' ||
    typeof raw.endDate !== 'string' || !validLocalDate(raw.startDate) || !validLocalDate(raw.endDate) ||
    raw.endDate < raw.startDate) return null;
  const trip: PiTripPayload = { tripId: raw.tripId.trim(), destination: raw.destination.trim(),
    startDate: raw.startDate, endDate: raw.endDate,
    bookingStatus: typeof raw.bookingStatus === 'string' ? raw.bookingStatus : 'confirmed',
    travelers: stringList(raw.travelers), interests: stringList(raw.interests), constraints: stringList(raw.constraints),
    itineraryRefs: stringList(raw.itineraryRefs) };
  return trip;
}

function tripEvent(record: PiDomainBusinessRecord, trip: PiTripPayload, eventType: string, content: string,
  idempotencyKey: string): PiEventInput {
  const input: PiEventInput = { namespace: PI_NAMESPACE_TRAVEL_AGENT, idempotencyKey: idempotencyKey,
    domain: PI_DOMAIN_TRAVEL, eventType: eventType, subjectRef: PI_SUBJECT_SELF, actorRef: PI_SUBJECT_SELF,
    content: content, occurredAt: record.occurredAt, recordedAt: record.recordedAt, confidence: 1,
    sensitivity: PI_SENSITIVITY_PERSONAL, purposes: travelPurposes(),
    payloadVersion: PI_CONTRACT_SCHEMA_VERSION, payload: JSON.stringify(trip), objectRefs: [piTripContextKey(trip.tripId)] };
  return input;
}

const TRAVEL_DEFINITION: PiDomainDefinition = { domainId: PI_DOMAIN_TRAVEL, schemaVersion: PI_CONTRACT_SCHEMA_VERSION,
  eventTypes: [PI_TRAVEL_CONTENT_VIEWED, PI_TRAVEL_PLACE_SEARCHED, PI_TRAVEL_PLACE_SAVED, PI_TRAVEL_TRANSPORT_CONSIDERED,
    PI_TRAVEL_BOOKING_OBSERVED, PI_TRAVEL_TRIP_PROPOSED, PI_TRAVEL_TRIP_CONFIRMED, PI_TRAVEL_TRIP_CHANGED,
    PI_TRAVEL_TRIP_STARTED, PI_TRAVEL_TRIP_COMPLETED, PI_TRAVEL_TRIP_CANCELLED, PI_TRAVEL_PREFERENCE_EXPRESSED],
  memoryPredicates: [PI_TRAVEL_PREDICATE_TRIP, PI_TRAVEL_PREDICATE_TRIP_STATUS, PI_TRAVEL_PREDICATE_PREFERENCE],
  sensitivity: PI_SENSITIVITY_PERSONAL, purposes: travelPurposes() };

function piTripIdOfEvent(event: PiDomainEvent): string {
  for (let i = 0; i < event.objectRefs.length; i++) {
    if (event.objectRefs[i].startsWith('trip:')) return event.objectRefs[i].substring(5);
  }
  return event.idempotencyKey.startsWith('trip:') ? event.idempotencyKey.substring(5) : '';
}

/**
 * Goal 的结构化载荷由对应的 goal 记忆承载：value = [目的地, 开始日期, 结束日期]，contextKey = trip:<行程 ID>。
 * 状态机只保存状态与时间，不复制一份行程事实。
 */
export function piTripOfGoal(goal: PiGoal): PiTripPayload | null {
  if (!goal.contextKey.startsWith('trip:')) return null;
  let values: string[];
  try { values = JSON.parse(goal.payload) as string[]; } catch (_) { return null; }
  if (!Array.isArray(values) || values.length !== 3 || typeof values[0] !== 'string' ||
    typeof values[1] !== 'string' || typeof values[2] !== 'string') return null;
  const trip: PiTripRaw = { tripId: goal.contextKey.substring(5), destination: values[0], startDate: values[1],
    endDate: values[2] };
  return piParseTripPayload(JSON.stringify(trip));
}

export class PiTravelDomain implements PiDomainAdapter {
  definition(): PiDomainDefinition { return TRAVEL_DEFINITION; }

  mapBusinessRecord(record: PiDomainBusinessRecord): PiEventInput[] {
    if (record.kind === PI_TRAVEL_RECORD_PREFERENCE_EXPRESSED) {
      const preference = piParseTravelPreference(record.attributes);
      if (preference === null) return piEmptyEventInputs();
      const sourceKey = piTravelPreferenceSourceKey(preference.key);
      const input: PiEventInput = { namespace: PI_NAMESPACE_TRAVEL_AGENT, idempotencyKey: sourceKey,
        domain: PI_DOMAIN_TRAVEL, eventType: PI_TRAVEL_PREFERENCE_EXPRESSED, subjectRef: PI_SUBJECT_SELF, actorRef: PI_SUBJECT_SELF,
        content: preference.text, occurredAt: record.occurredAt, recordedAt: record.recordedAt, confidence: 1,
        sensitivity: PI_SENSITIVITY_PERSONAL, purposes: travelPurposes(),
        payloadVersion: PI_CONTRACT_SCHEMA_VERSION, payload: JSON.stringify(preference), objectRefs: [sourceKey] };
      return [input];
    }
    const trip = piParseTripPayload(record.attributes);
    if (trip === null) return piEmptyEventInputs();
    if (record.kind === PI_TRAVEL_RECORD_TRIP_CONFIRMED) {
      return [tripEvent(record, trip, PI_TRAVEL_TRIP_CONFIRMED,
        '已确认行程：前往' + trip.destination + '，' + trip.startDate + ' 至 ' + trip.endDate, piTripContextKey(trip.tripId))];
    }
    if (record.kind === PI_TRAVEL_RECORD_TRIP_CANCELLED) {
      // 取消事件使用独立的幂等键：先迁移 Goal 状态，再由调用方撤回原确认来源。
      return [tripEvent(record, trip, PI_TRAVEL_TRIP_CANCELLED,
        '已取消行程：前往' + trip.destination + '，' + trip.startDate + ' 至 ' + trip.endDate, piTripCancelledKey(trip.tripId))];
    }
    return piEmptyEventInputs();
  }

  accepts(eventType: string, payloadVersion: number): boolean {
    return TRAVEL_DEFINITION.eventTypes.indexOf(eventType) >= 0 && payloadVersion === PI_CONTRACT_SCHEMA_VERSION;
  }

  coreEventType(eventType: string): string {
    if (eventType === PI_TRAVEL_TRIP_CONFIRMED || eventType === PI_TRAVEL_TRIP_CHANGED) return 'trip_created';
    if (eventType === PI_TRAVEL_TRIP_STARTED) return 'trip_started';
    if (eventType === PI_TRAVEL_TRIP_COMPLETED) return 'trip_completed';
    return 'source_recorded';
  }

  /** 单次浏览或搜索只保留为行为事件；用户确认的行程与明确表达的偏好才形成记忆。 */
  formCandidates(event: PiDomainEvent): PiMemoryCandidateInput[] {
    const candidates: PiMemoryCandidateInput[] = [];
    if (event.subjectRef !== PI_SUBJECT_SELF) return candidates;
    if (event.eventType === PI_TRAVEL_PREFERENCE_EXPRESSED) {
      const preference = piParseTravelPreference(event.payload);
      if (preference === null) return candidates;
      const validity = this.validity(PI_MEMORY_PREFERENCE, event);
      // 纠正携带用户的明确表达，优先于此前推断或确认的旧值；同一偏好键只保留一个当前值。
      const expressed: PiMemoryCandidateInput = { memoryType: PI_MEMORY_PREFERENCE, domain: PI_DOMAIN_TRAVEL,
        subjectRef: PI_SUBJECT_SELF, predicate: PI_TRAVEL_PREDICATE_PREFERENCE + preference.key,
        contextKey: PI_TRAVEL_PREFERENCE_CONTEXT_KEY, value: preference.value, content: preference.text,
        formationMode: PI_FORMATION_EXPLICIT, confirmation: preference.corrected ? PI_CONFIRMATION_USER_CORRECTED :
          PI_CONFIRMATION_USER_CONFIRMED, confidence: event.confidence,
        validFrom: validity.validFrom, validUntil: validity.validUntil, sensitivity: PI_SENSITIVITY_PERSONAL,
        purposes: travelPurposes(), derivation: 'travel.preference/v1' };
      candidates.push(expressed);
      return candidates;
    }
    if (event.eventType !== PI_TRAVEL_TRIP_CONFIRMED && event.eventType !== PI_TRAVEL_TRIP_CHANGED) return candidates;
    const trip = piParseTripPayload(event.payload);
    if (trip === null) return candidates;
    const validity = this.validity(PI_MEMORY_GOAL, event);
    const contextKey = piTripContextKey(trip.tripId);
    const goal: PiMemoryCandidateInput = { memoryType: PI_MEMORY_GOAL, domain: PI_DOMAIN_TRAVEL, subjectRef: PI_SUBJECT_SELF,
      predicate: PI_TRAVEL_PREDICATE_TRIP, contextKey: contextKey,
      value: JSON.stringify([trip.destination, trip.startDate, trip.endDate]),
      content: '计划前往' + trip.destination + '旅行（' + trip.startDate + ' 至 ' + trip.endDate + '）',
      formationMode: PI_FORMATION_EXPLICIT, confirmation: PI_CONFIRMATION_USER_CONFIRMED, confidence: event.confidence,
      validFrom: validity.validFrom, validUntil: validity.validUntil, sensitivity: PI_SENSITIVITY_PERSONAL,
      purposes: travelPurposes(), derivation: 'travel.trip_goal/v1' };
    candidates.push(goal);
    const state: PiMemoryCandidateInput = { memoryType: PI_MEMORY_STATE, domain: PI_DOMAIN_TRAVEL, subjectRef: PI_SUBJECT_SELF,
      predicate: PI_TRAVEL_PREDICATE_TRIP_STATUS, contextKey: contextKey, value: 'confirmed',
      content: '已确认前往' + trip.destination + '的行程，日期为 ' + trip.startDate + ' 至 ' + trip.endDate,
      formationMode: PI_FORMATION_STATE_DERIVED, confirmation: PI_CONFIRMATION_USER_CONFIRMED, confidence: event.confidence,
      validFrom: validity.validFrom, validUntil: validity.validUntil, sensitivity: PI_SENSITIVITY_PERSONAL,
      purposes: travelPurposes(), derivation: 'travel.trip_state/v1' };
    candidates.push(state);
    return candidates;
  }

  goalCommand(event: PiDomainEvent): PiGoalCommand | undefined {
    if (event.subjectRef !== PI_SUBJECT_SELF) return undefined;
    if (event.eventType === PI_TRAVEL_TRIP_CONFIRMED || event.eventType === PI_TRAVEL_TRIP_CHANGED) {
      const trip = piParseTripPayload(event.payload);
      if (trip === null) return undefined;
      const command: PiGoalCommand = { domain: PI_DOMAIN_TRAVEL, goalId: piTripGoalId(trip.tripId), action: PI_GOAL_UPSERT,
        goalKind: PI_TRAVEL_PREDICATE_TRIP, title: '前往' + trip.destination + '的旅行',
        desiredOutcome: '完成 ' + trip.startDate + ' 至 ' + trip.endDate + ' 前往 ' + trip.destination + ' 的旅行',
        status: PI_GOAL_CONFIRMED, startAt: startOfLocalDayIso(trip.startDate), targetAt: endOfLocalDayIso(trip.endDate),
        evidenceIds: event.evidenceIds.slice() };
      return command;
    }
    const transition: PiGoalCommand = { domain: PI_DOMAIN_TRAVEL, goalId: '', action: PI_GOAL_TRANSITION, goalKind: PI_TRAVEL_PREDICATE_TRIP,
      title: '', desiredOutcome: '', status: PI_GOAL_ACTIVE, evidenceIds: [] };
    if (event.eventType === PI_TRAVEL_TRIP_CANCELLED) {
      const trip = piParseTripPayload(event.payload);
      const tripId = trip === null ? piTripIdOfEvent(event) : trip.tripId;
      if (!tripId.trim()) return undefined;
      transition.goalId = piTripGoalId(tripId);
      transition.status = PI_GOAL_ABANDONED;
      return transition;
    }
    if (event.eventType === PI_TRAVEL_TRIP_STARTED || event.eventType === PI_TRAVEL_TRIP_COMPLETED) {
      const tripId = piTripIdOfEvent(event);
      if (!tripId.trim()) return undefined;
      transition.goalId = piTripGoalId(tripId);
      transition.status = event.eventType === PI_TRAVEL_TRIP_STARTED ? PI_GOAL_ACTIVE : PI_GOAL_COMPLETED;
      return transition;
    }
    return undefined;
  }

  /** 已确认行程有效至行程结束加回访窗口；其余记忆长期有效。 */
  validity(memoryType: string, event: PiDomainEvent): PiValidity {
    const validity: PiValidity = { validFrom: event.recordedAt };
    if (memoryType === PI_MEMORY_GOAL || memoryType === PI_MEMORY_STATE) {
      const trip = piParseTripPayload(event.payload);
      if (trip !== null) {
        validity.validUntil = new Date(Date.parse(endOfLocalDayIso(trip.endDate)) + TRIP_REVIEW_WINDOW_DAYS * DAY_MS).toISOString();
      }
    }
    return validity;
  }

  createStrategies(): PiProactiveStrategy[] {
    return [new PiTravelStateStrategy(), new PiTravelOpportunityStrategy()];
  }
}

// —— State-driven：已确认行程临近 ——

class PiTravelStateStrategy implements PiProactiveStrategy {
  readonly id: string = PI_TRAVEL_STRATEGY_STATE;
  readonly kind: string = PI_STRATEGY_STATE;
  readonly domain: string = PI_DOMAIN_TRAVEL;
  readonly version: string = '1';
  readonly mode: string = PI_STRATEGY_MODE_SHADOW;
  readonly policy: PiEvaluationPolicy = piDefaultEvaluationPolicy(PI_DOMAIN_TRAVEL);

  match(trigger: PiTrigger): boolean {
    return trigger.scenarioId === PI_DOMAIN_TRAVEL || trigger.scenarioId === 'trip' ||
      trigger.kind === 'trip_planned' || trigger.kind === 'location_fence' || trigger.kind === 'manual_refresh';
  }

  async evaluate(context: PiTriggerContext): Promise<PiProactiveCandidate[]> {
    const candidates: PiProactiveCandidate[] = [];
    const nowMs = Date.parse(context.now);
    for (let i = 0; i < context.goals.length; i++) {
      const goal = context.goals[i];
      if (goal.status !== PI_GOAL_CONFIRMED && goal.status !== PI_GOAL_PLANNING && goal.status !== PI_GOAL_ACTIVE) continue;
      const start = goal.startAt;
      if (start === undefined) continue;
      const days = (Date.parse(start) - nowMs) / DAY_MS;
      if (days < 0 || days > UPCOMING_WINDOW_DAYS) continue;
      const trip = piTripOfGoal(goal);
      if (trip === null) continue;
      const candidate = piBaseCandidate(this.id, this.kind, this.domain, context.now);
      candidate.candidateId = this.id + ':' + trip.tripId;
      candidate.title = days < 1 ? '出发去' + trip.destination : '明天出发去' + trip.destination;
      candidate.desc = '行程 ' + trip.startDate + ' 至 ' + trip.endDate + '，出发前可以把证件和行李再过一遍。';
      candidate.reason = '你保存的行程即将出发';
      candidate.subjectKey = trip.tripId;
      candidate.dedupeKey = 'travel:pre_trip:' + trip.tripId;
      candidate.topic = 'trip-pre-' + trip.tripId;
      candidate.evidenceIds = goal.evidenceIds.slice();
      candidate.urgency = piClamp01(days < 1 ? 1 : 0.6);
      candidate.expiresAt = new Date(Date.parse(endOfLocalDayIso(trip.startDate)) + 1).toISOString();
      candidate.agentId = 'travel';
      candidate.message = '帮我检查前往' + trip.destination + '的行前准备';
      candidates.push(candidate);
    }
    return candidates;
  }
}

// —— Opportunity-driven：多类行为聚合出的潜在目的地 ——

function piTravelIntentPolicy(): PiIntentPolicy {
  const weights: Record<string, number> = { 'travel.content_viewed': 0.6, 'travel.place_searched': 1,
    'travel.place_saved': 1.4, 'travel.transport_considered': 1.2, 'travel.booking_observed': 1.6 };
  const policy: PiIntentPolicy = { weights: weights, halfLifeDays: 7, windowDays: 14, minEvents: 3, minEventTypes: 2,
    scale: 3, conflictPenalty: 0.5, conflictTypes: [PI_TRAVEL_TRIP_CANCELLED] };
  return policy;
}

function piDestinationOfEvent(payload: string): string {
  let raw: PiDestinationRaw;
  try { raw = JSON.parse(payload) as PiDestinationRaw; } catch (_) { return ''; }
  if (raw === null || typeof raw !== 'object' || typeof raw.destination !== 'string') return '';
  return raw.destination.trim().toLowerCase();
}

class PiTravelOpportunityStrategy implements PiProactiveStrategy {
  readonly id: string = PI_TRAVEL_STRATEGY_OPPORTUNITY;
  readonly kind: string = PI_STRATEGY_OPPORTUNITY;
  readonly domain: string = PI_DOMAIN_TRAVEL;
  readonly version: string = '1';
  readonly mode: string = PI_STRATEGY_MODE_SHADOW;
  readonly policy: PiEvaluationPolicy = piDefaultEvaluationPolicy(PI_DOMAIN_TRAVEL);
  private readonly intent: PiIntentPolicy = piTravelIntentPolicy();

  constructor() {
    this.policy.minIntent = 0.5;
    this.policy.minUtility = 0.3;
  }

  match(trigger: PiTrigger): boolean {
    return trigger.scenarioId === PI_DOMAIN_TRAVEL || trigger.scenarioId === 'trip' ||
      trigger.kind === 'trip_planned' || trigger.kind === 'location_fence' || trigger.kind === 'manual_refresh';
  }

  async evaluate(context: PiTriggerContext): Promise<PiProactiveCandidate[]> {
    const candidates: PiProactiveCandidate[] = [];
    const events: PiIntentEvent[] = [];
    for (let i = 0; i < context.events.length; i++) {
      const event = context.events[i];
      if (this.intent.weights[event.eventType] === undefined) continue;
      const destination = piDestinationOfEvent(event.payload);
      if (destination.length === 0) continue;
      events.push({ eventId: event.eventId, eventType: event.eventType, entityKey: destination, occurredAt: event.occurredAt,
        confidence: event.confidence, subjectRef: event.subjectRef });
    }
    const outcomes = piDetectIntent(events, this.intent, context.now);
    for (let i = 0; i < outcomes.length; i++) {
      const outcome = outcomes[i];
      if (outcome.score < this.policy.minIntent) continue;
      const candidate = piBaseCandidate(this.id, this.kind, this.domain, context.now);
      candidate.candidateId = this.id + ':' + outcome.entityKey;
      candidate.title = '要开始规划去' + outcome.entityKey + '的旅行吗？';
      candidate.desc = '你最近多次关注' + outcome.entityKey + '，可以让旅游助手先整理一份计划。';
      candidate.reason = '近期的浏览和搜索记录';
      candidate.subjectKey = outcome.entityKey;
      candidate.dedupeKey = 'travel:plan_invite:' + outcome.entityKey;
      candidate.topic = 'travel-plan-invite-' + outcome.entityKey;
      candidate.evidenceIds = outcome.eventIds.slice();
      candidate.intentScore = outcome.score;
      candidate.relevance = 0.8;
      candidate.factors.serviceValue = 0.7;
      candidate.expiresAt = new Date(Date.parse(context.now) + 3 * DAY_MS).toISOString();
      candidate.agentId = 'travel';
      candidate.message = '我想去' + outcome.entityKey + '旅行，帮我做一个旅行计划';
      candidates.push(candidate);
    }
    return candidates;
  }
}
