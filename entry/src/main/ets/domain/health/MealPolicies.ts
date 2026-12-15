import { compatFromNutrients, copyMeal, localMealDate, MEAL_CATEGORIES, MEAL_NUTRITION_SOURCES } from './MealModels';
import type { MealAttachment, MealCompatValues, MealDraft, MealFood, MealPortion, MealRecord } from './MealModels';
import { parseFlexibleMealTime } from './MealTime';
import { ESTIMATABLE_NUTRIENT_IDS, NUTRIENT_IDS, NUTRIENT_SOURCE_KINDS, NUTRIENT_UNITS, nutrientValue } from './NutritionModels';
import type { NutrientValue } from './NutritionModels';

const DUPLICATE_WINDOW_MS = 2 * 60 * 60 * 1000;
const NUTRIENT_VALUE_LIMIT = 1000000;
const MAX_FOODS_PER_MEAL = 50;
const MAX_ATTACHMENTS_PER_MEAL = 12;
const FOOD_NAME_MAX_LENGTH = 100;
const PORTION_TEXT_MAX_LENGTH = 120;
const PORTION_UNIT_MAX_LENGTH = 16;
const NUTRITION_SOURCE_MAX_LENGTH = 24;
const DISH_NAME_MAX_LENGTH = 100;
const RECORD_SOURCE_MAX_LENGTH = 80;
const SOURCE_KEY_MAX_LENGTH = 512;
const NOTES_MAX_LENGTH = 8000;
const ATTACHMENT_PATH_MAX_LENGTH = 2048;
const ATTACHMENT_HASH_MAX_LENGTH = 128;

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
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0 || value > NUTRIENT_VALUE_LIMIT) {
    throw new Error(label + '必须是有效的非负数值');
  }
  return value;
}

function positiveNutrient(value: number | undefined, label: string): number {
  const nutrient = mealNutrient(value, label);
  if (nutrient === undefined || nutrient <= 0) {
    throw new Error(label + '必须是有效的正数');
  }
  return nutrient;
}

function validateNutrients(values: NutrientValue[] | undefined): NutrientValue[] | undefined {
  if (values === undefined) return undefined;
  if (!Array.isArray(values) || values.length > NUTRIENT_IDS.length) throw new Error('营养项数量无效');
  const seen = new Set<string>();
  const result: NutrientValue[] = [];
  for (const item of values) {
    if (item === null || typeof item !== 'object' || NUTRIENT_IDS.indexOf(item.id) < 0) throw new Error('营养项标识无效');
    if (seen.has(item.id)) throw new Error('营养项重复：' + item.id);
    seen.add(item.id);
    if (item.unit !== NUTRIENT_UNITS[item.id]) throw new Error('营养项单位无效：' + item.id);
    if (NUTRIENT_SOURCE_KINDS.indexOf(item.source) < 0) throw new Error('营养项来源无效：' + item.id);
    if (item.source === 'estimate' && ESTIMATABLE_NUTRIENT_IDS.indexOf(item.id) < 0) {
      throw new Error('模型估算仅限热量和三大营养素：' + item.id);
    }
    const value = mealNutrient(item.value, '营养值');
    if (value === undefined) throw new Error('营养值不能为空：' + item.id);
    result.push(nutrientValue(item.id, value, item.source));
  }
  return result;
}

function validatePortion(amount: MealPortion | undefined): MealPortion | undefined {
  if (amount === undefined) return undefined;
  return {
    amount: positiveNutrient(amount.amount, '份量数值'),
    unit: mealText(amount.unit, PORTION_UNIT_MAX_LENGTH, '份量单位')
  };
}

function validateFood(food: MealFood): MealFood {
  const nutritionSource = mealText(food.nutritionSource, NUTRITION_SOURCE_MAX_LENGTH, '营养来源');
  if (MEAL_NUTRITION_SOURCES.indexOf(nutritionSource) < 0) {
    throw new Error('营养来源无效');
  }
  const calories = mealNutrient(food.calories, '热量');
  const protein = mealNutrient(food.protein, '蛋白质');
  const fat = mealNutrient(food.fat, '脂肪');
  const carbs = mealNutrient(food.carbs, '碳水');
  const nutrients = validateNutrients(food.nutrients);
  if (nutritionSource === 'unknown' && nutrients === undefined &&
    (calories !== undefined || protein !== undefined || fat !== undefined || carbs !== undefined)) {
    throw new Error('已填写的营养值需要标明来源');
  }
  const legacy: MealCompatValues = { calories: calories, protein: protein, fat: fat, carbs: carbs, nutritionSource: nutritionSource };
  const compat = nutrients === undefined ? legacy : compatFromNutrients(nutrients);
  const result: MealFood = { name: mealText(food.name, FOOD_NAME_MAX_LENGTH, '食物名称'),
    portion: mealText(food.portion, PORTION_TEXT_MAX_LENGTH, '份量', false), calories: compat.calories, protein: compat.protein,
    fat: compat.fat, carbs: compat.carbs, nutritionSource: compat.nutritionSource };
  if (nutrients !== undefined) result.nutrients = nutrients;
  const amount = validatePortion(food.amount);
  if (amount !== undefined) result.amount = amount;
  if (food.dish !== undefined) result.dish = mealText(food.dish, DISH_NAME_MAX_LENGTH, '菜名', false);
  return result;
}

export function validateMealDraft(draft: MealDraft): MealDraft {
  if (!MEAL_CATEGORIES.includes(draft.category)) {
    throw new Error('请选择有效的餐别');
  }
  if (!Array.isArray(draft.foods) || draft.foods.length === 0 || draft.foods.length > MAX_FOODS_PER_MEAL) {
    throw new Error('请填写 1 至 ' + MAX_FOODS_PER_MEAL.toString() + ' 种食物');
  }
  if (!Array.isArray(draft.attachments) || draft.attachments.length > MAX_ATTACHMENTS_PER_MEAL) {
    throw new Error('最多可添加 ' + MAX_ATTACHMENTS_PER_MEAL.toString() + ' 张图片');
  }
  return {
    category: draft.category,
    eatenAt: canonicalMealTime(draft.eatenAt),
    foods: draft.foods.map<MealFood>((food: MealFood): MealFood => validateFood(food)),
    attachments: draft.attachments.map<MealAttachment>((item: MealAttachment): MealAttachment => ({
      path: mealText(item.path, ATTACHMENT_PATH_MAX_LENGTH, '图片路径'),
      hash: mealText(item.hash, ATTACHMENT_HASH_MAX_LENGTH, '图片指纹').toLowerCase()
    })),
    source: mealText(draft.source, RECORD_SOURCE_MAX_LENGTH, '记录来源'),
    sourceKey: mealText(draft.sourceKey, SOURCE_KEY_MAX_LENGTH, '来源标识'),
    notes: draft.notes === undefined ? undefined : mealText(draft.notes, NOTES_MAX_LENGTH, '备注', false)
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
      Math.abs(new Date(record.eatenAt).getTime() - inputTime) <= DUPLICATE_WINDOW_MS &&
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
