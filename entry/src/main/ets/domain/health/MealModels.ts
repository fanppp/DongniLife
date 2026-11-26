export interface MealFood {
  name: string;
  portion: string;
  calories?: number;
  protein?: number;
  fat?: number;
  carbs?: number;
  nutritionSource: string;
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

export function mealAdvice(summary: MealDaySummary): string {
  if (summary.mealCount === 0) {
    return '今天还没有用餐记录。可先记录吃过的食物和份量。';
  }
  if (summary.missingCalories + summary.missingProtein + summary.missingFat + summary.missingCarbs > 0) {
    return '今天的营养统计仍有缺项。可补充食物份量及已知营养值，完善今日记录。';
  }
  const proteinEnergy = summary.protein * 4;
  const fatEnergy = summary.fat * 9;
  const carbsEnergy = summary.carbs * 4;
  const macroEnergy = proteinEnergy + fatEnergy + carbsEnergy;
  const suggestions: string[] = [];
  if (macroEnergy > 0) {
    if (proteinEnergy < macroEnergy * 0.10) {
      suggestions.push('蛋白质供能占比较低，下餐可搭配鸡蛋或豆腐');
    }
    if (fatEnergy > macroEnergy * 0.35) {
      suggestions.push('脂肪供能占比较高，下餐可少选油炸食物');
    }
    if (carbsEnergy > macroEnergy * 0.65) {
      suggestions.push('碳水化合物供能占比较高，下餐可给主食搭配蔬菜和蛋白质来源');
    }
  }
  if (suggestions.length > 0) {
    return '已记录食物中，' + suggestions.join('。') + '。';
  }
  return '可结合今天的用餐记录，留意接下来的餐食是否包含主食、蔬菜和蛋白质来源。';
}

export function copyMeal(record: MealRecord): MealRecord {
  return {
    id: record.id,
    category: record.category,
    eatenAt: record.eatenAt,
    foods: record.foods.map<MealFood>((food: MealFood): MealFood => ({
      name: food.name, portion: food.portion, calories: food.calories, protein: food.protein,
      fat: food.fat, carbs: food.carbs, nutritionSource: food.nutritionSource
    })),
    attachments: record.attachments.map<MealAttachment>((item: MealAttachment): MealAttachment => ({
      path: item.path, hash: item.hash
    })),
    source: record.source,
    sourceKey: record.sourceKey,
    notes: record.notes,
    createdAt: record.createdAt,
    updatedAt: record.updatedAt
  };
}
