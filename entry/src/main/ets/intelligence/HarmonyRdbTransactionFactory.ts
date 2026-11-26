import { relationalStore } from '@kit.ArkData';
import type { HarmonySqlTransaction, HarmonySqlTransactionFactory, SqlValue } from './HarmonySqlDatabase';

class HarmonyRdbTransaction implements HarmonySqlTransaction {
  constructor(private readonly transaction: relationalStore.Transaction) {}
  async execute(sql: string, parameters: SqlValue[]): Promise<void> {
    await this.transaction.execute(sql, parameters);
  }
  async query<T>(sql: string, parameters: SqlValue[]): Promise<T[]> {
    const result = await this.transaction.querySql(sql, parameters);
    try {
      const rows: T[] = [];
      while (result.goToNextRow()) rows.push(result.getRow() as T);
      return rows;
    } finally { result.close(); }
  }
  async commit(): Promise<void> { await this.transaction.commit(); }
  async rollback(): Promise<void> { await this.transaction.rollback(); }
}

export class HarmonyRdbTransactionFactory implements HarmonySqlTransactionFactory {
  constructor(private readonly store: relationalStore.RdbStore) {}
  async begin(): Promise<HarmonySqlTransaction> {
    const tx = await this.store.createTransaction({ transactionType: relationalStore.TransactionType.IMMEDIATE });
    return new HarmonyRdbTransaction(tx);
  }
}
