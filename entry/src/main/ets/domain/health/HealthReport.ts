import { foodNutrients, localMealDate } from './MealModels';
import type { MealFood, MealRecord } from './MealModels';
import { NUTRIENT_IDS, NUTRIENT_LABELS, NUTRIENT_UNITS } from './NutritionModels';
import type { NutrientId } from './NutritionModels';
import type { WeightRecord } from './WeightModels';

export type ReportPeriodType = 'day' | 'week' | 'month';

export const REPORT_PERIOD_TYPES: ReportPeriodType[] = ['day', 'week', 'month'];
export const REPORT_PERIOD_LABELS: Record<ReportPeriodType, string> = { day: '日', week: '周', month: '月' };

const DAYS_PER_WEEK: number = 7;
const MONDAY_INDEX: number = 1;
const FIRST_DAY_OF_MONTH: number = 1;
const DAY_BEFORE_FIRST: number = 0;
const INCLUSIVE_DAY_COUNT: number = 1;
const ONE_MONTH: number = 1;
const PREVIOUS_STEP: number = -1;
const NEXT_STEP: number = 1;
const CONTRIBUTOR_LIMIT: number = 3;
const WEIGHT_CHANGE_MINIMUM_DAYS: number = 2;
const MS_PER_DAY: number = 24 * 60 * 60 * 1000;
const LOCAL_DATE_PATTERN: RegExp = /^(\d{4})-(\d{2})-(\d{2})$/;
const CONTRIBUTOR_NUTRIENTS: NutrientId[] = ['calories', 'protein', 'fat', 'carbs', 'fiber'];
export const MOVING_AVERAGE_WINDOW_DAYS: number = 7;
export const WEIGHT_TREND_DAYS: number = 30;
const TREND_START_OFFSET_DAYS: number = WEIGHT_TREND_DAYS - 1;

export interface ReportRange {
  type: ReportPeriodType;
  startDate: string;
  endDate: string;
  throughDate: string;
  ongoing: boolean;
  future: boolean;
  periodDays: number;
  validDays: number;
}

export interface NutrientReportItem {
  id: NutrientId;
  label: string;
  unit: string;
  total: number | undefined;
  dailyAverage: number | undefined;
  knownDays: number;
  knownItems: number;
}

export interface FoodContribution {
  key: string;
  name: string;
  amount: number;
}

export interface WeightPeriodSummary {
  measuredDays: number;
  change: number | undefined;
  firstDate: string;
  lastDate: string;
}

export interface HealthReport {
  type: ReportPeriodType;
  startDate: string;
  endDate: string;
  throughDate: string;
  ongoing: boolean;
  future: boolean;
  mealDays: number;
  validDays: number;
  periodDays: number;
  recordedItems: number;
  nutrients: NutrientReportItem[];
  contributors: Record<string, FoodContribution[]>;
  weight: WeightPeriodSummary;
}

export function localDateKey(date: Date): string {
  return localMealDate(date);
}

export function dateFromLocalKey(key: string): Date | undefined {
  const match = LOCAL_DATE_PATTERN.exec(key);
  if (match === null) return undefined;
  const date = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]));
  return localDateKey(date) === key ? date : undefined;
}

export function addCalendarDays(date: Date, days: number): Date {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate() + days);
}

export function daysBetween(start: Date, end: Date): number {
  const utcStart = Date.UTC(start.getFullYear(), start.getMonth(), start.getDate());
  const utcEnd = Date.UTC(end.getFullYear(), end.getMonth(), end.getDate());
  return Math.round((utcEnd - utcStart) / MS_PER_DAY);
}

function periodStart(type: ReportPeriodType, anchor: Date): Date {
  if (type === 'day') return new Date(anchor.getFullYear(), anchor.getMonth(), anchor.getDate());
  if (type === 'week') {
    const mondayBased = (anchor.getDay() + DAYS_PER_WEEK - MONDAY_INDEX) % DAYS_PER_WEEK;
    return addCalendarDays(new Date(anchor.getFullYear(), anchor.getMonth(), anchor.getDate()), -mondayBased);
  }
  return new Date(anchor.getFullYear(), anchor.getMonth(), FIRST_DAY_OF_MONTH);
}

function periodLengthDays(type: ReportPeriodType, start: Date): number {
  if (type === 'day') return 1;
  if (type === 'week') return DAYS_PER_WEEK;
  return daysBetween(start, new Date(start.getFullYear(), start.getMonth() + ONE_MONTH, FIRST_DAY_OF_MONTH));
}

