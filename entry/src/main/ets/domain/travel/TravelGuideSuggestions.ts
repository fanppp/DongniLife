// 攻略参考的输入输出格式（docs/superpowers/specs/2026-12-14-travel-planning-design.md §5：模型提供主题标签和停留建议）。
// 参考 FloatTrip 的候选标注：停留时长、适合时段、是否室内都由模型给出，但地点必须能在地图上查到。
// 这里只有纯函数：把规划需求写成给攻略参考的请求，并把它的回复整理成地点线索或餐厅选择。

import type { TravelGuidePeriod, TravelGuideRequest, TravelGuideRestaurantOption, TravelGuideSuggestion, TravelMealPick,
  TravelMealRequest } from './TravelPlanningPipeline';

/** 每个城市最多采纳的推荐地点数。 */
export const MAX_GUIDE_SUGGESTIONS: number = 12;
const NAME_MAX_LENGTH: number = 40;
const TOPIC_MAX_LENGTH: number = 12;
const REASON_MAX_LENGTH: number = 80;
const CODE_FENCE_PATTERN: RegExp = /```[a-zA-Z]*\s*([\s\S]*?)```/g;
/** 模型可以给出的适合时段；不在其中的说法按不限处理。 */
const GUIDE_PERIODS: TravelGuidePeriod[] = ['any', 'morning', 'afternoon', 'evening'];

type JsonValue = Object | string | number | boolean | null;

interface TravelGuideRequestJson {
  startDate?: string;
  endDate?: string;
  areas?: string[];
  dailyWalkLimitMeters?: number;
  city: string;
  candidateNames?: string[];
  days: number;
  interests: string[];
  avoid: string[];
  companions: string;
  pace: string;
}

interface TravelGuideSuggestionProbe {
  name?: JsonValue;
  topic?: JsonValue;
  dwellMinutes?: JsonValue;
  minimumDwellMinutes?: JsonValue;
  representativeness?: JsonValue;
  reason?: JsonValue;
  preferredPeriod?: JsonValue;
  indoor?: JsonValue;
}

interface TravelMealPickProbe {
  lunch?: JsonValue;
  dinner?: JsonValue;
}

/** 给攻略参考的请求正文：只包含这次行程的条件，不附带任何固定样例。 */
export function travelGuideRequestText(request: TravelGuideRequest): string {
  const payload: TravelGuideRequestJson = { city: request.city, days: request.days, interests: request.interests,
    startDate: request.startDate, endDate: request.endDate, areas: request.areas, dailyWalkLimitMeters: request.dailyWalkLimitMeters,
    avoid: request.avoid, companions: request.companions, pace: request.pace, candidateNames: request.candidateNames };
  return JSON.stringify(payload);
}

function cleanText(value: JsonValue | undefined, limit: number): string {
  return typeof value === 'string' ? value.trim().slice(0, limit) : '';
}

/**
 * 解析攻略参考的回复：只保留名称、类别和推荐理由完整的条目，同名地点只留第一条。
 * 停留时间不是有效数字时记为 0，由规划管线按默认停留时间处理。
 * 回复不是合法 JSON 或没有任何可用条目时返回空列表。
 */
