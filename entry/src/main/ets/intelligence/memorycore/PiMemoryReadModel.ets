// Memory 读取模型：把 PersonalIntelligence HAR 的事实与证据行投影成公共 MemoryRecord。
// 只读；所有写入都经由 HAR 服务。敏感度与允许用途按领域注册策略推导，不另存一份元数据，
// 因此不存在"HAR 记忆已变、宿主元数据未变"的双写不一致。

import type { SqlDatabase, SqlValue } from '@personal-intelligence/core';
import { PI_MEMORY_ACTIVE, PI_PURPOSES, PI_PURPOSE_MANAGE_MEMORY, PI_SENSITIVITY_ORDINARY, PI_SUBJECT_SELF } from '../contracts/PiContractValues';
import type { PiMemoryRecord } from '../contracts/PiContractTypes';
import { PiDomainRegistry } from '../domains/PiDomainAdapter';
import { piConfirmationOf, piFormationModeOf, piIsTypedFactKey, piMemoryStatusOf, piMemoryTypeOf, piPredicateOf } from './PiMemoryLifecycle';

interface PiFactRow {
  id: string;
  domain: string;
  type: string;
  content: string;
  confirmation: string;
  status: string;
  validFrom: string;
  validUntil: string | null;
  factKey: string;
  contextKey: string;
  value: string;
}

interface PiEvidenceRow { memoryId: string; sourceId: string; confidence: number; }

export function piEmptyMemoryRecords(): PiMemoryRecord[] {
  const records: PiMemoryRecord[] = [];
  return records;
}

function placeholders(count: number): string {
  let text = '';
  for (let i = 0; i < count; i++) text += (i === 0 ? '' : ',') + '?';
  return text;
}

export class PiMemoryReadModel {
  private readonly db: SqlDatabase;
  private readonly registry: PiDomainRegistry;

  constructor(db: SqlDatabase, registry: PiDomainRegistry) {
    this.db = db;
    this.registry = registry;
  }

  /** 按 HAR 返回的记忆 ID 补全公共视图；已删除的行不再具有内容，直接跳过。 */
  async records(userId: string, ids: string[]): Promise<PiMemoryRecord[]> {
    const records = piEmptyMemoryRecords();
    if (ids.length === 0) return records;
    const params: SqlValue[] = [userId, 'deleted'];
    for (let i = 0; i < ids.length; i++) params.push(ids[i]);
    const rows = await this.db.query<PiFactRow>('SELECT id, domain, type, content, confirmation, status, ' +
      'valid_from AS validFrom, valid_until AS validUntil, fact_key AS factKey, context_key AS contextKey, value ' +
      'FROM pi_memory_facts WHERE user_id = ? AND status <> ? AND id IN (' + placeholders(ids.length) + ') ORDER BY id',
      params);
    const evidence = await this.evidence(userId, rows);
    for (let i = 0; i < rows.length; i++) records.push(this.toRecord(userId, rows[i], evidence));
    return records;
  }

  /** 某领域的全部有效记忆（不含已失效、已取代），用于状态跟踪、Profile 投影与主动决策。 */
  async activeRecords(userId: string, domain: string): Promise<PiMemoryRecord[]> {
    const rows = await this.db.query<PiFactRow>('SELECT id, domain, type, content, confirmation, status, ' +
      'valid_from AS validFrom, valid_until AS validUntil, fact_key AS factKey, context_key AS contextKey, value ' +
      'FROM pi_memory_facts WHERE user_id = ? AND domain = ? AND status = ? AND confirmation <> ? ORDER BY id',
      [userId, domain, PI_MEMORY_ACTIVE, 'rejected']);
    const evidence = await this.evidence(userId, rows);
    const records = piEmptyMemoryRecords();
    for (let i = 0; i < rows.length; i++) records.push(this.toRecord(userId, rows[i], evidence));
    return records;
  }

