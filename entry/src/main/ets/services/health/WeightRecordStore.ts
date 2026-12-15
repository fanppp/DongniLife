import { copyWeight, validateWeightInput, validateWeightMeasurement, WEIGHT_RECORD_VERSION_START } from '../../domain/health/WeightModels';
import type { WeightChanges, WeightRecord, WeightRecordDocument, WeightSaveInput } from '../../domain/health/WeightModels';

export interface WeightRecordPersistence {
  load(): WeightRecordDocument;
  save(document: WeightRecordDocument, assertOperation?: () => void): void | Promise<void>;
}

export class WeightRecordStore {
  private queue: Promise<void> = Promise.resolve<void>(undefined);
  private readonly persistence: WeightRecordPersistence;
  private readonly now: () => Date;
  private readonly newId: () => string;
  private readonly assertAccess: () => void;

  constructor(persistence: WeightRecordPersistence, now: () => Date, newId: () => string,
    assertAccess: () => void = (): void => {}) {
    this.persistence = persistence;
    this.now = now;
    this.newId = newId;
    this.assertAccess = assertAccess;
  }

  list(): WeightRecord[] {
    return this.read().records.sort((first: WeightRecord, second: WeightRecord): number =>
      second.measuredAt.localeCompare(first.measuredAt) || second.createdAt.localeCompare(first.createdAt) ||
      first.id.localeCompare(second.id));
  }

  get(id: string): WeightRecord | null {
    return this.read().records.find((record: WeightRecord): boolean => record.id === id) ?? null;
  }

  /** 同一 sourceKey 重试返回同一条记录；该 sourceKey 被删除过则不再恢复。同一天允许多次称重。 */
  save(input: WeightSaveInput, assertOperation?: () => void): Promise<WeightRecord | null> {
    return this.serial<WeightRecord | null>(async (): Promise<WeightRecord | null> => {
      const guard = (): void => { this.assertAccess(); if (assertOperation !== undefined) assertOperation(); };
      guard();
      const validated = validateWeightInput(input);
      const document = this.read();
      const existing = document.records.find((record: WeightRecord): boolean => record.sourceKey === validated.sourceKey);
      if (existing !== undefined) return copyWeight(existing);
      if (document.deletedSourceKeys.indexOf(validated.sourceKey) >= 0) return null;
      const timestamp = this.now().toISOString();
      const id = this.newId();
      if (id.length === 0 || document.records.some((record: WeightRecord): boolean => record.id === id)) {
        throw new Error('无法生成唯一的体重记录标识');
      }
      const record: WeightRecord = {
        id: id, measuredAt: validated.measuredAt, kg: validated.kg, note: validated.note, createdAt: timestamp,
        updatedAt: timestamp, sourceKey: validated.sourceKey, version: WEIGHT_RECORD_VERSION_START
      };
      document.records.push(record);
      await this.commit(document, assertOperation);
      return copyWeight(record);
    });
  }

  update(id: string, version: number, changes: WeightChanges, assertOperation?: () => void): Promise<WeightRecord> {
    return this.serial<WeightRecord>(async (): Promise<WeightRecord> => {
      const guard = (): void => { this.assertAccess(); if (assertOperation !== undefined) assertOperation(); };
      guard();
      const validated = validateWeightMeasurement(changes.kg, changes.measuredAt, changes.note);
      const document = this.read();
      const index = document.records.findIndex((record: WeightRecord): boolean => record.id === id);
      if (index < 0) throw new Error('体重记录已删除');
      const current = copyWeight(document.records[index]);
      if (current.version !== version) throw new Error('体重记录已变化，请重新打开后编辑');
      const record: WeightRecord = {
        id: current.id, measuredAt: validated.measuredAt, kg: validated.kg, note: validated.note,
        createdAt: current.createdAt, updatedAt: this.now().toISOString(), sourceKey: current.sourceKey,
        version: current.version + 1
      };
      guard();
      document.records[index] = record;
      await this.commit(document, assertOperation);
      return copyWeight(record);
    });
  }

  remove(id: string, assertOperation?: () => void): Promise<boolean> {
    return this.serial<boolean>(async (): Promise<boolean> => {
      const guard = (): void => { this.assertAccess(); if (assertOperation !== undefined) assertOperation(); };
      guard();
      const document = this.read();
      const index = document.records.findIndex((record: WeightRecord): boolean => record.id === id);
      if (index < 0) return false;
      const removed = document.records.splice(index, 1)[0];
      document.deletedSourceKeys.push(removed.sourceKey);
      await this.commit(document, assertOperation);
      return true;
    });
  }

  private read(): WeightRecordDocument {
    this.assertAccess();
    const document = this.persistence.load();
    return {
      records: document.records.map((record: WeightRecord): WeightRecord => copyWeight(record)),
      deletedSourceKeys: document.deletedSourceKeys.slice()
    };
  }

  private async commit(document: WeightRecordDocument, assertOperation?: () => void): Promise<void> {
    const guard = (): void => {
      this.assertAccess();
      if (assertOperation !== undefined) assertOperation();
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
