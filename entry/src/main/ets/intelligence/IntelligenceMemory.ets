// PersonalIntelligence HAR 网关（原语层）：来源导入、处理、查询与删除的最小封装。
// 本层只负责"如何与 HAR 交互"：会话校验、按命名空间的导入台账、串行化与幂等。
// "来源如何成为事件与记忆"由 Memory Core 的 PiMemoryFormation 决定，"何时写入哪个命名空间"由 Data Core 决定。
// 旧观察格式（IntelligenceObservation）的三个入口保持不变，既有来源的指纹与证据 ID 不受升级影响。

import { CORE_SCHEMA_VERSION, SourceStatus, SourceType, createSqlMemoryReadService, createSqlSourceDeletionService,
  createSqlSourceProcessingService, createSqlTransactionalSourceIngestion } from '@personal-intelligence/core';
import type { ExtractedEventDto, ExtractedFactDto, ExtractionSourceDto, MemoryDto, MemoryPageDto, MemoryQueryRequest,
  MemoryEventType, PendingDecisionFingerprint, SourceAdmissionDecisionDto, SourceAdmissionRequestDto,
  SourceDeletionService, SourceInputDto, SourceProcessingService, SqlDatabase, SqlMemoryReadService,
  SqlSession, TransactionalSourceIngestion } from '@personal-intelligence/core';
import { IntelligenceSession } from './IntelligenceSession';
import { PI_CONTRACT_SCHEMA_VERSION, PI_PURPOSE_CREATE_EVENT, PI_PURPOSE_STORE_EVIDENCE, PI_SENSITIVITY_ORDINARY,
  PI_SOURCE_KIND_USER_ACTION, PI_SUBJECT_SELF } from './contracts/PiContractValues';
import { PiSourceEnvelope } from './datacore/PiSourceEnvelope';
import type { PiSourceEnvelopeV1 } from './datacore/PiSourceEnvelope';
import type { PiEventGateway } from './datacore/PiDataCoreService';
import type { PiMemoryGateway } from './memorycore/PiMemoryService';
import type { PiSourceExtraction } from './memorycore/PiMemoryFormation';

export interface IntelligenceObservation {
  key: string; content: string; domain: string; occurredAt: string; sensitive: boolean;
  eventType?: MemoryEventType;
  evidenceOnly?: boolean;
}
export interface IntelligenceCrypto {
  nextId(): string;
  hash(content: string): string;
  fingerprint: PendingDecisionFingerprint;
}
interface IntelligenceImportRow { item_key: string; source_id: string; fingerprint: string; external_id: string; }
interface IntelligenceMemoryCursor { now: string; cursor: string; }
export interface IntelligenceMemoryPage extends MemoryPageDto { asOf: string; }

const USER_ACTION_NAMESPACE: string = 'user-actions';
const AGENT_SOURCE_TYPE: SourceType = SourceType.Agent;

export class IntelligenceMemory implements PiEventGateway, PiMemoryGateway {
  private tail: Promise<void> = Promise.resolve();
  private serial<T>(work: () => Promise<T>): Promise<T> {
    const pending = this.tail.then(work);
    this.tail = pending.then((): void => {}, (): void => {});
    return pending;
  }
  private readonly db: SqlDatabase;
  private readonly session: IntelligenceSession;
  private readonly generation: number;
  private readonly userId: string;
  private readonly crypto: IntelligenceCrypto;
  private readonly clock: () => string;
  private readonly ingestion: TransactionalSourceIngestion;
  private readonly processing: SourceProcessingService;
  private readonly reader: SqlMemoryReadService;
  private readonly deletion: SourceDeletionService;
  private constructor(db: SqlDatabase,
    session: IntelligenceSession,
    generation: number,
    userId: string,
    crypto: IntelligenceCrypto,
    clock: () => string,
    ingestion: TransactionalSourceIngestion,
    processing: SourceProcessingService,
    reader: SqlMemoryReadService,
    deletion: SourceDeletionService) {
    this.db = db; this.session = session; this.generation = generation; this.userId = userId;
    this.crypto = crypto; this.clock = clock; this.ingestion = ingestion; this.processing = processing;
    this.reader = reader; this.deletion = deletion;
  }

