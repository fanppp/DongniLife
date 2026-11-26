import { CORE_SCHEMA_VERSION, SourceType, SourceStatus, MemoryEventType, MemoryType, MemoryConfirmation,
  createSqlTransactionalSourceIngestion, createSqlSourceProcessingService, createSqlMemoryReadService,
  createSqlSourceDeletionService } from '@personal-intelligence/core';
import type { SqlDatabase, SqlSession, TransactionalSourceIngestion, SourceProcessingService, SqlMemoryReadService,
  SourceDeletionService, PendingDecisionFingerprint, ExtractedFactDto, ExtractedEventDto, ExtractionSourceDto,
  MemoryDto, MemoryPageDto, MemoryQueryRequest, SourceInputDto, SourceAdmissionRequestDto, SourceAdmissionDecisionDto } from '@personal-intelligence/core';
import { IntelligenceSession } from './IntelligenceSession';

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

export class IntelligenceMemory {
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
    clock: () => string, ingestion: TransactionalSourceIngestion,
    processing: SourceProcessingService, reader: SqlMemoryReadService,
    deletion: SourceDeletionService) {
    this.db = db; this.session = session; this.generation = generation; this.userId = userId;
    this.crypto = crypto; this.clock = clock; this.ingestion = ingestion; this.processing = processing;
    this.reader = reader; this.deletion = deletion;
  }

  static async open(db: SqlDatabase, session: IntelligenceSession, crypto: IntelligenceCrypto,
    clock: () => string): Promise<IntelligenceMemory> {
    const identity = session.require(); const generation = session.capture(); const userId = identity.subjectId;
    const allowed = (user: string): boolean => { session.assert(generation, user); return true; };
    const ingestion = await createSqlTransactionalSourceIngestion(db, { next: (): string => crypto.nextId() },
      { now: clock }, { allowed: async (_tx: SqlSession, input: SourceInputDto): Promise<boolean> => allowed(input.userId) });
    // Facts are extracted from the exact source envelope, not from a later host index snapshot.
    const envelopes = new Map<string, ExtractionSourceDto>();
    const processing = await createSqlSourceProcessingService({ database: db,
      access: { allowed: async (_tx: SqlSession, user: string): Promise<boolean> => allowed(user) },
      events: { extract: async (source: ExtractionSourceDto): Promise<ExtractedEventDto[]> => {
        allowed(source.userId);
        const observation = JSON.parse(source.content) as IntelligenceObservation;
        const eventId = source.id + ':observed'; envelopes.set(eventId, source);
        return [{ schemaVersion: CORE_SCHEMA_VERSION, id: eventId,
          type: observation.eventType ?? MemoryEventType.SourceRecorded, domain: observation.domain,
          subjectId: source.userId, occurredAt: source.occurredAt, recordedAt: source.recordedAt,
          evidenceIds: [source.id], confidence: 1 }];
      } },
      facts: { extract: async (event: ExtractedEventDto): Promise<ExtractedFactDto[]> => {
        const source = envelopes.get(event.id); envelopes.delete(event.id);
        if (source === undefined) throw new Error('Missing source extraction envelope');
        const observation = JSON.parse(source.content) as IntelligenceObservation;
        if (observation.evidenceOnly === true) return [];
        return [{ schemaVersion: CORE_SCHEMA_VERSION, id: source.id + ':fact', subjectId: source.userId,
          type: MemoryType.Fact, domain: observation.domain, content: observation.content,
          confirmation: MemoryConfirmation.Inferred, evidence: [{ sourceId: source.id, confidence: 1 }],
          factKey: source.externalId, contextKey: 'dongnilife-observation-v1', value: observation.content,
          validFrom: source.occurredAt }];
      } },
      admission: { load: async (_tx: SqlSession, request: SourceAdmissionRequestDto): Promise<SourceAdmissionDecisionDto> => {
        const observation = JSON.parse(request.source.content) as IntelligenceObservation;
        return { schemaVersion: CORE_SCHEMA_VERSION, observationIds: [request.source.id],
          storageAuthorized: allowed(request.source.userId), sensitive: observation.sensitive,
          sensitiveConfirmed: false, explicitlyDenied: false };
      } }, minimumObservations: 2, outboxLeaseMs: 30000, nextLeaseToken: (): string => crypto.nextId() });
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
    for (const observation of observations) await this.ingestWork(namespace, observation);
  }

  async ingest(namespace: string, observation: IntelligenceObservation): Promise<string> {
    return this.serial<string>((): Promise<string> => this.ingestWork(namespace, observation));
  }
  async upsertEvidence(namespace: string, observation: IntelligenceObservation): Promise<string> {
    return this.serial<string>(async (): Promise<string> => {
      const previous = await this.db.query<IntelligenceImportRow>('SELECT source_id, fingerprint FROM dongni_pi_imports WHERE user_id = ? AND namespace = ? AND item_key = ?', [this.userId, namespace, observation.key]);
      if (previous.length > 0 && previous[0].fingerprint !== this.crypto.hash(JSON.stringify(observation))) {
        await this.deletion.delete({ schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId, sourceId: previous[0].source_id, occurredAt: this.clock() });
        await this.db.execute('DELETE FROM dongni_pi_imports WHERE user_id = ? AND namespace = ? AND item_key = ?', [this.userId, namespace, observation.key]);
      }
      return this.ingestWork(namespace, observation);
    });
  }
  private async ingestWork(namespace: string, observation: IntelligenceObservation): Promise<string> {
    this.session.assert(this.generation, this.userId);
    const content = JSON.stringify(observation); const fingerprint = this.crypto.hash(content);
    const result = await this.db.transaction(async (tx: SqlSession) => {
      const existing = await tx.query<IntelligenceImportRow>('SELECT item_key, source_id, fingerprint, external_id FROM dongni_pi_imports WHERE user_id = ? AND namespace = ? AND item_key = ?',
        [this.userId, namespace, observation.key]);
      if (existing.length > 0 && existing[0].fingerprint !== fingerprint) throw new Error('Reconcile changed observations before ingesting');
      const externalId = existing.length > 0 ? existing[0].external_id : JSON.stringify(['dongnilife-v1', namespace, observation.key, fingerprint, this.crypto.nextId()]);
      const source = await this.ingestion.ingest(tx, { schemaVersion: CORE_SCHEMA_VERSION, userId: this.userId,
        externalId, type: SourceType.Agent,
        content, contentHash: fingerprint, occurredAt: observation.occurredAt });
      await tx.execute('INSERT OR REPLACE INTO dongni_pi_imports VALUES (?, ?, ?, ?, ?, ?)',
        [this.userId, namespace, observation.key, source.id, fingerprint, externalId]);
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
      domains: domains.length === 0 ? undefined : domains, limit, cursor: coreCursor, now });
    const next: IntelligenceMemoryCursor | undefined = page.nextCursor === undefined ? undefined : { now, cursor: page.nextCursor };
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
