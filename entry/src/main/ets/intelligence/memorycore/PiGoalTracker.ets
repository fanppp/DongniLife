// Goal Tracker（docs/PersonalIntelligenceLoopArchitecture.md §5.5 / §8.1）。
// Goal 是 goal 类型记忆的结构化扩展：状态机落在本模块，行程、目标等载荷仍由对应的 goal 记忆承载，
// 不另设与 Memory 不一致的事实来源。行为推测出的意图不会进入这里，只有用户确认的事件才建立正式状态机。
// 状态与迁移使用 PersonalIntelligence HAR 的 LifePlan 服务：版本化、证据校验与非法迁移拒绝由 HAR 负责。
// 目标放弃或业务记录删除后，由 Data Core 撤回对应来源，HAR 随之失效该来源派生的 Goal 与 State 记忆。

import { CORE_SCHEMA_VERSION, createSqlLifePlanService } from '@personal-intelligence/core';
import type { LifePlanAccess, LifePlanAccessAction, LifePlanDto, LifePlanEvidenceAccess, LifePlanService,
  PlanStatus, PlanType, SqlDatabase, SqlSession, SqlValue } from '@personal-intelligence/core';
import { PI_GOAL_ABANDONED, PI_GOAL_ACTIVE, PI_GOAL_CANDIDATE, PI_GOAL_COMPLETED, PI_GOAL_CONFIRMED, PI_GOAL_EXPIRED,
  PI_GOAL_PLANNING, PI_MEMORY_GOAL } from '../contracts/PiContractValues';
import type { PiEventInput, PiGoal } from '../contracts/PiContractTypes';
import { PiDomainRegistry, PI_GOAL_UPSERT } from '../domains/PiDomainAdapter';
import type { PiDomainEvent, PiGoalCommand } from '../domains/PiDomainAdapter';
import type { PiDataCoreHooks } from '../datacore/PiDataCoreService';
import { PiMemoryReadModel } from './PiMemoryReadModel';

/** HAR 未公开导出的 LifePlan 快照的最小只读视图；写入一律经由 LifePlanService。 */
interface PiPlanSnapshot { id: string; domain: string; type: string; title: string; goal: string; status: string;
  startAt?: string; endAt?: string; evidenceIds: string[]; updatedAt: string; }
interface PiPlanRow { snapshot: string; version: number; }
interface PiValidSourceRow { id: string; }
interface PiPlanIdentityDto { schemaVersion: number; userId: string; id: string; }

const DAY_MS: number = 24 * 60 * 60 * 1000;
/** 结束时间后的回访窗口：超过后目标过期。 */
const GOAL_REVIEW_WINDOW_DAYS: number = 7;
const TERMINAL_PLAN_STATUSES: string[] = ['completed', 'cancelled', 'expired'];
const PROCESSED_SOURCE: string = 'processed';

export function piPlanStatusOf(goalStatus: string): string {
  if (goalStatus === PI_GOAL_CANDIDATE) return 'idea';
  if (goalStatus === PI_GOAL_CONFIRMED) return 'confirmed';
  if (goalStatus === PI_GOAL_PLANNING) return 'preparing';
  if (goalStatus === PI_GOAL_ACTIVE) return 'in_progress';
  if (goalStatus === PI_GOAL_COMPLETED) return 'completed';
  if (goalStatus === PI_GOAL_ABANDONED) return 'cancelled';
  return 'expired';
}

export function piGoalStatusOf(planStatus: string): string {
  if (planStatus === 'idea') return PI_GOAL_CANDIDATE;
  if (planStatus === 'confirmed') return PI_GOAL_CONFIRMED;
  if (planStatus === 'preparing') return PI_GOAL_PLANNING;
  if (planStatus === 'in_progress') return PI_GOAL_ACTIVE;
  if (planStatus === 'completed') return PI_GOAL_COMPLETED;
  if (planStatus === 'cancelled') return PI_GOAL_ABANDONED;
  return PI_GOAL_EXPIRED;
}

/** 与 HAR LifePlan 的合法迁移表一致；终态不可再迁移。 */
export function piCanTransition(from: string, to: string): boolean {
  if (TERMINAL_PLAN_STATUSES.indexOf(from) >= 0 || from === to) return false;
  if (from === 'idea') return to === 'confirmed' || to === 'cancelled' || to === 'expired';
  if (from === 'confirmed' || from === 'preparing') {
    return to === 'preparing' || to === 'in_progress' || to === 'cancelled' || to === 'expired';
  }
  return to === 'completed' || to === 'cancelled' || to === 'expired';
}

export function piPlanTypeOf(domain: string): string {
  return domain === 'travel' || domain === 'health' || domain === 'work' ? domain : 'personal';
}