export function parseTravelGuideSuggestions(text: string): TravelGuideSuggestion[] {
  const items = jsonArray(text);
  const suggestions: TravelGuideSuggestion[] = [];
  for (let i = 0; i < items.length && suggestions.length < MAX_GUIDE_SUGGESTIONS; i++) {
    const item = items[i] as TravelGuideSuggestionProbe;
    if (item === null || typeof item !== 'object') continue;
    const name = cleanText(item.name, NAME_MAX_LENGTH);
    const topic = cleanText(item.topic, TOPIC_MAX_LENGTH);
    const reason = cleanText(item.reason, REASON_MAX_LENGTH);
    if (name.length === 0 || topic.length === 0 || reason.length === 0) continue;
    if (suggestions.some((existing: TravelGuideSuggestion): boolean => existing.name === name)) continue;
    const suggestion: TravelGuideSuggestion = { name: name, topic: topic, reason: reason,
      dwellMinutes: typeof item.dwellMinutes === 'number' && Number.isFinite(item.dwellMinutes) ? item.dwellMinutes : 0 };
    const period = cleanText(item.preferredPeriod, TOPIC_MAX_LENGTH) as TravelGuidePeriod;
    if (typeof item.minimumDwellMinutes === 'number' && Number.isFinite(item.minimumDwellMinutes)) {
      suggestion.minimumDwellMinutes = item.minimumDwellMinutes;
    }
    if (typeof item.representativeness === 'number' && Number.isFinite(item.representativeness)) {
      suggestion.representativeness = Math.max(0, Math.min(1, item.representativeness));
    }
    if (GUIDE_PERIODS.indexOf(period) >= 0 && period !== 'any') suggestion.preferredPeriod = period;
    if (typeof item.indoor === 'boolean') suggestion.indoor = item.indoor;
    suggestions.push(suggestion);
  }
  return suggestions;
}

/**
 * 解析餐厅选择：午餐和晚餐各一个名称，都必须是候选列表里的写法。
 * 选了候选之外的名称或没有作答时，对应的名称为空，由规划管线按评分挑选。
 */
export function parseTravelMealPick(text: string, lunchCandidates: string[], dinnerCandidates: string[]): TravelMealPick {
  const empty: TravelMealPick = { lunch: '', dinner: '' };
  const withoutFences = text.replace(CODE_FENCE_PATTERN, (_match: string, body: string): string => body);
  const start = withoutFences.indexOf('{');
  const end = withoutFences.lastIndexOf('}');
  if (start < 0 || end <= start) return empty;
  let parsed: JsonValue = null;
  try {
    parsed = JSON.parse(withoutFences.slice(start, end + 1)) as JsonValue;
  } catch (error) {
    return empty;
  }
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) return empty;
  const probe = parsed as TravelMealPickProbe;
  const pick: TravelMealPick = { lunch: acceptRestaurant(probe.lunch, lunchCandidates), dinner: acceptRestaurant(probe.dinner, dinnerCandidates) };
  return pick;
}

function acceptRestaurant(value: JsonValue | undefined, candidates: string[]): string {
  if (typeof value !== 'string') return '';
  const name = value.trim();
  return candidates.indexOf(name) >= 0 ? name : '';
}

interface TravelGuideRestaurantOptionJson {
  name: string;
  rating: number;
  costCny?: number;
  address: string;
}

interface TravelMealRequestJson {
  city: string;
  weekday: string;
  interests: string[];
  avoid: string[];
  lunch: TravelGuideRestaurantOptionJson[];
  dinner: TravelGuideRestaurantOptionJson[];
}

/** 给餐厅推荐的请求正文：这一天的条件，以及午餐、晚餐各自的候选餐厅。 */
export function travelMealRequestText(request: TravelMealRequest): string {
  const options = (candidates: TravelGuideRestaurantOption[]): TravelGuideRestaurantOptionJson[] => candidates.map(
    (place: TravelGuideRestaurantOption): TravelGuideRestaurantOptionJson => {
      const option: TravelGuideRestaurantOptionJson = { name: place.name, rating: place.rating, address: place.address };
      if (place.costCny !== undefined) option.costCny = place.costCny;
      return option;
    });
  const payload: TravelMealRequestJson = { city: request.city, weekday: request.weekday, interests: request.interests,
    avoid: request.avoid, lunch: options(request.lunch), dinner: options(request.dinner) };
  return JSON.stringify(payload);
}

/** 取出回复里的 JSON 数组；回复不是 JSON 时返回空列表。 */
function jsonArray(text: string): JsonValue[] {
  const withoutFences = text.replace(CODE_FENCE_PATTERN, (_match: string, body: string): string => body);
  const start = withoutFences.indexOf('[');
  const end = withoutFences.lastIndexOf(']');
  if (start < 0 || end <= start) return [];
  try {
    const parsed = JSON.parse(withoutFences.slice(start, end + 1)) as JsonValue;
    return Array.isArray(parsed) ? parsed : [];
  } catch (error) {
    return [];
  }
}
