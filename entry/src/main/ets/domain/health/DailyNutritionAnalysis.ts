import { findFoodNutrient, localMealDate, mealAdvice, mealCategoryLabel, mealSuggestions, summarizeMeals } from './MealModels';
import type { MealFood, MealRecord } from './MealModels';
import { NUTRIENT_IDS } from './NutritionModels';
import type { NutrientId } from './NutritionModels';
import { pad2 } from './HealthFormat';

export type DailyAnalysisSource = 'model' | 'template';

export interface DailyFoodFacts {
  name: string;
  portion: string;
  grams: number | undefined;
  calories: number | undefined;
  protein: number | undefined;
  fat: number | undefined;
  carbs: number | undefined;
}

export interface DailyMealFacts {
  category: string;
  time: string;
  foods: DailyFoodFacts[];
}

export interface DailyTotals {
  calories: number | undefined;
  protein: number | undefined;
  fat: number | undefined;
  carbs: number | undefined;
}

export interface DailyNutritionFacts {
  date: string;
  meals: DailyMealFacts[];
  totals: DailyTotals;
  foodsLackingNutrition: number;
}

export interface DailyAnalysisText {
  summary: string;
  suggestions: string[];
}

export interface DailyNutritionAnalysis extends DailyAnalysisText {
  date: string;
  generatedBy: DailyAnalysisSource;
}

export type DailyAnalysisModelCall = (prompt: string) => Promise<string>;

const GRAM_UNIT: string = 'g';
const VALUE_PRECISION: number = 10;
const MAX_SUMMARY_LENGTH: number = 120;
const MIN_SUGGESTIONS: number = 1;
const MAX_SUGGESTIONS: number = 3;
const MAX_SUGGESTION_LENGTH: number = 60;
const JSON_FENCE_PATTERN: RegExp = /^```(?:json)?\s*|\s*```$/g;

interface DailyAnalysisProbe {
  summary?: string;
  suggestions?: string[];
}

interface NutrientSums {
  sum: Record<string, number>;
  known: Record<string, number>;
}

function rounded(value: number): number {
  return Math.round(value * VALUE_PRECISION) / VALUE_PRECISION;
}

function mealTimeLabel(eatenAt: string): string {
  const date = new Date(eatenAt);
  return pad2(date.getHours()) + ':' + pad2(date.getMinutes());
}

function isOnDate(record: MealRecord, date: string): boolean {
  return localMealDate(record.eatenAt) === date;
}

function addSums(sums: NutrientSums, id: NutrientId, value: number): void {
  sums.sum[id] = (sums.sum[id] ?? 0) + value;
  sums.known[id] = (sums.known[id] ?? 0) + 1;
}

function totalOf(sums: NutrientSums, id: NutrientId): number | undefined {
  return (sums.known[id] ?? 0) === 0 ? undefined : rounded(sums.sum[id] ?? 0);
}

/** 某一天的用餐事实：逐餐列出食物、份量和四项营养数值，并给出全天合计；当天没有用餐记录时返回 null。 */
export function dailyNutritionFacts(records: MealRecord[], date: string): DailyNutritionFacts | null {
  const dayRecords = records.filter((record: MealRecord): boolean => isOnDate(record, date))
    .sort((left: MealRecord, right: MealRecord): number => left.eatenAt.localeCompare(right.eatenAt));
  if (dayRecords.length === 0) return null;
  const meals: DailyMealFacts[] = [];
  const sums: NutrientSums = { sum: {}, known: {} };
  let foodsLackingNutrition = 0;
  for (const record of dayRecords) {
    const foods: DailyFoodFacts[] = [];
    for (const food of record.foods) {
      const values: Record<string, number | undefined> = {};
      let complete = true;
      for (const id of NUTRIENT_IDS) {
        const value = findFoodNutrient(food, id);
        if (value === undefined) {
          complete = false;
          continue;
        }
        values[id] = rounded(value);
        addSums(sums, id, value);
      }
      if (!complete) foodsLackingNutrition++;
      foods.push({
        name: food.name, portion: food.portion,
        grams: food.amount !== undefined && food.amount.unit === GRAM_UNIT ? rounded(food.amount.amount) : undefined,
        calories: values['calories'], protein: values['protein'], fat: values['fat'], carbs: values['carbs']
      });
    }
    meals.push({ category: mealCategoryLabel(record.category), time: mealTimeLabel(record.eatenAt), foods: foods });
  }
  return {
    date: date, meals: meals, foodsLackingNutrition: foodsLackingNutrition,
    totals: {
      calories: totalOf(sums, 'calories'), protein: totalOf(sums, 'protein'),
      fat: totalOf(sums, 'fat'), carbs: totalOf(sums, 'carbs')
    }
  };
}

