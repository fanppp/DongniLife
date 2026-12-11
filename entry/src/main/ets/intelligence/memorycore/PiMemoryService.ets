// Memory Service（docs/PersonalIntelligenceLoopArchitecture.md §4.2 / §9.2）。
// 所有 Agent、推荐系统与用户数据管理界面都通过这里的授权接口访问记忆，不直接读取记忆库。
// 查询必须声明用途；确认、拒绝与"不再记住"全部落到 PersonalIntelligence HAR 的确定性服务，
// 由 HAR 负责会话校验、乐观并发、重复请求幂等，以及向推荐和派生对象的删除传播。
// 单条派生记忆的失效不在这里模拟：它由 Data Core 撤回来源后经 HAR 的证据删除自动完成。

import { CORE_SCHEMA_VERSION, createSqlPendingMemoryService, SqlOutbox, SqlRejectMemory } from '@personal-intelligence/core';
import type { MemoryDto, MemoryRejectionAccess, PendingDecisionFingerprint, PendingMemoryAccess,
  PendingMemoryDecisionAccess, PendingMemoryDto, PendingMemoryService, SqlDatabase, SqlSession } from '@personal-intelligence/core';
import { PI_EVIDENCE_SUPPORTS, PI_PURPOSES } from '../contracts/PiContractValues';
import type { PiEvidence, PiMemoryPage, PiMemoryQuery, PiMemoryRecord, PiPendingMemory, PiProfileAttribute } from '../contracts/PiContractTypes';
import { PiDomainRegistry } from '../domains/PiDomainAdapter';
import { PiMemoryReadModel, piEmptyMemoryRecords } from './PiMemoryReadModel';
import { piProjectProfile } from './PiProfileProjector';

export interface PiMemoryGatewayPage {
  items: MemoryDto[];
  nextCursor?: string;
  asOf: string;
}

export interface PiMemoryGateway {
  query(domains: string[], limit: number, cursor?: string): Promise<PiMemoryGatewayPage>;
  /** 记录一次用户操作（确认、拒绝、不再记住），返回其作为决策证据的来源 ID。 */
  recordUserAction(action: string): Promise<string>;
}

export interface PiMemoryServiceOptions {
  gateway: PiMemoryGateway;
  db: SqlDatabase;
  userId: string;
  registry: PiDomainRegistry;
  authorize: (userId: string) => void;
  nextId: () => string;
  clock: () => string;
  fingerprint?: PendingDecisionFingerprint;
}

interface PiMemoryEvidenceRow { sourceId: string; status: string | null; }

export class PiMemoryService {
  private readonly gateway: PiMemoryGateway;
  private readonly db: SqlDatabase;
  private readonly userId: string;
  private readonly readModel: PiMemoryReadModel;
  private readonly pending: PendingMemoryService;
  private readonly rejection: SqlRejectMemory;
  private readonly clock: () => string;

  private constructor(options: PiMemoryServiceOptions, pending: PendingMemoryService, outbox: SqlOutbox) {
    this.gateway = options.gateway; this.db = options.db; this.userId = options.userId;
    this.readModel = new PiMemoryReadModel(options.db, options.registry);
    this.pending = pending; this.clock = options.clock;
    const authorize = options.authorize;
    const rejectionAccess: MemoryRejectionAccess = { allowed: async (_tx: SqlSession, user: string, _memoryId: string,
      _sourceId: string): Promise<boolean> => { authorize(user); return true; } };
    this.rejection = new SqlRejectMemory(options.db, outbox, rejectionAccess);
  }

  static async open(options: PiMemoryServiceOptions): Promise<PiMemoryService> {
    const authorize = options.authorize;
    const outbox = new SqlOutbox(options.db, 30000, options.nextId);
    const readAccess: PendingMemoryAccess = { allowed: async (_tx: SqlSession, user: string): Promise<boolean> => {
      authorize(user); return true; } };
    const decisionAccess: PendingMemoryDecisionAccess = { allowed: async (_tx: SqlSession, user: string,
      _candidateId: string, _sourceId: string): Promise<boolean> => { authorize(user); return true; } };
    const pending = await createSqlPendingMemoryService({ database: options.db, readAccess: readAccess,
      decisionAccess: decisionAccess, ids: { next: (): string => options.nextId() }, outboxLeaseMs: 30000,
      nextLeaseToken: (): string => options.nextId(), fingerprint: options.fingerprint });
    return new PiMemoryService(options, pending, outbox);
  }

