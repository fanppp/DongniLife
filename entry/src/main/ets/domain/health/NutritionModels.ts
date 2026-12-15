export type NutrientId = 'calories' | 'protein' | 'fat' | 'carbs' | 'sugars' | 'saturatedFat' | 'fiber' | 'monounsaturatedFat' |
  'polyunsaturatedFat' | 'transFat' | 'cholesterol' | 'sodium' | 'potassium' | 'calcium' | 'magnesium' | 'iron' | 'zinc' |
  'phosphorus' | 'vitaminC' | 'vitaminA' | 'vitaminD' | 'vitaminB6' | 'vitaminB12' | 'niacin';

export const NUTRIENT_IDS: NutrientId[] = ['calories', 'protein', 'fat', 'carbs', 'sugars', 'saturatedFat', 'fiber', 'monounsaturatedFat',
  'polyunsaturatedFat', 'transFat', 'cholesterol', 'sodium', 'potassium', 'calcium', 'magnesium', 'iron', 'zinc', 'phosphorus',
  'vitaminC', 'vitaminA', 'vitaminD', 'vitaminB6', 'vitaminB12', 'niacin'];

export const MACRO_NUTRIENT_IDS: NutrientId[] = ['calories', 'protein', 'fat', 'carbs'];

export const NUTRIENT_UNITS: Record<NutrientId, string> = {
  calories: 'kcal', protein: 'g', fat: 'g', carbs: 'g', sugars: 'g', saturatedFat: 'g', fiber: 'g', monounsaturatedFat: 'g',
  polyunsaturatedFat: 'g', transFat: 'g', cholesterol: 'mg', sodium: 'mg', potassium: 'mg', calcium: 'mg', magnesium: 'mg',
  iron: 'mg', zinc: 'mg', phosphorus: 'mg', vitaminC: 'mg', vitaminA: 'μgRAE', vitaminD: 'μg', vitaminB6: 'mg', vitaminB12: 'μg',
  niacin: 'mg'
};

export const NUTRIENT_LABELS: Record<NutrientId, string> = {
  calories: '热量', protein: '蛋白质', fat: '脂肪', carbs: '碳水化合物', sugars: '糖', saturatedFat: '饱和脂肪', fiber: '膳食纤维',
  monounsaturatedFat: '单不饱和脂肪', polyunsaturatedFat: '多不饱和脂肪', transFat: '反式脂肪', cholesterol: '胆固醇', sodium: '钠',
  potassium: '钾', calcium: '钙', magnesium: '镁', iron: '铁', zinc: '锌', phosphorus: '磷', vitaminC: '维生素 C', vitaminA: '维生素 A',
  vitaminD: '维生素 D', vitaminB6: '维生素 B6', vitaminB12: '维生素 B12', niacin: '烟酸'
};

export function isNutrientId(value: string): boolean {
  return NUTRIENT_IDS.indexOf(value as NutrientId) >= 0;
}

/** 营养值的来源只有三种：用户给出、包装标签、模型估算。 */
export type NutrientSourceKind = 'user' | 'label' | 'estimate';

export const NUTRIENT_SOURCE_KINDS: NutrientSourceKind[] = ['user', 'label', 'estimate'];

export const NUTRIENT_SOURCE_LABELS: Record<NutrientSourceKind, string> = {
  user: '用户提供', label: '包装标签', estimate: '模型估算'
};

export interface NutrientValue {
  id: NutrientId;
  unit: string;
  value: number;
  source: NutrientSourceKind;
}

export const ESTIMATABLE_NUTRIENT_IDS: NutrientId[] = ['calories', 'protein', 'fat', 'carbs'];

export function nutrientValue(id: NutrientId, value: number, source: NutrientSourceKind): NutrientValue {
  return { id: id, unit: NUTRIENT_UNITS[id], value: value, source: source };
}

export function findNutrient(values: NutrientValue[] | undefined, id: NutrientId): NutrientValue | undefined {
  if (values === undefined) return undefined;
  return values.find((item: NutrientValue): boolean => item.id === id);
}
