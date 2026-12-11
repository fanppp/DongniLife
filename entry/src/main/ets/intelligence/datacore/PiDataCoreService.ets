// Data Core：个人数据的可信入口（docs/PersonalIntelligenceLoopArchitecture.md §4.1 / §9.1）。
// 回答"发生了什么、来源是什么、主体是谁、证据在哪里"：来源登记、幂等写入、撤回、
// 事件与证据查询，以及业务存储到 HAR 之间的事件重放。
// Data Core 不决定长期偏好，也不管理 Agent 的外部动作；身份、授权、去重与删除传播由 HAR 确定性服务负责。

import type { SqlDatabase, SqlValue } from '@personal-intelligence/core';
import { PI_EVIDENCE_SUPPORTS, PI_EVENT_ACTIVE, PI_PURPOSES, PI_SENSITIVITY_ORDINARY, PI_SENSITIVITY_SENSITIVE,
  PI_SUBJECT_OTHER, PI_SUBJECT_SELF, PI_SUBJECT_UNKNOWN } from '../contracts/PiContractValues';
import type { PiEventInput, PiEventPage, PiEventQuery, PiEvidence, PiEvidencePage, PiEvidenceQuery, PiLifeEvent } from '../contracts/PiContractTypes';
import { PiDomainRegistry } from '../domains/PiDomainAdapter';
import type { PiDomainBusinessRecord } from '../domains/PiDomainAdapter';
import { PiSourceEnvelope } from './PiSourceEnvelope';
import type { PiSourceEnvelopeV1 } from './PiSourceEnvelope';
import { DataCoreEventJournal, PI_JOURNAL_PUBLISH } from './PiEventJournal';
import type { PiJournalEntry } from './PiEventJournal';

/** 未登记事件类型的旧索引事件在读取模型中的统一名称。 */
export const PI_EVENT_RECORDED: string = 'source.recorded';

export interface PiDataCoreHooks {
  eventsPublished(events: PiEventInput[], sourceIds: string[]): Promise<void>;
  sourceRetracted(namespace: string, key: string): Promise<void>;
}

/** Data Core 只依赖 HAR 网关的三个原语，不关心来源如何被处理与存储。 */
/** Goal 状态机不可用时的空实现：事件照常进入记忆形成，只是不推进目标。 */
export class PiNoopDataHooks implements PiDataCoreHooks {
  async eventsPublished(_events: PiEventInput[], _sourceIds: string[]): Promise<void> { return Promise.resolve(); }
  async sourceRetracted(_namespace: string, _key: string): Promise<void> { return Promise.resolve(); }
}

export interface PiEventGateway {
  upsertEnvelope(namespace: string, envelope: PiSourceEnvelopeV1): Promise<string>;
  retract(namespace: string, key: string): Promise<void>;
}

/** 一次事件重放的结果：已处理数与仍待重试的条目数。 */
export interface PiDrainResult { replayed: number; pending: number; }

interface PiEventRow {
  id: string;
  sourceId: string;
  type: string;
  subjectId: string;
  actorId: string | null;
  occurredAt: string;
  recordedAt: string;
  confidence: number;
  status: string;
  domain: string;
  content: string;
}

interface PiSourceRow { id: string; status: string; occurredAt: string; recordedAt: string; }

const SUBJECTS: string[] = [PI_SUBJECT_SELF, PI_SUBJECT_OTHER, PI_SUBJECT_UNKNOWN];
const SENSITIVITIES: string[] = [PI_SENSITIVITY_ORDINARY, 'personal', PI_SENSITIVITY_SENSITIVE];

function isIso(value: string): boolean {
  return Number.isFinite(Date.parse(value)) && new Date(value).toISOString() === value;
}

export class PiDataCoreService {
  private readonly gateway: PiEventGateway;
  private readonly journal: DataCoreEventJournal;
  private readonly registry: PiDomainRegistry;
  private readonly db: SqlDatabase;
  private readonly userId: string;
  private readonly hooks: PiDataCoreHooks;
  private readonly clock: () => string;

