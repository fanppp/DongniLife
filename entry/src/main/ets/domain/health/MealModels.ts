import { NUTRIENT_IDS, NUTRIENT_SOURCE_KINDS, nutrientValue } from './NutritionModels';
import type { NutrientId, NutrientSourceKind, NutrientValue } from './NutritionModels';

export interface MealPortion {
  amount: number;
  unit: string;
}

export interface MealFood {
  name: string;
  portion: string;
  calories?: number;
  protein?: number;
  fat?: number;
  carbs?: number;
  nutritionSource: string;
  amount?: MealPortion;
  dish?: string;
  nutrients?: NutrientValue[];
}

export interface MealAttachment {
  path: string;
  hash: string;
}

export interface MealDraft {
  category: string;
  eatenAt: string;
  foods: MealFood[];
  attachments: MealAttachment[];
  source: string;
  sourceKey: string;
  notes?: string;
}

export interface MealRecord extends MealDraft {
  id: string;
  createdAt: string;
  updatedAt: string;
  version: number;
}

export interface MealCompatValues {
  calories: number | undefined;
  protein: number | undefined;
  fat: number | undefined;
  carbs: number | undefined;
  nutritionSource: string;
}

export interface MealDaySummary {
  date: string;
  mealCount: number;
  calories: number;
  protein: number;
  fat: number;
  carbs: number;
  missingCalories: number;
  missingProtein: number;
  missingFat: number;
  missingCarbs: number;
  estimated: boolean;
}

export const MEAL_CATEGORIES: string[] = ['breakfast', 'lunch', 'dinner', 'late', 'snack'];
export const MEAL_NUTRITION_SOURCES: string[] = ['user', 'estimate', 'unknown', 'label'];
export const MEAL_RECORD_VERSION_START: number = 1;

const LEGACY_SOURCES: Record<string, NutrientSourceKind> = { user: 'user', estimate: 'estimate', label: 'label' };
const SOURCE_PRIORITY: NutrientSourceKind[] = ['user', 'label', 'estimate'];
/** 旧版本写入的来源若本版本已不认识，数值保留并按用户填写读取。 */
const UNRECOGNISED_SOURCE_READS_AS: NutrientSourceKind = 'user';

export function mealCategoryLabel(category: string): string {
  switch (category) {
    case 'breakfast': return '早餐';
    case 'lunch': return '午餐';
    case 'dinner': return '晚餐';
    case 'late': return '夜宵';
    case 'snack': return '闲时';
    default: return '未知餐别';
  }
}

export function localMealDate(value: string | Date): string {
  const date = typeof value === 'string' ? new Date(value) : value;
  return [
    String(date.getFullYear()).padStart(4, '0'),
    String(date.getMonth() + 1).padStart(2, '0'),
    String(date.getDate()).padStart(2, '0')
  ].join('-');
}

export function compatNutrient(food: MealFood, id: NutrientId): number | undefined {
  switch (id) {
    case 'calories': return food.calories;
    case 'protein': return food.protein;
    case 'fat': return food.fat;
    case 'carbs': return food.carbs;
    default: return undefined;
  }
}

export function legacyFoodNutrients(food: MealFood): NutrientValue[] | undefined {
  const source = LEGACY_SOURCES[food.nutritionSource];
  if (source === undefined) return undefined;
  const values: NutrientValue[] = [];
  for (const id of NUTRIENT_IDS) {
    const value = compatNutrient(food, id);
    if (value !== undefined) values.push(nutrientValue(id, value, source));
  }
  return values;
}

export function foodNutrients(food: MealFood): NutrientValue[] {
  if (food.nutrients !== undefined) return food.nutrients;
  const legacy = legacyFoodNutrients(food);
  return legacy ?? [];
}

export function findFoodNutrient(food: MealFood, id: NutrientId): number | undefined {
  const item = food.nutrients === undefined ? undefined : food.nutrients.find((value: NutrientValue): boolean => value.id === id);
  return item === undefined ? compatNutrient(food, id) : item.value;
}

export function dominantNutrientSource(values: NutrientValue[]): string {
  for (const kind of SOURCE_PRIORITY) {
    if (values.some((item: NutrientValue): boolean => item.source === kind)) return kind;
  }
  return 'unknown';
}

export function compatFromNutrients(values: NutrientValue[]): MealCompatValues {
  const compat: MealCompatValues = { calories: undefined, protein: undefined, fat: undefined, carbs: undefined, nutritionSource: 'unknown' };
  for (const item of values) {
    if (item.id === 'calories') compat.calories = item.value;
    else if (item.id === 'protein') compat.protein = item.value;
    else if (item.id === 'fat') compat.fat = item.value;
    else if (item.id === 'carbs') compat.carbs = item.value;
  }
  compat.nutritionSource = dominantNutrientSource(values);
  return compat;
}

export function copyNutrientValues(values: NutrientValue[] | undefined): NutrientValue[] | undefined {
  if (values === undefined) return undefined;
  const copies: NutrientValue[] = [];
  for (const item of values) {
    if (NUTRIENT_IDS.indexOf(item.id) < 0) continue;
    const known = NUTRIENT_SOURCE_KINDS.indexOf(item.source) >= 0;
    copies.push({ id: item.id, unit: item.unit, value: item.value, source: known ? item.source : UNRECOGNISED_SOURCE_READS_AS });
  }
  return copies;
}