function piParsePlan(snapshot: string): PiPlanSnapshot | null {
  let parsed: PiPlanSnapshot;
  try { parsed = JSON.parse(snapshot) as PiPlanSnapshot; } catch (_) { return null; }
  if (parsed === null || typeof parsed !== 'object' || typeof parsed.id !== 'string' || !parsed.id.trim() ||
    typeof parsed.domain !== 'string' || typeof parsed.status !== 'string' || !Array.isArray(parsed.evidenceIds)) return null;
  return parsed;
}

function piSourcePlaceholders(ids: string[]): string {
  let text = '';
  for (let i = 0; i < ids.length; i++) text += (i === 0 ? '' : ',') + '?';
  return text;
}

export class PiGoalTracker implements PiDataCoreHooks {
  private readonly db: SqlDatabase;
  private readonly plans: LifePlanService;
  private readonly userId: string;
  private readonly registry: PiDomainRegistry;
  private readonly readModel: PiMemoryReadModel;
  private readonly warn: (message: string) => void;
  private readonly clock: () => string;

  constructor(db: SqlDatabase, plans: LifePlanService, userId: string, registry: PiDomainRegistry,
    clock: () => string, warn: (message: string) => void = (): void => {}) {
    this.db = db; this.plans = plans; this.userId = userId; this.registry = registry;
    this.readModel = new PiMemoryReadModel(db, registry);
    this.clock = clock; this.warn = warn;
  }

  /** HAR LifePlan 服务的身份与证据校验：每次读写都重新确认当前会话，证据必须是本人仍有效的来源。 */
  static async openPlans(db: SqlDatabase, userId: string, authorize: (userId: string) => void): Promise<LifePlanService> {
    const access: LifePlanAccess = { allowed: async (_tx: SqlSession, user: string, _planId: string,
      _action: LifePlanAccessAction): Promise<boolean> => { authorize(user); return true; } };
    const evidence: LifePlanEvidenceAccess = { valid: async (tx: SqlSession, user: string, ids: string[]): Promise<boolean> => {
      authorize(user);
      if (ids.length === 0) return false;
      const params: SqlValue[] = [user, PROCESSED_SOURCE];
      for (let i = 0; i < ids.length; i++) params.push(ids[i]);
      const rows = await tx.query<PiValidSourceRow>('SELECT id FROM pi_sources WHERE user_id = ? AND status = ? ' +
        'AND id IN (' + piSourcePlaceholders(ids) + ')', params);
      return rows.length === ids.length;
    } };
    return createSqlLifePlanService(db, access, evidence);
  }

  /** Data Core 发布事件后的钩子：由领域决定该事件对应哪一条 Goal 指令。 */
  async eventsPublished(events: PiEventInput[], sourceIds: string[]): Promise<void> {
    for (let i = 0; i < events.length; i++) {
      const adapter = this.registry.forDomain(events[i].domain);
      if (adapter === undefined) continue;
      const sourceId = i < sourceIds.length ? sourceIds[i] : '';
      if (!sourceId) continue;
      const command = adapter.goalCommand(this.domainEvent(events[i], sourceId));
      if (command !== undefined) await this.apply(command);
    }
  }

  async sourceRetracted(_namespace: string, _key: string): Promise<void> { return Promise.resolve(); }

  /** 应用领域给出的 Goal 指令。从未确认过的目标不因迁移指令而建立状态机。 */
  async apply(command: PiGoalCommand): Promise<void> {
    const existing = await this.current(command.goalId);
    if (command.action === PI_GOAL_UPSERT) {
      if (command.evidenceIds.length === 0) return;
      if (existing === undefined) {
        const dto: LifePlanDto = { schemaVersion: CORE_SCHEMA_VERSION, id: command.goalId, userId: this.userId,
          type: piPlanTypeOf(command.domain) as PlanType, domain: command.domain, title: command.title,
          goal: command.desiredOutcome, status: piPlanStatusOf(command.status) as PlanStatus, startAt: command.startAt,
          endAt: command.targetAt, items: [], evidenceIds: command.evidenceIds.slice(), updatedAt: this.clock() };
        try { await this.plans.create(dto); }
        catch (error) { this.warn('PersonalIntelligence goal was not created: ' + command.goalId); }
        return;
      }
      await this.transition(existing, piPlanStatusOf(command.status));
      return;
    }
    if (existing !== undefined) await this.transition(existing, piPlanStatusOf(command.status));
  }