  static async open(db: SqlDatabase, session: IntelligenceSession, crypto: IntelligenceCrypto,
    clock: () => string, extraction: PiSourceExtraction): Promise<IntelligenceMemory> {
    const identity = session.require(); const generation = session.capture(); const userId = identity.subjectId;
    const allowed = (user: string): boolean => { session.assert(generation, user); return true; };
    const ingestion = await createSqlTransactionalSourceIngestion(db, { next: (): string => crypto.nextId() },
      { now: clock }, { allowed: async (_tx: SqlSession, input: SourceInputDto): Promise<boolean> => allowed(input.userId) });
    // 抽取与敏感度判断来自 Memory Core；存储授权始终叠加当前会话校验。
    const processing = await createSqlSourceProcessingService({ database: db,
      access: { allowed: async (_tx: SqlSession, user: string): Promise<boolean> => allowed(user) },
      events: { extract: async (source: ExtractionSourceDto): Promise<ExtractedEventDto[]> => {
        allowed(source.userId); return extraction.events(source); } },
      facts: { extract: async (event: ExtractedEventDto): Promise<ExtractedFactDto[]> => extraction.facts(event) },
      admission: { load: async (_tx: SqlSession, request: SourceAdmissionRequestDto): Promise<SourceAdmissionDecisionDto> => {
        const decision = extraction.admission(request.source, request.fact);
        return { schemaVersion: CORE_SCHEMA_VERSION, observationIds: decision.observationIds,
          storageAuthorized: allowed(request.source.userId) && decision.storageAuthorized, sensitive: decision.sensitive,
          sensitiveConfirmed: decision.sensitiveConfirmed, explicitlyDenied: decision.explicitlyDenied }; } },
      minimumObservations: 2, outboxLeaseMs: 30000, nextLeaseToken: (): string => crypto.nextId() });
    const reader = await createSqlMemoryReadService(db,
      { allowed: async (request: MemoryQueryRequest): Promise<boolean> => allowed(request.userId) },
      { allowed: async (_tx: SqlSession, request: MemoryQueryRequest): Promise<boolean> => allowed(request.userId) }, { pageSize: 100, maxPages: 100 });
    const deletion = await createSqlSourceDeletionService({ database: db,
      access: { allowed: async (_tx: SqlSession, user: string): Promise<boolean> => allowed(user) },
      fingerprint: crypto.fingerprint, outboxLeaseMs: 30000, nextLeaseToken: (): string => crypto.nextId() });
    await db.execute('CREATE TABLE IF NOT EXISTS dongni_pi_imports (user_id TEXT NOT NULL, namespace TEXT NOT NULL, item_key TEXT NOT NULL, source_id TEXT NOT NULL, fingerprint TEXT NOT NULL, external_id TEXT NOT NULL, PRIMARY KEY (user_id, namespace, item_key))', []);
    return new IntelligenceMemory(db, session, generation, userId, crypto, clock, ingestion, processing, reader, deletion);
  }

  // Callers must supply a COMPLETE authoritative snapshot for this namespace, never a truncated query page.
  async reconcile(namespace: string, observations: IntelligenceObservation[]): Promise<void> {
    return this.serial<void>((): Promise<void> => this.reconcileWork(namespace, observations));
  }
  private async reconcileWork(namespace: string, observations: IntelligenceObservation[]): Promise<void> {
    this.session.assert(this.generation, this.userId);
    if (!namespace.trim()) throw new Error('Missing import namespace');
    const keys = new Set<string>();
    for (const observation of observations) {
      if (!observation.key.trim() || keys.has(observation.key) || !observation.content.trim() || !observation.domain.trim() ||
        !Number.isFinite(Date.parse(observation.occurredAt)) || new Date(observation.occurredAt).toISOString() !== observation.occurredAt ||
        typeof observation.sensitive !== 'boolean') throw new Error('Invalid memory observation');
      keys.add(observation.key);
    }
    const previous = await this.db.query<IntelligenceImportRow>(
      'SELECT item_key, source_id, fingerprint FROM dongni_pi_imports WHERE user_id = ? AND namespace = ?', [this.userId, namespace]);
    for (const old of previous) {
      const current = observations.find((item: IntelligenceObservation): boolean => item.key === old.item_key);
      if (current === undefined || this.crypto.hash(JSON.stringify(current)) !== old.fingerprint) {
        await this.deletion.delete({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, sourceId: old.source_id, occurredAt: this.clock() });
        await this.db.execute('DELETE FROM dongni_pi_imports WHERE user_id = ? AND namespace = ? AND item_key = ?', [this.userId, namespace, old.item_key]);
      }
    }
    for (const observation of observations) {
      await this.ingestContent(namespace, observation.key, JSON.stringify(observation), this.crypto.hash(JSON.stringify(observation)),
        AGENT_SOURCE_TYPE, observation.occurredAt);
    }
  }