export function reportRange(type: ReportPeriodType, anchor: Date, now: Date): ReportRange {
  const start = periodStart(type, anchor);
  const periodDays = periodLengthDays(type, start);
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const daysBeforeToday = daysBetween(start, today);
  const future = daysBeforeToday < 0;
  const throughDate = future ? '' : localDateKey(addCalendarDays(start, Math.min(daysBeforeToday, periodDays - 1)));
  return {
    type: type, startDate: localDateKey(start), endDate: localDateKey(addCalendarDays(start, periodDays - 1)),
    throughDate: throughDate, ongoing: !future && daysBeforeToday < periodDays, future: future,
    periodDays: periodDays, validDays: future ? 0 : Math.min(daysBeforeToday + INCLUSIVE_DAY_COUNT, periodDays)
  };
}

/** Moves the anchor to the previous or next period; month anchors are clamped to the target month's last day. */
export function shiftReportAnchor(type: ReportPeriodType, anchor: string, direction: number): string {
  const current = dateFromLocalKey(anchor);
  if (current === undefined) return anchor;
  const step = direction < 0 ? PREVIOUS_STEP : NEXT_STEP;
  if (type === 'day') return localDateKey(addCalendarDays(current, step));
  if (type === 'week') return localDateKey(addCalendarDays(current, step * DAYS_PER_WEEK));
  const lastDay = new Date(current.getFullYear(), current.getMonth() + step + ONE_MONTH, DAY_BEFORE_FIRST).getDate();
  return localDateKey(new Date(current.getFullYear(), current.getMonth() + step, Math.min(current.getDate(), lastDay)));
}

export function previousReportAnchor(type: ReportPeriodType, anchor: string): string {
  return shiftReportAnchor(type, anchor, PREVIOUS_STEP);
}

export function nextReportAnchor(type: ReportPeriodType, anchor: string): string {
  return shiftReportAnchor(type, anchor, NEXT_STEP);
}

function dishHeaders(foods: MealFood[]): string[] {
  const headers: string[] = [];
  for (const food of foods) {
    if (food.dish === undefined && foods.some((other: MealFood): boolean => other !== food && other.dish === food.name)) {
      headers.push(food.name);
    }
  }
  return headers;
}

export function countedFoods(record: MealRecord): MealFood[] {
  const headers = dishHeaders(record.foods);
  return record.foods.filter((food: MealFood): boolean => headers.indexOf(food.name) < 0);
}

export function buildHealthReport(records: MealRecord[], weights: WeightRecord[], range: ReportRange): HealthReport {
  const countedThrough = range.future ? '' : range.throughDate;
  const inRange = records.filter((record: MealRecord): boolean => {
    const date = localMealDate(record.eatenAt);
    return date >= range.startDate && date <= range.endDate && (countedThrough.length === 0 || date <= countedThrough);
  });
  const mealDates = new Set<string>();
  const totals: Map<string, number> = new Map<string, number>();
  const knownItems: Map<string, number> = new Map<string, number>();
  const knownDates: Map<string, Set<string>> = new Map<string, Set<string>>();
  const contributions: Map<string, Map<string, FoodContribution>> = new Map<string, Map<string, FoodContribution>>();
  let recordedItems = 0;
  for (const record of inRange) {
    const date = localMealDate(record.eatenAt);
    mealDates.add(date);
    for (const food of countedFoods(record)) {
      recordedItems++;
      for (const value of foodNutrients(food)) {
        if (NUTRIENT_IDS.indexOf(value.id) < 0) continue;
        totals.set(value.id, (totals.get(value.id) ?? 0) + value.value);
        knownItems.set(value.id, (knownItems.get(value.id) ?? 0) + 1);
        const dates = knownDates.get(value.id) ?? new Set<string>();
        dates.add(date);
        knownDates.set(value.id, dates);
        if (CONTRIBUTOR_NUTRIENTS.indexOf(value.id) >= 0) addContribution(contributions, value.id, food, value.value);
      }
    }
  }
  const nutrients: NutrientReportItem[] = [];
  for (const id of NUTRIENT_IDS) {
    const total = totals.get(id);
    const days = knownDates.get(id)?.size ?? 0;
    nutrients.push({
      id: id, label: NUTRIENT_LABELS[id], unit: NUTRIENT_UNITS[id], total: total,
      dailyAverage: total === undefined ? undefined : total / days, knownDays: days, knownItems: knownItems.get(id) ?? 0
    });
  }
  const contributors: Record<string, FoodContribution[]> = {};
  for (const id of CONTRIBUTOR_NUTRIENTS) {
    contributors[id] = topContributors(contributions.get(id));
  }
  return {
    type: range.type, startDate: range.startDate, endDate: range.endDate, throughDate: range.throughDate,
    ongoing: range.ongoing, future: range.future, mealDays: mealDates.size, validDays: range.validDays,
    periodDays: range.periodDays, recordedItems: recordedItems, nutrients: nutrients, contributors: contributors,
    weight: weightPeriodSummary(weights, range)
  };
}