  /** 用途是必填项：省略用途的通用请求不能读取记忆，敏感领域只向其登记的用途开放。 */
  async query(request: PiMemoryQuery): Promise<PiMemoryPage> {
    if (PI_PURPOSES.indexOf(request.purpose) < 0) throw new Error('Memory query requires an explicit purpose');
    const page = await this.gateway.query(request.domains, request.limit, request.cursor);
    const ids: string[] = [];
    for (let i = 0; i < page.items.length; i++) ids.push(page.items[i].id);
    const records = await this.readModel.records(this.userId, ids);
    const items = piEmptyMemoryRecords();
    for (let i = 0; i < records.length; i++) {
      const record = records[i];
      if (record.allowedPurposes.indexOf(request.purpose) < 0) continue;
      if (request.memoryTypes.length > 0 && request.memoryTypes.indexOf(record.memoryType) < 0) continue;
      items.push(record);
    }
    const result: PiMemoryPage = { items: items, asOf: page.asOf };
    if (page.nextCursor !== undefined) result.nextCursor = page.nextCursor;
    return result;
  }

  /** 某领域当前有效的记忆，供状态跟踪、Profile 投影与主动决策使用。 */
  async memories(domain: string): Promise<PiMemoryRecord[]> {
    return this.readModel.activeRecords(this.userId, domain);
  }

  async profile(domain: string, purpose: string): Promise<PiProfileAttribute[]> {
    if (PI_PURPOSES.indexOf(purpose) < 0) throw new Error('Profile projection requires an explicit purpose');
    const records = await this.readModel.activeRecords(this.userId, domain);
    return piProjectProfile(records, domain, purpose, this.clock());
  }

  /** 等待用户确认的候选；证据已失效的候选由 HAR 过滤。 */
  async pendingCandidates(): Promise<PiPendingMemory[]> {
    const page = await this.pending.query({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId,
      now: this.clock(), limit: 100 });
    const items: PiPendingMemory[] = [];
    for (let i = 0; i < page.items.length; i++) {
      const candidate = page.items[i].candidate;
      const evidenceIds: string[] = [];
      for (let j = 0; j < candidate.evidence.length; j++) evidenceIds.push(candidate.evidence[j].sourceId);
      const item: PiPendingMemory = { candidateId: candidate.id, memoryType: candidate.type, domain: candidate.domain,
        content: candidate.content, predicate: candidate.factKey, contextKey: candidate.contextKey, value: candidate.value,
        evidenceIds: evidenceIds, relatedIds: candidate.relatedIds.slice(), validFrom: candidate.validFrom };
      if (candidate.validUntil !== undefined) item.validUntil = candidate.validUntil;
      items.push(item);
    }
    return items;
  }

  async confirmCandidate(candidateId: string): Promise<void> {
    const sourceId = await this.gateway.recordUserAction('memory.confirm');
    const candidate = await this.pendingOf(candidateId);
    await this.pending.accept({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, expected: candidate,
      sourceId: sourceId, occurredAt: this.clock() });
  }

  async rejectCandidate(candidateId: string): Promise<void> {
    const sourceId = await this.gateway.recordUserAction('memory.reject');
    const candidate = await this.pendingOf(candidateId);
    await this.pending.reject({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, expected: candidate,
      sourceId: sourceId, occurredAt: this.clock() });
  }

  /** 用户"不再记住"某条结论：同一组旧证据重放不会静默恢复它，新的独立证据仍可重新触发候选。 */
  async forget(memoryId: string): Promise<void> {
    const sourceId = await this.gateway.recordUserAction('memory.forget');
    await this.rejection.execute(this.userId, memoryId, sourceId, this.clock());
  }

  async evidence(memoryId: string): Promise<PiEvidence[]> {
    const rows = await this.db.query<PiMemoryEvidenceRow>('SELECT e.source_id AS sourceId, s.status ' +
      'FROM pi_memory_evidence e LEFT JOIN pi_sources s ON s.id = e.source_id WHERE e.memory_id = ?', [memoryId]);
    const items: PiEvidence[] = [];
    for (let i = 0; i < rows.length; i++) {
      const evidence: PiEvidence = { evidenceId: 'source:' + rows[i].sourceId, sourceId: rows[i].sourceId,
        locator: 'memory:' + memoryId, evidenceRole: PI_EVIDENCE_SUPPORTS, extractionConfidence: 1,
        observedAt: this.clock(), available: rows[i].status === 'processed' };
      items.push(evidence);
    }
    return items;
  }

  private async pendingOf(candidateId: string): Promise<PendingMemoryDto> {
    const page = await this.pending.query({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId,
      now: this.clock(), limit: 100 });
    for (let i = 0; i < page.items.length; i++) {
      if (page.items[i].candidate.id === candidateId) return page.items[i];
    }
    throw new Error('Pending memory not found: ' + candidateId);
  }
}