  async ingest(namespace: string, observation: IntelligenceObservation): Promise<string> {
    return this.serial<string>((): Promise<string> => this.ingestStrict(namespace, observation));
  }
  private async ingestStrict(namespace: string, observation: IntelligenceObservation): Promise<string> {
    const content = JSON.stringify(observation);
    return this.ingestContent(namespace, observation.key, content, this.crypto.hash(content), AGENT_SOURCE_TYPE, observation.occurredAt);
  }
  async upsertEvidence(namespace: string, observation: IntelligenceObservation): Promise<string> {
    const content = JSON.stringify(observation);
    return this.upsertContent(namespace, observation.key, content, AGENT_SOURCE_TYPE, observation.occurredAt);
  }

  // —— 类型化原语：Data Core 经由这三个方法写入、撤回来源并记录用户操作 ——

  async upsertEnvelope(namespace: string, envelope: PiSourceEnvelopeV1): Promise<string> {
    return this.upsertContent(namespace, envelope.key, PiSourceEnvelope.encode(envelope), envelope.coreSourceType as SourceType,
      envelope.occurredAt);
  }

  /** 撤回一个来源及其全部派生对象；未知键视为已撤回，重复调用安全。 */
  async retract(namespace: string, key: string): Promise<void> {
    return this.serial<void>(async (): Promise<void> => {
      this.session.assert(this.generation, this.userId);
      const rows = await this.db.query<IntelligenceImportRow>(
        'SELECT source_id FROM dongni_pi_imports WHERE user_id = ? AND namespace = ? AND item_key = ?', [this.userId, namespace, key]);
      if (rows.length === 0) return;
      await this.deletion.delete({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, sourceId: rows[0].source_id, occurredAt: this.clock() });
      await this.db.execute('DELETE FROM dongni_pi_imports WHERE user_id = ? AND namespace = ? AND item_key = ?', [this.userId, namespace, key]);
      this.session.assert(this.generation);
    });
  }

  /** 记录一次用户操作，作为 HAR 确认、拒绝等决策所需的 UserAction 证据来源。 */
  async recordUserAction(action: string): Promise<string> {
    const envelope: PiSourceEnvelopeV1 = { schemaVersion: PI_CONTRACT_SCHEMA_VERSION, namespace: USER_ACTION_NAMESPACE,
      key: 'decision:' + this.crypto.nextId(), sourceKind: PI_SOURCE_KIND_USER_ACTION, coreSourceType: SourceType.UserAction,
      domain: 'system', eventType: 'user.memory_decision', subjectRef: PI_SUBJECT_SELF, content: '用户操作：' + action,
      occurredAt: this.clock(), confidence: 1, sensitivity: PI_SENSITIVITY_ORDINARY,
      purposes: [PI_PURPOSE_STORE_EVIDENCE, PI_PURPOSE_CREATE_EVENT], evidenceOnly: true,
      payloadVersion: PI_CONTRACT_SCHEMA_VERSION, payload: '{}' };
    return this.upsertEnvelope(USER_ACTION_NAMESPACE, envelope);
  }

