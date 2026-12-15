export type NutrientId = 'calories' | 'protein' | 'fat' | 'carbs';

export const NUTRIENT_IDS: NutrientId[] = ['calories', 'protein', 'fat', 'carbs'];

export const NUTRIENT_UNITS: Record<NutrientId, string> = {
  calories: 'kcal', protein: 'g', fat: 'g', carbs: 'g'
};

export const NUTRIENT_LABELS: Record<NutrientId, string> = {
  calories: '热量', protein: '蛋白质', fat: '脂肪', carbs: '碳水化合物'
};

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

export function nutrientValue(id: NutrientId, value: number, source: NutrientSourceKind): NutrientValue {
  return { id: id, unit: NUTRIENT_UNITS[id], value: value, source: source };
}

export function findNutrient(values: NutrientValue[] | undefined, id: NutrientId): NutrientValue | undefined {
  if (values === undefined) return undefined;
  return values.find((item: NutrientValue): boolean => item.id === id);
}
