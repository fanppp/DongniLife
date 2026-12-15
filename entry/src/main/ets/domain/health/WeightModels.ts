import { parseFlexibleMealTime } from './MealTime';

export const WEIGHT_RECORD_VERSION_START: number = 1;
export const WEIGHT_NOTE_MAX_LENGTH: number = 200;
export const WEIGHT_SOURCE_KEY_MAX_LENGTH: number = 512;

export interface WeightRecord {
  id: string;
  measuredAt: string;
  kg: number;
  note?: string;
  createdAt: string;
  updatedAt: string;
  sourceKey: string;
  version: number;
}

export interface WeightRecordDocument {
  records: WeightRecord[];
  deletedSourceKeys: string[];
}

export interface WeightSaveInput {
  kg: number;
  measuredAt: string;
  note?: string;
  sourceKey: string;
}

export interface WeightChanges {
  kg: number;
  measuredAt: string;
  note?: string;
}

export function copyWeight(record: WeightRecord): WeightRecord {
  const copy: WeightRecord = {
    id: record.id, measuredAt: record.measuredAt, kg: record.kg, createdAt: record.createdAt,
    updatedAt: record.updatedAt, sourceKey: record.sourceKey, version: record.version ?? WEIGHT_RECORD_VERSION_START
  };
  if (record.note !== undefined) copy.note = record.note;
  return copy;
}

export function validateWeightMeasurement(kg: number, measuredAt: string, note?: string): WeightChanges {
  if (typeof kg !== 'number' || !Number.isFinite(kg) || kg <= 0) {
    throw new Error('体重必须是有效的正数（千克）');
  }
  const parsed = parseFlexibleMealTime(measuredAt);
  if (parsed === null) throw new Error('测量时间无法理解，请用"YYYY-MM-DD HH:mm"或"今天 07:30"这样的写法');
  const result: WeightChanges = { kg: kg, measuredAt: parsed };
  if (note !== undefined) {
    const trimmed = note.trim();
    if (trimmed.length > WEIGHT_NOTE_MAX_LENGTH) throw new Error('体重备注过长');
    if (trimmed.length > 0) result.note = trimmed;
  }
  return result;
}

export function validateWeightInput(input: WeightSaveInput): WeightSaveInput {
  const measurement = validateWeightMeasurement(input.kg, input.measuredAt, input.note);
  const sourceKey = input.sourceKey.trim();
  if (sourceKey.length === 0 || sourceKey.length > WEIGHT_SOURCE_KEY_MAX_LENGTH) throw new Error('体重记录来源标识无效');
  const result: WeightSaveInput = { kg: measurement.kg, measuredAt: measurement.measuredAt, sourceKey: sourceKey };
  if (measurement.note !== undefined) result.note = measurement.note;
  return result;
}

export function latestWeight(records: WeightRecord[]): WeightRecord | undefined {
  let latest: WeightRecord | undefined = undefined;
  for (const record of records) {
    if (latest === undefined || record.measuredAt > latest.measuredAt ||
      (record.measuredAt === latest.measuredAt && record.createdAt > latest.createdAt)) {
      latest = record;
    }
  }
  return latest;
}