export function copyMealFood(food: MealFood): MealFood {
  const copy: MealFood = {
    name: food.name, portion: food.portion, calories: food.calories, protein: food.protein,
    fat: food.fat, carbs: food.carbs, nutritionSource: food.nutritionSource
  };
  if (food.nutrients === undefined) {
    const projected = legacyFoodNutrients(food);
    if (projected !== undefined) copy.nutrients = projected;
  } else {
    copy.nutrients = copyNutrientValues(food.nutrients) ?? [];
  }
  if (MEAL_NUTRITION_SOURCES.indexOf(food.nutritionSource) < 0) {
    copy.nutritionSource = dominantNutrientSource(copy.nutrients ?? []);
  }
  if (food.amount !== undefined) copy.amount = { amount: food.amount.amount, unit: food.amount.unit };
  if (food.dish !== undefined) copy.dish = food.dish;
  return copy;
}

export function summarizeMeals(records: MealRecord[], date: string): MealDaySummary {
  const summary: MealDaySummary = {
    date, mealCount: 0, calories: 0, protein: 0, fat: 0, carbs: 0,
    missingCalories: 0, missingProtein: 0, missingFat: 0, missingCarbs: 0, estimated: false
  };
  for (const record of records) {
    if (localMealDate(record.eatenAt) !== date) {
      continue;
    }
    summary.mealCount++;
    for (const food of record.foods) {
      summary.calories += food.calories ?? 0;
      summary.protein += food.protein ?? 0;
      summary.fat += food.fat ?? 0;
      summary.carbs += food.carbs ?? 0;
      summary.missingCalories += food.calories === undefined ? 1 : 0;
      summary.missingProtein += food.protein === undefined ? 1 : 0;
      summary.missingFat += food.fat === undefined ? 1 : 0;
      summary.missingCarbs += food.carbs === undefined ? 1 : 0;
      if (food.nutritionSource === 'estimate' &&
        (food.calories !== undefined || food.protein !== undefined || food.fat !== undefined || food.carbs !== undefined)) {
        summary.estimated = true;
      }
    }
  }
  return summary;
}

const KCAL_PER_GRAM_PROTEIN: number = 4;
const KCAL_PER_GRAM_CARBS: number = 4;
const KCAL_PER_GRAM_FAT: number = 9;
const PROTEIN_ENERGY_SHARE_LOW: number = 0.10;
const FAT_ENERGY_SHARE_HIGH: number = 0.35;
const CARBS_ENERGY_SHARE_HIGH: number = 0.65;
const NO_MEALS_ADVICE: string = '今天还没有用餐记录。可先记录吃过的食物和份量。';
const INCOMPLETE_NUTRITION_ADVICE: string = '今天的营养统计仍有缺项。可补充食物份量及已知营养值，完善今日记录。';
const BALANCED_MEAL_ADVICE: string = '可结合今天的用餐记录，留意接下来的餐食是否包含主食、蔬菜和蛋白质来源。';

/** 规则建议：三大营养素的供能占比偏离常见范围时，各给出一条针对下一餐的做法。 */
export function mealSuggestions(summary: MealDaySummary): string[] {
  const proteinEnergy = summary.protein * KCAL_PER_GRAM_PROTEIN;
  const fatEnergy = summary.fat * KCAL_PER_GRAM_FAT;
  const carbsEnergy = summary.carbs * KCAL_PER_GRAM_CARBS;
  const macroEnergy = proteinEnergy + fatEnergy + carbsEnergy;
  const suggestions: string[] = [];
  if (macroEnergy <= 0) {
    return suggestions;
  }
  if (proteinEnergy < macroEnergy * PROTEIN_ENERGY_SHARE_LOW) {
    suggestions.push('蛋白质供能占比较低，下餐可搭配鸡蛋或豆腐');
  }
  if (fatEnergy > macroEnergy * FAT_ENERGY_SHARE_HIGH) {
    suggestions.push('脂肪供能占比较高，下餐可少选油炸食物');
  }
  if (carbsEnergy > macroEnergy * CARBS_ENERGY_SHARE_HIGH) {
    suggestions.push('碳水化合物供能占比较高，下餐可给主食搭配蔬菜和蛋白质来源');
  }
  return suggestions;
}

export function mealAdvice(summary: MealDaySummary): string {
  if (summary.mealCount === 0) {
    return NO_MEALS_ADVICE;
  }
  if (summary.missingCalories + summary.missingProtein + summary.missingFat + summary.missingCarbs > 0) {
    return INCOMPLETE_NUTRITION_ADVICE;
  }
  const suggestions = mealSuggestions(summary);
  if (suggestions.length > 0) {
    return '已记录食物中，' + suggestions.join('。') + '。';
  }
  return BALANCED_MEAL_ADVICE;
}

export function copyMeal(record: MealRecord): MealRecord {
  return {
    id: record.id,
    category: record.category,
    eatenAt: record.eatenAt,
    foods: record.foods.map<MealFood>((food: MealFood): MealFood => copyMealFood(food)),
    attachments: record.attachments.map<MealAttachment>((item: MealAttachment): MealAttachment => ({
      path: item.path, hash: item.hash
    })),
    source: record.source,
    sourceKey: record.sourceKey,
    notes: record.notes,
    createdAt: record.createdAt,
    updatedAt: record.updatedAt,
    version: record.version ?? MEAL_RECORD_VERSION_START
  };
}
