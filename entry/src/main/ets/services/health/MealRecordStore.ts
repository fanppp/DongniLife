import { copyMeal } from '../../domain/health/MealModels';
import type { MealAttachment, MealDraft, MealRecord } from '../../domain/health/MealModels';
import { canonicalMealTime, findMealDuplicates, validateMealDraft } from '../../domain/health/MealPolicies';
import type { MealDuplicateMatch } from '../../domain/health/MealPolicies';

export interface MealRecordDocument {
  records: MealRecord[];
  deletedSourceKeys: string[];
  legacyMigrationComplete?: boolean;
}

export interface MealRecordPersistence {
  load(): MealRecordDocument;
  // Asynchronous adapters call the guard just before publishing staged data.
  save(document: MealRecordDocument, assertOperation?: () => void): void | Promise<void>;
}

export interface LegacyMealEntry {
  id: string;
  draft: MealDraft;
  createdAt?: string;
}

export interface MealPartitionMergeResult {
  imported: number;
  skippedDeleted: number;
}

interface SaveAttempt {
  record: MealRecord | null;
  matches: MealDuplicateMatch[];
  snapshot: string;
}

export class MealRecordStore {
  private queue: Promise<void> = Promise.resolve<void>(undefined);
  private readonly persistence: MealRecordPersistence;
  private readonly now: () => Date;
  private readonly newId: () => string;
  private readonly assertAccess: () => void;
  private readonly relocateAttachment: (item: MealAttachment) => MealAttachment;

  constructor(persistence: MealRecordPersistence, now: () => Date, newId: () => string,
    assertAccess: () => void = (): void => {},
    relocateAttachment: (item: MealAttachment) => MealAttachment = (item: MealAttachment): MealAttachment => ({ path: item.path, hash: item.hash })) {
    this.persistence = persistence;
    this.now = now;
    this.newId = newId;
    this.assertAccess = assertAccess;
    this.relocateAttachment = relocateAttachment;
  }

  list(): MealRecord[] {
    return this.read().records.sort((first: MealRecord, second: MealRecord): number =>
      second.eatenAt.localeCompare(first.eatenAt) || second.createdAt.localeCompare(first.createdAt) ||
      first.id.localeCompare(second.id));
  }

  get(id: string): MealRecord | null {
    return this.read().records.find((record: MealRecord): boolean => record.id === id) ?? null;
  }

  async save(draft: MealDraft, confirm: (matches: MealDuplicateMatch[]) => Promise<boolean>,
    updateId?: string, assertOperation: () => void = (): void => {}): Promise<MealRecord | null> {
    assertOperation();
    const beforeEdit = updateId === undefined ? null : this.get(updateId);
    if (updateId !== undefined && beforeEdit === null) {
      throw new Error('用餐记录已删除');
    }
    const input = validateMealDraft({
      category: draft.category, eatenAt: draft.eatenAt, foods: draft.foods, attachments: draft.attachments,
      source: beforeEdit?.source ?? draft.source, sourceKey: beforeEdit?.sourceKey ?? draft.sourceKey,
      notes: draft.notes
    });
    let approved = '';
    while (true) {
      const attempt = await this.serial<SaveAttempt>(() => {
        assertOperation();
        return this.trySave(input, approved, beforeEdit, assertOperation);
      });
      if (attempt.matches.length === 0) {
        return attempt.record;
      }
      this.assertAccess();
      assertOperation();
      if (!await confirm(attempt.matches)) {
        return null;
      }
      this.assertAccess();
      approved = attempt.snapshot;
    }
  }

  remove(id: string, assertOperation?: () => void): Promise<boolean> {
    return this.serial<boolean>(async (): Promise<boolean> => {
      if (assertOperation !== undefined) {
        assertOperation();
      }
      const document = this.read();
      const index = document.records.findIndex((record: MealRecord): boolean => record.id === id);
      if (index < 0) {
        return false;
      }
      const removed = document.records.splice(index, 1)[0];
      document.deletedSourceKeys.push(removed.sourceKey);
      await this.commit(document, assertOperation);
      return true;
    });
  }

  async migrate(entries: LegacyMealEntry[]): Promise<number> {
    if (this.read().legacyMigrationComplete === true) {
      return 0;
    }
    const candidates = entries.map<LegacyMealEntry>((entry: LegacyMealEntry): LegacyMealEntry => ({
      id: entry.id,
      createdAt: entry.createdAt === undefined ? undefined : canonicalMealTime(entry.createdAt),
      draft: validateMealDraft({
        category: entry.draft.category, eatenAt: entry.draft.eatenAt, foods: entry.draft.foods,
        attachments: [], source: 'legacy', sourceKey: 'legacy:' + entry.id, notes: entry.draft.notes
      })
    }));
    return this.serial<number>(async (): Promise<number> => {
      const document = this.read();
      if (document.legacyMigrationComplete === true) {
        return 0;
      }
      const seen = new Set<string>(document.deletedSourceKeys);
      document.records.forEach((record: MealRecord): void => { seen.add(record.sourceKey); });
      let count = 0;
      for (const entry of candidates) {
        if (seen.has(entry.draft.sourceKey)) {
          continue;
        }
        const record = this.createRecord(entry.draft, document);
        record.createdAt = entry.createdAt ?? entry.draft.eatenAt;
        document.records.push(record);
        seen.add(record.sourceKey);
        count++;
      }
      document.legacyMigrationComplete = true;
      await this.commit(document);
      return count;
    });
  }

