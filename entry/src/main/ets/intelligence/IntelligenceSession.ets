import { TrustedUserContext } from '@personal-intelligence/core';
import type { SqlDatabase, SqlSession, SqlValue } from '@personal-intelligence/core';

export const INTELLIGENCE_IDENTITY_REQUIRED = '个人记忆服务暂不可用：尚未取得已验证的账号身份。';

// Supplied only by the host's server-verification adapter, never by a login boolean.
export interface VerifiedIntelligenceIdentity {
  subjectId: string;
  subjectGroupId: string;
  keyVersion: number;
  sessionRevision: string;
  expiresAt: string;
}

export class IntelligenceSession {
  private identity: VerifiedIntelligenceIdentity | undefined;
  private generation: number = 0;
  private binding: (identity: VerifiedIntelligenceIdentity) => boolean = (): boolean => true;
  private readonly listeners: (() => void)[] = [];
  private readonly clock: () => number;
  constructor(clock: () => number = Date.now) { this.clock = clock; }
  bind(check: (identity: VerifiedIntelligenceIdentity) => boolean): void { this.invalidate(); this.binding = check; }

  establish(input: VerifiedIntelligenceIdentity): void {
    TrustedUserContext.create(input.subjectId, input.subjectGroupId, input.keyVersion);
    const expires = new Date(input.expiresAt);
    if (!input.sessionRevision.trim() || !Number.isFinite(expires.getTime()) ||
      expires.toISOString() !== input.expiresAt || expires.getTime() <= this.clock()) throw new Error(INTELLIGENCE_IDENTITY_REQUIRED);
    this.invalidate();
    this.identity = { subjectId: input.subjectId, subjectGroupId: input.subjectGroupId, keyVersion: input.keyVersion,
      sessionRevision: input.sessionRevision, expiresAt: input.expiresAt };
  }

  require(): VerifiedIntelligenceIdentity {
    const current = this.identity;
    let currentBinding = false;
    try { currentBinding = current !== undefined && this.binding(current); } catch (_) {}
    if (current === undefined || Date.parse(current.expiresAt) <= this.clock() || !currentBinding) {
      if (current !== undefined) this.invalidate();
      throw new Error(INTELLIGENCE_IDENTITY_REQUIRED);
    }
    return { subjectId: current.subjectId, subjectGroupId: current.subjectGroupId, keyVersion: current.keyVersion,
      sessionRevision: current.sessionRevision, expiresAt: current.expiresAt };
  }

  capture(): number { this.require(); return this.generation; }
  revision(): number { return this.generation; }
  assert(generation: number, userId?: string): void {
    const current = this.require();
    if (generation !== this.generation || (userId !== undefined && userId !== current.subjectId)) {
      throw new Error(INTELLIGENCE_IDENTITY_REQUIRED);
    }
  }
  onInvalidate(listener: () => void): () => void {
    this.listeners.push(listener);
    return (): void => { const index = this.listeners.indexOf(listener); if (index >= 0) this.listeners.splice(index, 1); };
  }
  invalidate(): void {
    this.identity = undefined;
    this.generation += 1;
    this.listeners.slice().forEach((listener: () => void): void => { try { listener(); } catch (_) {} });
  }
}

export const personalIntelligenceSession: IntelligenceSession = new IntelligenceSession();

class GuardedIntelligenceSqlSession implements SqlSession {
  private readonly tx: SqlSession;
  private readonly check: () => void;
  constructor(tx: SqlSession,
    check: () => void) { this.tx = tx; this.check = check; }
  async execute(sql: string, parameters: SqlValue[]): Promise<number> {
    this.check();
    const changed = await this.tx.execute(sql, parameters);
    this.check();
    return changed;
  }
  async query<T>(sql: string, parameters: SqlValue[]): Promise<T[]> {
    this.check();
    const rows = await this.tx.query<T>(sql, parameters);
    this.check();
    return rows;
  }
}

export class GuardedIntelligenceDatabase implements SqlDatabase {
  private readonly database: SqlDatabase;
  private readonly session: IntelligenceSession;
  private readonly generation: number;
  constructor(database: SqlDatabase,
    session: IntelligenceSession,
    generation: number) { this.database = database; this.session = session; this.generation = generation; }
  async transaction<T>(work: (tx: SqlSession) => Promise<T>): Promise<T> {
    this.session.assert(this.generation);
    return this.database.transaction<T>(async (tx: SqlSession): Promise<T> => {
      const check = (): void => this.session.assert(this.generation);
      const result = await work(new GuardedIntelligenceSqlSession(tx, check));
      check();
      return result;
    });
  }
  execute(sql: string, parameters: SqlValue[]): Promise<number> {
    return this.transaction<number>((tx: SqlSession): Promise<number> => tx.execute(sql, parameters));
  }
  query<T>(sql: string, parameters: SqlValue[]): Promise<T[]> {
    return this.transaction<T[]>((tx: SqlSession): Promise<T[]> => tx.query<T>(sql, parameters));
  }
}