/** 当天记录的指纹：任何一餐的新增、修改或删除都会改变它。 */
export function dailyAnalysisFingerprint(records: MealRecord[], date: string): string {
  return records.filter((record: MealRecord): boolean => isOnDate(record, date))
    .map((record: MealRecord): string => record.id + ':' + record.updatedAt).sort().join('|');
}

export function buildDailyAnalysisPrompt(facts: DailyNutritionFacts): string {
  return '你是个人健康助手的每日营养分析模块。下面是用户某一天的用餐记录：每餐的时间、食物、份量和营养数值（数值多为估算，热量单位为 kcal，其余为 g），以及全天合计。\n' +
    JSON.stringify(facts) + '\n\n' +
    '只输出一个 JSON 对象，不要 Markdown 和解释，格式：{"summary":"…","suggestions":["…"]}\n' +
    'summary：用一到两句中文说明这一天的整体情况，指出哪一餐或哪类食物偏多、偏少，蛋白质是否充足；不超过 ' +
    MAX_SUMMARY_LENGTH.toString() + ' 字；不编造记录里没有的数值，缺少营养数值时如实说明。\n' +
    'suggestions：' + MIN_SUGGESTIONS.toString() + ' 到 ' + MAX_SUGGESTIONS.toString() +
    ' 条针对下一餐或第二天的具体建议，每条不超过 ' + MAX_SUGGESTION_LENGTH.toString() + ' 字，要能直接照着做。\n' +
    '语气自然，不说教；不做医疗诊断，不提疾病和药物。';
}

/** 解析模型的输出：JSON 之外的回答按一段现状说明处理，建议退回规则建议；内容不完整时返回 null。 */
export function parseDailyAnalysis(raw: string): DailyAnalysisText | null {
  const text = raw.trim().replace(JSON_FENCE_PATTERN, '').trim();
  if (text.length === 0) return null;
  let probe: DailyAnalysisProbe | null = null;
  try {
    probe = JSON.parse(text) as DailyAnalysisProbe;
  } catch (_) {
    return { summary: text.substring(0, MAX_SUMMARY_LENGTH), suggestions: [] };
  }
  if (probe === null || typeof probe !== 'object') return null;
  const summary = typeof probe.summary === 'string' ? probe.summary.trim() : '';
  if (summary.length === 0) return null;
  const suggestions: string[] = [];
  if (Array.isArray(probe.suggestions)) {
    for (const item of probe.suggestions) {
      const suggestion = typeof item === 'string' ? item.trim() : '';
      if (suggestion.length === 0 || suggestions.indexOf(suggestion) >= 0) continue;
      suggestions.push(suggestion.substring(0, MAX_SUGGESTION_LENGTH));
      if (suggestions.length === MAX_SUGGESTIONS) break;
    }
  }
  return { summary: summary.substring(0, MAX_SUMMARY_LENGTH), suggestions: suggestions };
}

/** 规则分析：不依赖模型，按三大营养素的供能占比给出结论和建议。 */
export function templateDailyAnalysis(records: MealRecord[], date: string): DailyAnalysisText {
  const summary = summarizeMeals(records, date);
  return { summary: mealAdvice(summary), suggestions: mealSuggestions(summary) };
}

/**
 * 生成某一天的每日营养分析：优先使用模型，模型不可用、调用失败或输出不完整时退回规则分析。
 * 模型没有给出建议时，补上规则建议。当天没有用餐记录时返回 null。
 */
export async function analyseDailyNutrition(records: MealRecord[], date: string,
  callModel: DailyAnalysisModelCall | undefined,
  onModelFailure?: (error: Error) => void): Promise<DailyNutritionAnalysis | null> {
  const facts = dailyNutritionFacts(records, date);
  if (facts === null) return null;
  const template = templateDailyAnalysis(records, date);
  let text: DailyAnalysisText | null = null;
  if (callModel !== undefined) {
    try {
      text = parseDailyAnalysis(await callModel(buildDailyAnalysisPrompt(facts)));
    } catch (error) {
      if (onModelFailure !== undefined) onModelFailure(error as Error);
    }
  }
  if (text === null) {
    return { date: date, summary: template.summary, suggestions: template.suggestions, generatedBy: 'template' };
  }
  return {
    date: date, summary: text.summary,
    suggestions: text.suggestions.length > 0 ? text.suggestions : template.suggestions,
    generatedBy: 'model'
  };
}
