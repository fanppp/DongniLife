import { copyMeal, localMealDate, MEAL_CATEGORIES } from './MealModels';
import type { MealAttachment, MealDraft, MealFood, MealRecord } from './MealModels';
import { parseFlexibleMealTime } from './MealTime';

const TWO_HOURS = 2 * 60 * 60 * 1000;

export interface MealDuplicateMatch {
  record: MealRecord;
  reason: string;
}

export function canonicalMealTime(value: string): string {
  // 宽松归一化：ISO/日期+时刻/仅时刻/仅日期/中文与相对日期都收（MealTime），
  // 不再只认严格 ISO 而把"今天12:30"这类合理表述一律打成「时间无效」。
  const iso = parseFlexibleMealTime(value);
  if (iso === null) {
    throw new Error('用餐时间无法理解，请用"YYYY-MM-DD HH:mm"或"今天 12:30"这样的写法');
  }
  return iso;
}

function mealText(value: string, limit: number, label: string, required: boolean = true): string {
  if (typeof value !== 'string' || value.length > limit) {
    throw new Error(label + '长度或格式无效');
  }
  const text = value.trim();
  if (required && text.length === 0) {
    throw new Error(label + '不能为空');
  }
  return text;
}

function mealNutrient(value: number | undefined, label: string): number | undefined {
  if (value === undefined) {
    return undefined;
  }
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0 || value > 1000000) {
    throw new Error(label + '必须是有效的非负数值');
  }
  return value;
}

function validateFood(food: MealFood): MealFood {
  const nutritionSource = mealText(food.nutritionSource, 24, '营养来源');
  if (nutritionSource !== 'user' && nutritionSource !== 'estimate' && nutritionSource !== 'unknown') {
    throw new Error('营养来源无效');
  }
  const calories = mealNutrient(food.calories, '热量');
  const protein = mealNutrient(food.protein, '蛋白质');
  const fat = mealNutrient(food.fat, '脂肪');
  const carbs = mealNutrient(food.carbs, '碳水');
  if (nutritionSource === 'unknown' &&
    (calories !== undefined || protein !== undefined || fat !== undefined || carbs !== undefined)) {
    throw new Error('已填写的营养值需要标明来源');
  }
  return {
    name: mealText(food.name, 100, '食物名称'),
    portion: mealText(food.portion, 120, '份量', false),
    calories, protein, fat, carbs, nutritionSource
  };
}

export function validateMealDraft(draft: MealDraft): MealDraft {
  if (!MEAL_CATEGORIES.includes(draft.category)) {
    throw new Error('请选择有效的餐别');
  }
  if (!Array.isArray(draft.foods) || draft.foods.length === 0 || draft.foods.length > 50) {
    throw new Error('请填写 1 至 50 种食物');
  }
  if (!Array.isArray(draft.attachments) || draft.attachments.length > 12) {
    throw new Error('最多可添加 12 张图片');
  }
  return {
    category: draft.category,
    eatenAt: canonicalMealTime(draft.eatenAt),
    foods: draft.foods.map<MealFood>((food: MealFood): MealFood => validateFood(food)),
    attachments: draft.attachments.map<MealAttachment>((item: MealAttachment): MealAttachment => ({
      path: mealText(item.path, 2048, '图片路径'),
      hash: mealText(item.hash, 128, '图片指纹').toLowerCase()
    })),
    source: mealText(draft.source, 80, '记录来源'),
    sourceKey: mealText(draft.sourceKey, 512, '来源标识'),
    notes: draft.notes === undefined ? undefined : mealText(draft.notes, 8000, '备注', false)
  };
}

function foodNames(foods: MealFood[]): Set<string> {
  const names = new Set<string>();
  for (const food of foods) {
    const normalized = food.name.normalize('NFKC').toLowerCase().replace(/[\s\p{P}]+/gu, '');
    if (normalized.length > 0) {
      names.add(normalized);
    }
  }
  return names;
}

function overlap(first: Set<string>, second: Set<string>): boolean {
  let shared = 0;
  first.forEach((name: string): void => {
    if (second.has(name)) {
      shared++;
    }
  });
  const unionSize = first.size + second.size - shared;
  return shared > 0 && shared * 2 >= unionSize;
}

export function findMealDuplicates(draft: MealDraft, records: MealRecord[], updateId?: string): MealDuplicateMatch[] {
  const inputNames = foodNames(draft.foods);
  const inputDate = localMealDate(draft.eatenAt);
  const inputTime = new Date(draft.eatenAt).getTime();
  const hashes = new Set<string>();
  draft.attachments.forEach((item: MealAttachment): void => { hashes.add(item.hash.toLowerCase()); });
  const matches: MealDuplicateMatch[] = [];
  for (const record of records) {
    if (record.id === updateId) {
      continue;
    }
    const sameImage = record.attachments.some((item: MealAttachment): boolean => hashes.has(item.hash.toLowerCase()));
    const closeMeal = record.category === draft.category && localMealDate(record.eatenAt) === inputDate &&
      Math.abs(new Date(record.eatenAt).getTime() - inputTime) <= TWO_HOURS &&
      overlap(inputNames, foodNames(record.foods));
    if (sameImage || closeMeal) {
      matches.push({
        record: copyMeal(record),
        reason: sameImage ? '包含相同的图片' : '同一天同餐别、用餐时间接近且食物重合'
      });
    }
  }
  return matches.sort((first: MealDuplicateMatch, second: MealDuplicateMatch): number =>
    first.record.id.localeCompare(second.record.id));
}