  constructor(gateway: PiEventGateway, journal: DataCoreEventJournal, registry: PiDomainRegistry, db: SqlDatabase,
    userId: string, hooks: PiDataCoreHooks, clock: () => string) {
    this.gateway = gateway; this.journal = journal; this.registry = registry; this.db = db;
    this.userId = userId; this.hooks = hooks; this.clock = clock;
  }

  /** 返回空串表示合法；否则返回原因码。未登记的领域或事件版本不能通过公共契约写入。 */
  static validate(input: PiEventInput, registry: PiDomainRegistry): string {
    if (!input.namespace.trim() || !input.idempotencyKey.trim() || !input.domain.trim()) return 'missing_identity';
    const adapter = registry.forDomain(input.domain);
    if (adapter === undefined) return 'unknown_domain';
    if (!adapter.accepts(input.eventType, input.payloadVersion)) return 'unknown_event_type_or_version';
    if (SUBJECTS.indexOf(input.subjectRef) < 0) return 'invalid_subject';
    if (!input.content.trim() || !isIso(input.occurredAt) || !isIso(input.recordedAt)) return 'invalid_time_or_content';
    if (!Number.isFinite(input.confidence) || input.confidence < 0 || input.confidence > 1) return 'invalid_confidence';
    if (SENSITIVITIES.indexOf(input.sensitivity) < 0 || input.purposes.length === 0) return 'invalid_sensitivity_or_purposes';
    for (let i = 0; i < input.purposes.length; i++) {
      if (PI_PURPOSES.indexOf(input.purposes[i]) < 0) return 'invalid_sensitivity_or_purposes';
    }
    return '';
  }

  /** 业务记录经领域适配器发布规范事件；业务记录 ID 即幂等键。返回写入的事件数。 */
  async publishRecord(record: PiDomainBusinessRecord): Promise<number> {
    const adapter = this.registry.forDomain(record.domain);
    if (adapter === undefined) throw new Error('Unknown personal intelligence domain: ' + record.domain);
    const events = adapter.mapBusinessRecord(record);
    for (let i = 0; i < events.length; i++) await this.publish(events[i]);
    return events.length;
  }

  async publish(input: PiEventInput): Promise<string> {
    const reason = PiDataCoreService.validate(input, this.registry);
    if (reason.length > 0) throw new Error('Invalid life event: ' + reason);
    const sourceId = await this.gateway.upsertEnvelope(input.namespace, PiSourceEnvelope.fromEvent(input));
    await this.hooks.eventsPublished([input], [sourceId]);
    return sourceId;
  }

  async retract(namespace: string, key: string): Promise<void> {
    await this.gateway.retract(namespace, key);
    await this.hooks.sourceRetracted(namespace, key);
  }

  /**
   * 运行时不可用时把业务记录登记到日志：只校验与登记，不触碰 HAR。
   * 返回登记的事件数；记录非法时返回 0，不影响业务记录本身的保存。
   */
  static journalRecord(journal: DataCoreEventJournal, record: PiDomainBusinessRecord, registry: PiDomainRegistry,
    now: string): number {
    const adapter = registry.forDomain(record.domain);
    if (adapter === undefined) return 0;
    const events = adapter.mapBusinessRecord(record);
    let count = 0;
    for (let i = 0; i < events.length; i++) {
      if (PiDataCoreService.validate(events[i], registry).length > 0) continue;
      journal.appendPublish(PiSourceEnvelope.fromEvent(events[i]), now);
      count += 1;
    }
    return count;
  }

  static journalRetract(journal: DataCoreEventJournal, namespace: string, key: string, now: string): void {
    journal.appendRetract(namespace, key, now);
  }

  /** 重放日志中的事件。失败的条目保留到下次刷新重试，但不阻塞其余条目。 */
  async drain(): Promise<PiDrainResult> {
    let replayed = 0;
    const entries = this.journal.list();
    for (let i = 0; i < entries.length; i++) {
      const entry = entries[i];
      try {
        if (entry.action === PI_JOURNAL_PUBLISH) await this.replayPublish(entry);
        else await this.retract(entry.namespace, entry.key);
      } catch (error) {
        continue;
      }
      this.journal.remove([entry.id]);
      replayed += 1;
    }
    const result: PiDrainResult = { replayed: replayed, pending: this.journal.size() };
    return result;
  }