  /** 共享同一上下文键的有效记忆，例如同一条行程的 Goal 与 State。 */
  async activeRecordsByContextKey(userId: string, contextKey: string): Promise<PiMemoryRecord[]> {
    const rows = await this.db.query<PiFactRow>('SELECT id, domain, type, content, confirmation, status, ' +
      'valid_from AS validFrom, valid_until AS validUntil, fact_key AS factKey, context_key AS contextKey, value ' +
      'FROM pi_memory_facts WHERE user_id = ? AND context_key = ? AND status = ? AND confirmation <> ? ORDER BY id',
      [userId, contextKey, PI_MEMORY_ACTIVE, 'rejected']);
    const evidence = await this.evidence(userId, rows);
    const records = piEmptyMemoryRecords();
    for (let i = 0; i < rows.length; i++) records.push(this.toRecord(userId, rows[i], evidence));
    return records;
  }

  private async evidence(userId: string, rows: PiFactRow[]): Promise<Map<string, PiEvidenceRow[]>> {
    const grouped = new Map<string, PiEvidenceRow[]>();
    const ids: string[] = [];
    for (let i = 0; i < rows.length; i++) {
      ids.push(rows[i].id);
      grouped.set(rows[i].id, []);
    }
    if (ids.length === 0) return grouped;
    // 证据表没有用户列：记忆 ID 已按当前主体筛选，这里只按记忆 ID 读取。
    const params: SqlValue[] = [];
    for (let i = 0; i < ids.length; i++) params.push(ids[i]);
    const evidence = await this.db.query<PiEvidenceRow>('SELECT memory_id AS memoryId, source_id AS sourceId, confidence ' +
      'FROM pi_memory_evidence WHERE memory_id IN (' + placeholders(ids.length) + ') ORDER BY source_id', params);
    for (let i = 0; i < evidence.length; i++) {
      const list = grouped.get(evidence[i].memoryId);
      if (list !== undefined) list.push(evidence[i]);
    }
    return grouped;
  }

  private toRecord(userId: string, row: PiFactRow, evidence: Map<string, PiEvidenceRow[]>): PiMemoryRecord {
    const memoryType = piMemoryTypeOf(row.type, row.factKey);
    const rows = evidence.get(row.id) ?? [];
    const evidenceIds: string[] = [];
    let confidence = 0;
    for (let i = 0; i < rows.length; i++) {
      evidenceIds.push(rows[i].sourceId);
      confidence = Math.max(confidence, rows[i].confidence);
    }
    // 旧索引事实保持既有用途（全部放开）；领域形成的记忆遵循领域注册的敏感度与用途策略。
    const typed = piIsTypedFactKey(row.factKey);
    const definition = typed ? this.registry.forDomain(row.domain)?.definition() : undefined;
    const record: PiMemoryRecord = { memoryId: row.id, userId: userId, memoryType: memoryType, domain: row.domain,
      subjectRef: PI_SUBJECT_SELF, predicate: piPredicateOf(row.factKey), contextKey: row.contextKey, value: row.value,
      content: row.content, formationMode: piFormationModeOf(row.confirmation, memoryType),
      status: piMemoryStatusOf(row.status, false), confidence: confidence, confirmation: piConfirmationOf(row.confirmation),
      evidenceIds: evidenceIds, dependencyMemoryIds: [], validFrom: row.validFrom,
      validUntil: row.validUntil === null ? undefined : row.validUntil,
      sensitivity: definition === undefined ? PI_SENSITIVITY_ORDINARY : definition.sensitivity,
      // 用户查看、纠正、删除自己记忆的管理用途对任何领域开放；其余用途遵循领域登记。
      allowedPurposes: definition === undefined ? PI_PURPOSES.slice() : definition.purposes.concat([PI_PURPOSE_MANAGE_MEMORY]),
      derivation: typed ? row.factKey : 'index.observation/v1', revision: 1 };
    return record;
  }
}