  /** 按时间推进状态：开始时间到达即进入进行中；结束后的回访窗口过去即过期。完成只接受明确事件。 */
  async reconcile(now: string): Promise<number> {
    const rows = await this.db.query<PiPlanRow>('SELECT snapshot, version FROM pi_life_plans WHERE user_id = ?', [this.userId]);
    let changed = 0;
    const nowMs = Date.parse(now);
    for (let i = 0; i < rows.length; i++) {
      const snapshot = piParsePlan(rows[i].snapshot);
      if (snapshot === null || TERMINAL_PLAN_STATUSES.indexOf(snapshot.status) >= 0) continue;
      if (snapshot.endAt !== undefined && Date.parse(snapshot.endAt) + GOAL_REVIEW_WINDOW_DAYS * DAY_MS < nowMs) {
        await this.transitionVersioned(snapshot, 'expired');
        changed += 1;
        continue;
      }
      if (snapshot.startAt !== undefined && Date.parse(snapshot.startAt) <= nowMs &&
        (snapshot.status === 'confirmed' || snapshot.status === 'preparing')) {
        await this.transitionVersioned(snapshot, 'in_progress');
        changed += 1;
      }
    }
    return changed;
  }

  /** 某领域的正式 Goal；证据已失效的目标不再暴露。 */
  async goals(domain: string): Promise<PiGoal[]> {
    const goals: PiGoal[] = [];
    const rows = await this.db.query<PiPlanRow>('SELECT snapshot, version FROM pi_life_plans WHERE user_id = ?', [this.userId]);
    const memories = await this.readModel.activeRecords(this.userId, domain);
    for (let i = 0; i < rows.length; i++) {
      const snapshot = piParsePlan(rows[i].snapshot);
      if (snapshot === null || snapshot.domain !== domain) continue;
      if (!await this.evidenceValid(snapshot.evidenceIds)) continue;
      const contextKey = snapshot.id.startsWith(domain + ':') ? snapshot.id.substring(domain.length + 1) : '';
      let payload = '';
      for (let j = 0; j < memories.length; j++) {
        if (memories[j].memoryType === PI_MEMORY_GOAL && memories[j].contextKey === contextKey) payload = memories[j].value;
      }
      const goal: PiGoal = { goalId: snapshot.id, domain: snapshot.domain, goalKind: snapshot.type, title: snapshot.title,
        desiredOutcome: snapshot.goal, status: piGoalStatusOf(snapshot.status), startAt: snapshot.startAt,
        targetAt: snapshot.endAt, progress: '', evidenceIds: snapshot.evidenceIds.slice(), linkedEventIds: [],
        contextKey: contextKey, payload: payload, revision: rows[i].version, updatedAt: snapshot.updatedAt };
      goals.push(goal);
    }
    return goals;
  }

  private domainEvent(event: PiEventInput, sourceId: string): PiDomainEvent {
    const domainEvent: PiDomainEvent = { eventId: sourceId + ':' + event.eventType, eventType: event.eventType,
      payloadVersion: event.payloadVersion, payload: event.payload, occurredAt: event.occurredAt,
      recordedAt: event.recordedAt, subjectRef: event.subjectRef, confidence: event.confidence,
      evidenceIds: [sourceId], idempotencyKey: event.idempotencyKey, objectRefs: event.objectRefs.slice() };
    return domainEvent;
  }

  private async current(goalId: string): Promise<PiPlanSnapshot | undefined> {
    const request: PiPlanIdentityDto = { schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, id: goalId };
    try {
      const record = await this.plans.get(request);
      if (record === undefined) return undefined;
      const plan = record.plan;
      const snapshot: PiPlanSnapshot = { id: plan.id, domain: plan.domain, type: plan.type, title: plan.title,
        goal: plan.goal, status: plan.status, evidenceIds: plan.evidenceIds.slice(), updatedAt: plan.updatedAt };
      if (plan.startAt !== undefined) snapshot.startAt = plan.startAt;
      if (plan.endAt !== undefined) snapshot.endAt = plan.endAt;
      return snapshot;
    } catch (error) {
      this.warn('PersonalIntelligence goal is not readable: ' + goalId);
      return undefined;
    }
  }

  private async transition(snapshot: PiPlanSnapshot, next: string): Promise<void> {
    if (!piCanTransition(snapshot.status, next)) return;
    await this.transitionVersioned(snapshot, next);
  }

  private async transitionVersioned(snapshot: PiPlanSnapshot, next: string): Promise<void> {
    try {
      const request: PiPlanIdentityDto = { schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, id: snapshot.id };
      const record = await this.plans.get(request);
      if (record === undefined) return;
      await this.plans.transition({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, id: snapshot.id,
        expectedVersion: record.version, status: next as PlanStatus, occurredAt: this.clock() });
    } catch (error) {
      this.warn('PersonalIntelligence goal transition rejected: ' + snapshot.id + ' ' + next);
    }
  }

  private async evidenceValid(ids: string[]): Promise<boolean> {
    if (ids.length === 0) return false;
    const params: SqlValue[] = [this.userId, PROCESSED_SOURCE];
    for (let i = 0; i < ids.length; i++) params.push(ids[i]);
    const rows = await this.db.query<PiValidSourceRow>('SELECT id FROM pi_sources WHERE user_id = ? AND status = ? ' +
      'AND id IN (' + piSourcePlaceholders(ids) + ')', params);
    return rows.length === ids.length;
  }
}
