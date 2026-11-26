export type SqlValue = string | number | null;
export interface SqlSession {
  execute(sql: string, parameters: SqlValue[]): Promise<number>;
  query<T>(sql: string, parameters: SqlValue[]): Promise<T[]>;
}
export interface SqlDatabase extends SqlSession {
  transaction<T>(work: (session: SqlSession) => Promise<T>): Promise<T>;
}

export interface HarmonySqlTransaction {
  execute(sql: string, parameters: SqlValue[]): Promise<void>;
  query<T>(sql: string, parameters: SqlValue[]): Promise<T[]>;
  commit(): Promise<void>;
  rollback(): Promise<void>;
}
export interface HarmonySqlTransactionFactory { begin(): Promise<HarmonySqlTransaction>; }
interface AffectedRows { affected: number; }

class HarmonySqlSession implements SqlSession {
  constructor(private readonly transaction: HarmonySqlTransaction) {}
  async execute(sql: string, parameters: SqlValue[]): Promise<number> {
    await this.transaction.execute(sql, parameters);
    const result = await this.transaction.query<AffectedRows>('SELECT changes() AS affected', []);
    if (result.length !== 1 || !Number.isSafeInteger(result[0].affected) || result[0].affected < 0) throw new Error('Invalid affected row count');
    return result[0].affected;
  }
  async query<T>(sql: string, parameters: SqlValue[]): Promise<T[]> {
    return this.transaction.query<T>(sql, parameters);
  }
}

export class HarmonySqlDatabase implements SqlDatabase {
  private tail: Promise<void> = Promise.resolve();
  constructor(private readonly factory: HarmonySqlTransactionFactory) {}
  async transaction<T>(work: (session: SqlSession) => Promise<T>): Promise<T> {
    const previous = this.tail;
    let release: () => void = (): void => {};
    this.tail = new Promise<void>((resolve: () => void): void => { release = resolve; });
    await previous;
    try { return await this.runTransaction(work); } finally { release(); }
  }
  async settle(): Promise<void> { await this.tail; }
  private async runTransaction<T>(work: (session: SqlSession) => Promise<T>): Promise<T> {
    const tx = await this.factory.begin();
    try {
      const result = await work(new HarmonySqlSession(tx));
      await tx.commit();
      return result;
    } catch (error) {
      try { await tx.rollback(); } catch { /* Preserve the operation failure. */ }
      throw error;
    }
  }
  async execute(sql: string, parameters: SqlValue[]): Promise<number> {
    return this.transaction<number>(async (tx: SqlSession): Promise<number> => tx.execute(sql, parameters));
  }
  async query<T>(sql: string, parameters: SqlValue[]): Promise<T[]> {
    return this.transaction<T[]>(async (tx: SqlSession): Promise<T[]> => tx.query<T>(sql, parameters));
  }
}