function addContribution(contributions: Map<string, Map<string, FoodContribution>>, id: NutrientId, food: MealFood,
  amount: number): void {
  const key = 'name:' + food.name.normalize('NFKC').trim().toLowerCase();
  const byFood = contributions.get(id) ?? new Map<string, FoodContribution>();
  const existing = byFood.get(key);
  if (existing === undefined) byFood.set(key, { key: key, name: food.name, amount: amount });
  else existing.amount += amount;
  contributions.set(id, byFood);
}

function topContributors(byFood: Map<string, FoodContribution> | undefined): FoodContribution[] {
  const list: FoodContribution[] = [];
  byFood?.forEach((item: FoodContribution): void => { list.push(item); });
  list.sort((first: FoodContribution, second: FoodContribution): number => second.amount - first.amount ||
    (first.name < second.name ? -1 : first.name > second.name ? 1 : 0));
  return list.slice(0, CONTRIBUTOR_LIMIT);
}

export function weightPeriodSummary(weights: WeightRecord[], range: ReportRange): WeightPeriodSummary {
  const daily = weightDailyAverages(weights).filter((point: WeightPoint): boolean =>
    point.date >= range.startDate && point.date <= range.endDate && point.date <= range.throughDate);
  const first = daily[0];
  const last = daily[daily.length - 1];
  return {
    measuredDays: daily.length, change: daily.length < WEIGHT_CHANGE_MINIMUM_DAYS ? undefined : last.kg - first.kg,
    firstDate: first === undefined ? '' : first.date, lastDate: last === undefined ? '' : last.date
  };
}

export interface WeightPoint {
  date: string;
  kg: number;
  count: number;
}

export interface WeightTrendPoint {
  date: string;
  average: number | undefined;
  moving: number | undefined;
  movingDays: number;
}

export function weightDailyAverages(weights: WeightRecord[]): WeightPoint[] {
  const sums = new Map<string, number>();
  const counts = new Map<string, number>();
  for (const record of weights) {
    const date = localMealDate(record.measuredAt);
    if (!Number.isFinite(record.kg) || record.kg <= 0) continue;
    sums.set(date, (sums.get(date) ?? 0) + record.kg);
    counts.set(date, (counts.get(date) ?? 0) + 1);
  }
  const points: WeightPoint[] = [];
  sums.forEach((sum: number, date: string): void => {
    points.push({ date: date, kg: sum / (counts.get(date) ?? 1), count: counts.get(date) ?? 0 });
  });
  return points.sort((first: WeightPoint, second: WeightPoint): number => compareKeys(first.date, second.date));
}

function compareKeys(first: string, second: string): number {
  return first < second ? -1 : first > second ? 1 : 0;
}

/** 7 日移动均值：以 measurementDate 为窗口末尾，取该日及此前六个自然日内有测量日期的日均值等权平均。 */
export function weightMovingAverage(points: WeightPoint[], measurementDate: string): { value: number; days: number } | undefined {
  const end = dateFromLocalKey(measurementDate);
  if (end === undefined) return undefined;
  const start = localDateKey(addCalendarDays(end, -(MOVING_AVERAGE_WINDOW_DAYS - 1)));
  let sum = 0;
  let days = 0;
  for (const point of points) {
    if (point.date >= start && point.date <= measurementDate) {
      sum += point.kg;
      days++;
    }
  }
  return days === 0 ? undefined : { value: sum / days, days: days };
}

/** 近 N 个自然日的趋势：缺测日留空，7 日窗口可用到窗口起始日之前六天的记录。 */
export function weightTrend(weights: WeightRecord[], now: Date): WeightTrendPoint[] {
  const points = weightDailyAverages(weights);
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const trend: WeightTrendPoint[] = [];
  for (let offset = TREND_START_OFFSET_DAYS; offset >= 0; offset--) {
    const date = localDateKey(addCalendarDays(today, -offset));
    const measured = points.find((point: WeightPoint): boolean => point.date === date);
    const moving = measured === undefined ? undefined : weightMovingAverage(points, date);
    trend.push({ date: date, average: measured === undefined ? undefined : measured.kg,
      moving: moving === undefined ? undefined : moving.value, movingDays: moving === undefined ? 0 : moving.days });
  }
  return trend;
}