  private async upsertContent(namespace: string, key: string, content: string, coreType: SourceType,
    occurredAt: string): Promise<string> {
    return this.serial<string>(async (): Promise<string> => {
      const fingerprint = this.crypto.hash(content);
      const previous = await this.db.query<IntelligenceImportRow>(
        'SELECT source_id, fingerprint FROM dongni_pi_imports WHERE user_id = ? AND namespace = ? AND item_key = ?', [this.userId, namespace, key]);
      if (previous.length > 0 && previous[0].fingerprint !== fingerprint) {
        await this.deletion.delete({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, sourceId: previous[0].source_id, occurredAt: this.clock() });
        await this.db.execute('DELETE FROM dongni_pi_imports WHERE user_id = ? AND namespace = ? AND item_key = ?', [this.userId, namespace, key]);
      }
      return this.ingestContent(namespace, key, content, fingerprint, coreType, occurredAt);
    });
  }

  private async ingestContent(namespace: string, key: string, content: string, fingerprint: string,
    coreType: SourceType, occurredAt: string): Promise<string> {
    this.session.assert(this.generation, this.userId);
    const result = await this.db.transaction(async (tx: SqlSession) => {
      const existing = await tx.query<IntelligenceImportRow>('SELECT item_key, source_id, fingerprint, external_id FROM dongni_pi_imports WHERE user_id = ? AND namespace = ? AND item_key = ?',
        [this.userId, namespace, key]);
      if (existing.length > 0 && existing[0].fingerprint !== fingerprint) throw new Error('Reconcile changed observations before ingesting');
      const externalId = existing.length > 0 ? existing[0].external_id : JSON.stringify(['dongnilife-v1', namespace, key, fingerprint, this.crypto.nextId()]);
      const source = await this.ingestion.ingest(tx, { schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId,
        externalId, type: coreType, content, contentHash: fingerprint, occurredAt });
      await tx.execute('INSERT OR REPLACE INTO dongni_pi_imports VALUES (?, ?, ?, ?, ?, ?)',
        [this.userId, namespace, key, source.id, fingerprint, externalId]);
      return source;
    });
    if (result.status === SourceStatus.Pending || result.status === SourceStatus.Failed) {
      await this.processing.process({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, sourceId: result.id });
    }
    this.session.assert(this.generation);
    return result.id;
  }

  async query(domains: string[], limit: number, cursor?: string): Promise<IntelligenceMemoryPage> {
    await this.tail;
    this.session.assert(this.generation, this.userId);
    const current = this.clock();
    let now = current; let coreCursor: string | undefined;
    if (cursor !== undefined) {
      const parsed = JSON.parse(cursor) as IntelligenceMemoryCursor;
      if (typeof parsed.now !== 'string' || typeof parsed.cursor !== 'string' || !Number.isFinite(Date.parse(parsed.now)) ||
        new Date(parsed.now).toISOString() !== parsed.now || Date.parse(parsed.now) > Date.parse(current) ||
        Date.parse(current) - Date.parse(parsed.now) > 600000) throw new Error('Memory cursor expired or invalid');
      now = parsed.now; coreCursor = parsed.cursor;
    }
    const page = await this.reader.query({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId,
      domains: domains.length === 0 ? undefined : domains, limit: limit, cursor: coreCursor, now: now });
    let next: IntelligenceMemoryCursor | undefined = undefined;
    if (page.nextCursor !== undefined) next = { now: now, cursor: page.nextCursor };
    return { schemaVersion: page.schemaVersion, asOf: now,
      items: page.items.filter((item: MemoryDto): boolean => item.validUntil === undefined || Date.parse(item.validUntil) > Date.parse(current)),
      nextCursor: next === undefined ? undefined : JSON.stringify(next) };
  }
  async sourceFor(namespace: string, key: string): Promise<string | undefined> {
    await this.tail;
    this.session.assert(this.generation);
    const rows = await this.db.query<IntelligenceImportRow>('SELECT source_id FROM dongni_pi_imports WHERE user_id = ? AND namespace = ? AND item_key = ?', [this.userId, namespace, key]);
    return rows.length === 1 ? rows[0].source_id : undefined;
  }
}