  private async replayPublish(entry: PiJournalEntry): Promise<void> {
    const decoded = PiSourceEnvelope.decode(entry.envelope, entry.namespace);
    if (!decoded.ok) throw new Error('Journaled life event is no longer decodable');
    const sourceId = await this.gateway.upsertEnvelope(entry.namespace, decoded.envelope);
    await this.hooks.eventsPublished([PiSourceEnvelope.toEventInput(decoded.envelope, this.clock())], [sourceId]);
  }

  /** 当前主体的有效领域事件，按发生时间倒序。 */
  async queryEvents(query: PiEventQuery): Promise<PiEventPage> {
    const rows = await this.db.query<PiEventRow>(
      'SELECT e.id, e.source_id AS sourceId, e.type, e.subject_id AS subjectId, e.actor_id AS actorId, ' +
        'e.occurred_at AS occurredAt, e.recorded_at AS recordedAt, e.confidence, e.status, d.domain, s.content ' +
        'FROM pi_memory_events e JOIN pi_memory_event_domains d ON d.event_id = e.id AND d.user_id = e.user_id ' +
        'JOIN pi_sources s ON s.id = e.source_id AND s.user_id = e.user_id ' +
        'WHERE e.user_id = ? AND d.domain = ? AND e.status = ? AND s.status = ? ORDER BY e.occurred_at DESC, e.id LIMIT ?',
      [this.userId, query.domain, PI_EVENT_ACTIVE, 'processed', query.limit]);
    const items: PiLifeEvent[] = [];
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i];
      if (query.since !== undefined && row.occurredAt < query.since) continue;
      const decoded = PiSourceEnvelope.decode(row.content, '');
      if (!decoded.ok) continue;
      const envelope = decoded.envelope;
      const typed = envelope.schemaVersion >= 1;
      const objectRefs: string[] = typed ? [envelope.key] : [];
      const event: PiLifeEvent = { eventId: row.id, userId: this.userId, domain: row.domain,
        eventType: typed ? envelope.eventType : PI_EVENT_RECORDED, actorRef: row.actorId ?? '',
        subjectRef: envelope.subjectRef, objectRefs: objectRefs, occurredAt: row.occurredAt, recordedAt: row.recordedAt,
        payloadVersion: envelope.payloadVersion, payload: envelope.payload, evidenceIds: [row.sourceId],
        confidence: row.confidence, attribution: envelope.subjectRef, status: row.status,
        idempotencyKey: envelope.key, revision: 1 };
      items.push(event);
    }
    const page: PiEventPage = { items: items };
    return page;
  }

  /** Evidence 是回到 Source 的引用，不复制敏感原文；来源已删除或仍在处理时标记为不可用。 */
  async getEvidence(query: PiEvidenceQuery): Promise<PiEvidencePage> {
    const items: PiEvidence[] = [];
    if (query.ids.length === 0) return { items: items };
    let placeholders = '';
    const params: SqlValue[] = [this.userId];
    for (let i = 0; i < query.ids.length; i++) {
      placeholders += (i === 0 ? '' : ',') + '?';
      params.push(query.ids[i]);
    }
    const rows = await this.db.query<PiSourceRow>('SELECT id, status, occurred_at AS occurredAt, recorded_at AS recordedAt ' +
      'FROM pi_sources WHERE user_id = ? AND id IN (' + placeholders + ')', params);
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i];
      const available = row.status === 'processed';
      const evidence: PiEvidence = { evidenceId: 'source:' + row.id, sourceId: row.id, locator: 'source',
        evidenceRole: PI_EVIDENCE_SUPPORTS, extractionConfidence: 1, observedAt: row.recordedAt, available: available };
      items.push(evidence);
    }
    const page: PiEvidencePage = { items: items };
    return page;
  }
}
