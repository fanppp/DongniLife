// 领域注册契约（docs/PersonalIntelligenceLoopArchitecture.md §7 / §9.4）。
// 公共架构提供稳定的 Source、LifeEvent、Memory、Goal 与主动服务契约；
// 领域以注册项扩展事件语义、记忆提炼规则、生命周期、目标状态机和触发策略。
// 新领域只新增一个 PiDomainAdapter 实现并注册一次，不修改 Data Core、Memory Core 或主动引擎。

import type { PiEventInput, PiMemoryCandidateInput, PiProactiveStrategy } from '../contracts/PiContractTypes';

export interface PiDomainDefinition {
  domainId: string;
  schemaVersion: number;
  eventTypes: string[];
  memoryPredicates: string[];
  sensitivity: string;
  purposes: string[];
}

/** 业务记录的中立表达：领域适配器不反向依赖餐食、行程等宿主业务类型。 */
export interface PiDomainBusinessRecord {
  domain: string;
  kind: string;
  recordId: string;
  revision: string;
  occurredAt: string;
  recordedAt: string;
  attributes: string;
}

export interface PiDomainEvent {
  eventId: string;
  eventType: string;
  payloadVersion: number;
  payload: string;
  occurredAt: string;
  recordedAt: string;
  subjectRef: string;
  confidence: number;
  evidenceIds: string[];
  idempotencyKey: string;
  objectRefs: string[];
}

export const PI_GOAL_UPSERT: string = 'upsert';
export const PI_GOAL_TRANSITION: string = 'transition';

export interface PiGoalCommand {
  domain: string;
  goalId: string;
  action: string;
  goalKind: string;
  title: string;
  desiredOutcome: string;
  status: string;
  startAt?: string;
  targetAt?: string;
  evidenceIds: string[];
}

export interface PiValidity {
  validFrom: string;
  validUntil?: string;
}

export interface PiDomainAdapter {
  definition(): PiDomainDefinition;
  mapBusinessRecord(record: PiDomainBusinessRecord): PiEventInput[];
  accepts(eventType: string, payloadVersion: number): boolean;
  /** 领域事件对应的 PersonalIntelligence HAR 事件类型（source_recorded | meal_recorded | trip_created 等）。 */
  coreEventType(eventType: string): string;
  formCandidates(event: PiDomainEvent): PiMemoryCandidateInput[];
  goalCommand(event: PiDomainEvent): PiGoalCommand | undefined;
  validity(memoryType: string, event: PiDomainEvent): PiValidity;
  createStrategies(): PiProactiveStrategy[];
}

export class PiDomainRegistry {
  private readonly adapters: PiDomainAdapter[] = [];

  register(adapter: PiDomainAdapter): void {
    const definition = adapter.definition();
    if (!definition.domainId.trim()) throw new Error('Domain id is required');
    for (let i = 0; i < this.adapters.length; i++) {
      if (this.adapters[i].definition().domainId === definition.domainId) {
        throw new Error('Personal intelligence domain already registered: ' + definition.domainId);
      }
    }
    this.adapters.push(adapter);
  }

  forDomain(domainId: string): PiDomainAdapter | undefined {
    for (let i = 0; i < this.adapters.length; i++) {
      if (this.adapters[i].definition().domainId === domainId) return this.adapters[i];
    }
    return undefined;
  }

  domains(): string[] {
    return this.adapters.map((adapter: PiDomainAdapter): string => adapter.definition().domainId);
  }

  strategies(): PiProactiveStrategy[] {
    const strategies: PiProactiveStrategy[] = [];
    for (let i = 0; i < this.adapters.length; i++) {
      const created = this.adapters[i].createStrategies();
      for (let j = 0; j < created.length; j++) strategies.push(created[j]);
    }
    return strategies;
  }
}

export function piEmptyEventInputs(): PiEventInput[] {
  const inputs: PiEventInput[] = [];
  return inputs;
}