  /**
   * 合并其它身份分区的餐食记录（身份漂移修复）。
   * 按 id / sourceKey / 内容指纹去重；任一分区删除过的 sourceKey 绝不复活；
   * 不改动当前分区已有记录；无新增时不落盘。
   */
  async mergePartitions(others: MealRecordDocument[]): Promise<MealPartitionMergeResult> {
    return this.serial<MealPartitionMergeResult>(async (): Promise<MealPartitionMergeResult> => {
      const document = this.read();
      const ids = new Set<string>();
      const fingerprints = new Set<string>();
      const fingerprintOf = (record: MealRecord): string => JSON.stringify([
        record.category, record.eatenAt,
        record.foods.map((food) => [food.name, food.portion]),
        record.attachments.map((item) => item.hash)
      ]);
      let imported = 0;
      let skippedDeleted = 0;
      // 删除标记跨分区生效：任一分区删过的 sourceKey 绝不复活。
      const deleted = new Set<string>(document.deletedSourceKeys);
      others.forEach((other: MealRecordDocument): void => {
        other.deletedSourceKeys.forEach((key: string): void => { deleted.add(key); });
      });
      const keys = new Set<string>(deleted);
      document.records.forEach((record: MealRecord): void => {
        ids.add(record.id); keys.add(record.sourceKey); fingerprints.add(fingerprintOf(record));
      });
      others.forEach((other: MealRecordDocument): void => {
        other.records.forEach((record: MealRecord): void => {
          if (deleted.has(record.sourceKey)) { skippedDeleted++; return; }
          if (keys.has(record.sourceKey) || ids.has(record.id) || fingerprints.has(fingerprintOf(record))) return;
          const copy = copyMeal(record);
          if (!Number.isFinite(Date.parse(copy.eatenAt)) || copy.foods.length === 0) return;
          // 附件随迁：旧分区图片复制到当前分区 images/，路径重写，避免悬空引用。
          copy.attachments = copy.attachments.map((item) => this.relocateAttachment(item));
          document.records.push(copy);
          ids.add(copy.id); keys.add(copy.sourceKey); fingerprints.add(fingerprintOf(copy));
          imported++;
        });
      });
      if (imported > 0 || deleted.size > document.deletedSourceKeys.length) {
        document.deletedSourceKeys = Array.from(deleted);
        await this.commit(document);
      }
      return { imported, skippedDeleted };
    });
  }

  private async trySave(draft: MealDraft, approved: string, beforeEdit: MealRecord | null,
    assertOperation: () => void): Promise<SaveAttempt> {
    const document = this.read();
    let index = -1;
    if (beforeEdit === null) {
      const existing = document.records.find((record: MealRecord): boolean => record.sourceKey === draft.sourceKey);
      if (existing !== undefined || document.deletedSourceKeys.includes(draft.sourceKey)) {
        return { record: existing ?? null, matches: [], snapshot: '' };
      }
    } else {
      index = document.records.findIndex((record: MealRecord): boolean => record.id === beforeEdit.id);
      if (index < 0 || JSON.stringify(document.records[index]) !== JSON.stringify(beforeEdit)) {
        throw new Error('用餐记录已变化，请重新打开后编辑');
      }
    }

    const matches = findMealDuplicates(draft, document.records, beforeEdit?.id);
    const snapshot = JSON.stringify(matches);
    if (matches.length > 0 && snapshot !== approved) {
      return { record: null, matches, snapshot };
    }
    const record = this.createRecord(draft, document, beforeEdit);
    if (index < 0) {
      document.records.push(record);
    } else {
      document.records[index] = record;
    }
    await this.commit(document, assertOperation);
    return { record: copyMeal(record), matches: [], snapshot: '' };
  }

  private createRecord(draft: MealDraft, document: MealRecordDocument, beforeEdit: MealRecord | null = null): MealRecord {
    const timestamp = this.now().toISOString();
    const id = beforeEdit?.id ?? this.newId();
    if (id.length === 0 || (beforeEdit === null && document.records.some((record: MealRecord): boolean => record.id === id))) {
      throw new Error('无法生成唯一的用餐记录标识');
    }
    return {
      id, category: draft.category, eatenAt: draft.eatenAt, foods: draft.foods, attachments: draft.attachments,
      source: draft.source, sourceKey: draft.sourceKey, notes: draft.notes,
      createdAt: beforeEdit?.createdAt ?? timestamp, updatedAt: timestamp
    };
  }

  private read(): MealRecordDocument {
    this.assertAccess();
    const document = this.persistence.load();
    return {
      records: document.records.map<MealRecord>((record: MealRecord): MealRecord => copyMeal(record)),
      deletedSourceKeys: document.deletedSourceKeys.slice(),
      legacyMigrationComplete: document.legacyMigrationComplete
    };
  }

  private async commit(document: MealRecordDocument, assertOperation?: () => void): Promise<void> {
    const guard = (): void => {
      this.assertAccess();
      if (assertOperation !== undefined) {
        assertOperation();
      }
    };
    guard();
    await this.persistence.save(document, guard);
  }

  private serial<T>(work: () => Promise<T>): Promise<T> {
    const result = this.queue.then<T>(work);
    this.queue = result.then<void, void>((): void => {}, (): void => {});
    return result;
  }
}
