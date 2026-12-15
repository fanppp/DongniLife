import { copyMeal, copyMealFood, copyNutrientValues, MEAL_RECORD_VERSION_START } from '../../domain/health/MealModels';
import type { MealAttachment, MealDraft, MealFood, MealRecord } from '../../domain/health/MealModels';
import { canonicalMealTime, findMealDuplicates, validateMealDraft } from '../../domain/health/MealPolicies';
import type { MealDuplicateMatch } from '../../domain/health/MealPolicies';
import type { NutrientValue } from '../../domain/health/NutritionModels';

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
  committed: boolean;
}

export interface MealFoodNutritionUpdate {
  index?: number;
  name?: string;
  values: NutrientValue[];
  clear: string[];
}

interface SaveAttempt {
  record: MealRecord | null;
  matches: MealDuplicateMatch[];
  snapshot: string;
}

function applyNutritionUpdate(foods: MealFood[], update: MealFoodNutritionUpdate): void {
  const wanted = update.name === undefined ? '' : update.name.trim();
  let index = update.index ?? -1;
  if (update.index === undefined) {
    const matches: number[] = [];
    for (let position = 0; position < foods.length; position++) {
      if (foods[position].name.trim() === wanted) matches.push(position);
    }
    if (matches.length !== 1) throw new Error('无法唯一定位食物：' + wanted);
    index = matches[0];
  }
  if (index < 0 || index >= foods.length) throw new Error('食物序号超出范围');
  const food = foods[index];
  if (wanted.length > 0 && food.name.trim() !== wanted) throw new Error('该序号的食物不是：' + wanted);
  const values = copyNutrientValues(food.nutrients) ?? [];
  const replaced: string[] = update.clear.slice();
  for (const value of update.values) replaced.push(value.id);
  const kept = values.filter((item: NutrientValue): boolean => replaced.indexOf(item.id) < 0);
  for (const value of copyNutrientValues(update.values) ?? []) kept.push(value);
  food.nutrients = kept;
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

  /**
   * 补全或更正指定食物的营养字段：只改营养，不改餐别、时间、份量与附件，因此不走重复确认。
   * version 必须等于打开时的记录版本；另一操作已更新或删除该记录时拒绝写入。
   */
  updateNutrition(id: string, version: number, updates: MealFoodNutritionUpdate[],
    assertOperation?: () => void): Promise<MealRecord> {
    return this.serial<MealRecord>(async (): Promise<MealRecord> => {
      const guard = (): void => {
        this.assertAccess();
        if (assertOperation !== undefined) assertOperation();
      };
      guard();
      const document = this.read();
      const index = document.records.findIndex((record: MealRecord): boolean => record.id === id);
      if (index < 0) throw new Error('用餐记录已删除');
      const current = copyMeal(document.records[index]);
      if (current.version !== version) throw new Error('用餐记录已变化，请重新打开后编辑');
      const foods = current.foods.map((food: MealFood): MealFood => copyMealFood(food));
      for (const update of updates) applyNutritionUpdate(foods, update);
      const draft: MealDraft = validateMealDraft({
        category: current.category, eatenAt: current.eatenAt, foods: foods, attachments: current.attachments,
        source: current.source, sourceKey: current.sourceKey, notes: current.notes
      });
      const record = this.createRecord(draft, document, current);
      guard();
      document.records[index] = record;
      await this.commit(document, assertOperation);
      return copyMeal(record);
    });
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
      if (others.length === 0) return { imported, skippedDeleted, committed: false };
      document.deletedSourceKeys = Array.from(deleted);
      await this.commit(document);
      return { imported, skippedDeleted, committed: true };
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
      const current = index < 0 ? null : copyMeal(document.records[index]);
      if (current === null || current.version !== beforeEdit.version || JSON.stringify(current) !== JSON.stringify(beforeEdit)) {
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
      createdAt: beforeEdit?.createdAt ?? timestamp, updatedAt: timestamp,
      version: beforeEdit === null ? MEAL_RECORD_VERSION_START : beforeEdit.version + 1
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
