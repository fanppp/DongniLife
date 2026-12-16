import { MUST_VISIT_SCORE,
  OPTIONAL_VISIT_SCORE,
  INTEREST_MATCH_BONUS,
  GUIDE_RECOMMENDED_BONUS,
  BAD_WEATHER_INDOOR_BONUS,
  RATING_FULL_SCORE_BONUS,
  RATING_SCALE,
  PERIOD_MISMATCH_PENALTY,
  AFTERNOON_START,
  EVENING_START,
  PACE_OPTIONAL_LIMITS,
  DEFAULT_OPTIONAL_LIMIT,
  TRAVEL_MINUTE_PENALTY,
  MUST_LATENESS_PENALTY_PER_MINUTE,
  WALKING_ROUTE_BUFFER_RATIO,
  MOTORISED_ROUTE_BUFFER_MINUTES,
  MOTORISED_ROUTE_MIN_MINUTES,
  MOTORISED_MODES,
  ROUTE_ROUNDING_MINUTES } from './TravelPlanningPolicy';
// 端侧确定性排程与独立检查（docs/superpowers/specs/2026-12-14-travel-planning-design.md §5）。
// 固定事项、必去点、回避、每日活动窗口、城市归属与确定的跨城交通是硬约束；节奏、兴趣和少绕路是排序偏好。

import { isBriefClock, isBriefDate } from './PlanningBrief';
import type { TripEstimateState, TripRouteOption } from './TripPlan';
import { closeMinutesOf, isClosedOn, openMinutesOf, parseOpenHours } from './TravelOpenHours';
import type { TravelOpenHours } from './TravelOpenHours';
import type { BookingState } from './TravelPlaceFacts';
import type { BriefActivityWindow } from './PlanningBrief';

export type TravelPlacePriority = 'must' | 'optional';

export interface TravelPlace {
  bookingState?: BookingState;
  bookingFromUser?: boolean;
  dwellFromUser?: boolean;
  indoorFromGuide?: boolean;
  /** 稳定标识：优先使用地图地点编号，其次为城市加名称。 */
  key: string;
  name: string;
  city: string;
  poiId: string;
  address: string;
  latitude: number;
  longitude: number;
  priority: TravelPlacePriority;
  topic: string;
  dwellMinutes: number;
  minimumDwellMinutes?: number;
  representativeness?: number;
  /** 用户指定的固定日期与开始时间；只有固定日期时排在这一天的任意空档。 */
  fixedDate?: string;
  fixedStart?: string;
  fixedKind?: string;
  estimatedCny?: number;
  costState?: TripEstimateState;
  basis: string;
  /** 地图给出的地点类别，例如“风景名胜;公园广场;公园”。 */
  category?: string;
  /** 来自攻略推荐：排程时优先于只按地图热度找到的可选地点。 */
  recommended?: boolean;
  /** 主要在室内的地点，例如博物馆和展馆；坏天气那天优先安排。 */
  indoor?: boolean;
  /** 高德评分，0 到 5；没有评分时省略。 */
  rating?: number;
  /** 高德给出的人均消费或门票（元）；没有时省略。 */
  costCny?: number;
  /** 解析出的开放时间和闭馆日；高德没有给出时省略。 */
  openHours?: TravelOpenHours;
  /** 开放时间的原文，用于提示用户核实。 */
  openTimeText?: string;
  /** 适合到访的时段；省略表示不限。 */
  preferredPeriod?: TravelPeriod;
}

/** 一天里适合到访的时段。 */
export type TravelPeriod = 'morning' | 'afternoon' | 'evening';

export interface TravelRouteEstimate {
  walkingMeters?: number;
  mode?: string;
  options?: TripRouteOption[];
  minutes: number;
  meters: number;
  exact: boolean;
  /** 地图给出的票价或打车费用（元）；没有时省略。 */
  costCny?: number;
}

/** 路线估算：键包含城市、起终点和交通模式，缺失时由调用方给出保守粗估。 */
export type TravelRouteLookup = (from: TravelPlace, to: TravelPlace, mode: string) => TravelRouteEstimate;

export interface TravelDayWindow {
  date: string;
  city: string;
  startTime: string;
  endTime: string;
  startPlace?: TravelPlace;
  endPlace?: TravelPlace;
}

export interface TravelTransferBlock {
  date: string;
  fromCity: string;
  toCity: string;
  startTime?: string;
  durationMinutes?: number;
  mode?: string;
}

export interface ScheduleInput {
  dailyWalkLimitMeters?: number;
  restWindow?: BriefActivityWindow;
  preferLessWalking?: boolean;
  days: TravelDayWindow[];
  places: TravelPlace[];
  transfers: TravelTransferBlock[];
  route: TravelRouteLookup;
  transport: string;
  /** 节奏：relaxed、balanced 或 packed，决定可选地点把一天排到多满。 */
  pace: string;
  interests: string[];
  avoid: string[];
  budgetCny: number;
  /** 有雨雪等坏天气的日期：这些天的可选地点优先安排室内的。 */
  badWeatherDates?: string[];
  excludedOptionalKeysByDate?: Record<string, string[]>;
}

export interface ScheduledStep {
  id: string;
  kind: string;
  title: string;
  city: string;
  date: string;
  startTime: string;
  endTime: string;
  placeKey: string;
  fixed: boolean;
  required: boolean;
  routeMinutes: number;
  routeMeters: number;
  routeExact: boolean;
  /** 到达这一步的票价或打车费用（元）；地图没有给出时省略。 */
  routeCostCny?: number;
  routeMode?: string;
  routeFromName?: string;
  routeOptions?: TripRouteOption[];
  dwellMinutes: number;
  estimatedCny: number;
  costState: TripEstimateState;
  basis: string;
}

export interface ScheduleIssue {
  severity: 'hard' | 'soft';
  code: string;
  date: string;
  items: string[];
  message: string;
  /** 解决这项冲突所需的输入。 */
  neededInput?: string;
}

export interface ScheduleResult {
  steps: ScheduledStep[];
  placedKeys: string[];
  droppedKeys: string[];
  issues: ScheduleIssue[];
}

interface FixedBlock {
  title: string;
  kind: string;
  startTime: number;
  endTime: number;
  place?: TravelPlace;
}

interface PathState {
  steps: ScheduledStep[];
  placed: string[];
  gapEnd: number[];
  gapTail: (TravelPlace | undefined)[];
  score: number;
  /** 各空档已排到的时间之和，越小表示同样的安排越靠前。 */
  finish: number;
  order: string;
}

// —— 排程参数：集中说明每个数字的含义和单位 ——

/** 一次游览至少需要的停留时间（分钟）；空档不足这个长度就不安排。 */
export const SCHEDULE_MIN_VISIT_MINUTES: number = 30;
/** 每个城市最多参与排程的候选地点数。 */
export const SCHEDULE_MAX_CANDIDATES_PER_CITY: number = 24;
/** 每一步保留下来的最优路径数量。 */
export const SCHEDULE_BEAM_WIDTH: number = 12;
/** 路径评分：必去点的分值远高于可选点，保证先安排必去点。 */
const MINUTES_PER_HOUR: number = 60;
const CLOCK_DIGITS: number = 2;
/** HH:mm 里小时、分钟各自在字符串中的起止位置。 */
const CLOCK_HOUR_RANGE: TextRange = { start: 0, end: 2 };
const CLOCK_MINUTE_RANGE: TextRange = { start: 3, end: 5 };
/** 每顿饭占用的时间（分钟）。 */
const MEAL_MINUTES: number = 60;
const MIN_MEAL_MINUTES: number = 30;
/** 餐时只用于给路线中的空档排序。 */
const MEAL_SLOTS: ScheduleMealSlot[] = [
  { clock: '12:30', earliest: '11:00', latest: '15:00', title: '午餐' },
  { clock: '18:30', earliest: '17:00', latest: '21:30', title: '晚餐' }
];
/** 用餐步骤的名称，按午餐、晚餐的顺序；安排用餐时按这个名称找到对应的步骤。 */
export const SCHEDULE_MEAL_TITLES: string[] = MEAL_SLOTS.map((slot: ScheduleMealSlot): string => slot.title);
/** 用户没有说明跨城耗时时的保守占用（分钟）。 */
const DEFAULT_TRANSFER_MINUTES: number = 120;
const EARTH_RADIUS_METERS: number = 6371000;
const METERS_PER_KILOMETER: number = 1000;
/** 步行优先的距离上限（米）；混合交通超过这个距离按打车估算。 */
export const MIXED_WALK_LIMIT_METERS: number = 1500;

interface TextRange {
  start: number;
  end: number;
}

interface ScheduleMealSlot {
  clock: string;
  earliest: string;
  latest: string;
  title: string;
}

interface RoughRouteProfile {
  /** 到达该交通方式的固定分钟数。 */
  fixedMinutes: number;
  /** 每公里需要的分钟数。 */
  minutesPerKilometer: number;
}

/** 普通路段缺少地图路线时的保守粗估参数。 */
const ROUGH_ROUTE_PROFILES: Record<string, RoughRouteProfile> = {
  walk: { fixedMinutes: 5, minutesPerKilometer: 15 },
  public: { fixedMinutes: 12, minutesPerKilometer: 4 },
  taxi: { fixedMinutes: 8, minutesPerKilometer: 3 }
};

/** 把 HH:mm 换算成从零点起的分钟数。 */
export function clockMinutes(clock: string): number {
  const hour = Number(clock.slice(CLOCK_HOUR_RANGE.start, CLOCK_HOUR_RANGE.end));
  const minute = Number(clock.slice(CLOCK_MINUTE_RANGE.start, CLOCK_MINUTE_RANGE.end));
  return hour * MINUTES_PER_HOUR + minute;
}

/** 把从零点起的分钟数换算成 HH:mm。 */
export function minutesClock(minutes: number): string {
  const hour = Math.floor(minutes / MINUTES_PER_HOUR);
  const minute = minutes % MINUTES_PER_HOUR;
  return hour.toString().padStart(CLOCK_DIGITS, '0') + ':' + minute.toString().padStart(CLOCK_DIGITS, '0');
}

/** 两个坐标之间的球面直线距离（米），使用半正矢公式。 */
export function travelStraightMeters(latitudeA: number, longitudeA: number, latitudeB: number,
  longitudeB: number): number {
  const degreesPerRadian = Math.PI / 180;
  const latDelta = (latitudeB - latitudeA) * degreesPerRadian;
  const lonDelta = (longitudeB - longitudeA) * degreesPerRadian;
  const halfChordSquared = Math.sin(latDelta / 2) * Math.sin(latDelta / 2) + Math.cos(latitudeA * degreesPerRadian) *
    Math.cos(latitudeB * degreesPerRadian) * Math.sin(lonDelta / 2) * Math.sin(lonDelta / 2);
  const centralAngle = 2 * Math.asin(Math.sqrt(Math.min(1, halfChordSquared)));
  return Math.round(EARTH_RADIUS_METERS * centralAngle);
}

/** 普通路段缺少地图路线时的保守粗估，结果向上取整到固定的分钟粒度。 */
export function roughRouteMinutes(meters: number, mode: string): number {
  const kilometers = meters / METERS_PER_KILOMETER;
  const profile = mode === 'mixed' ? (meters <= MIXED_WALK_LIMIT_METERS ? ROUGH_ROUTE_PROFILES.walk : ROUGH_ROUTE_PROFILES.taxi) :
    (ROUGH_ROUTE_PROFILES[mode === 'drive' ? 'taxi' : mode] ?? ROUGH_ROUTE_PROFILES.walk);
  return Math.ceil((profile.fixedMinutes + kilometers * profile.minutesPerKilometer) / ROUTE_ROUNDING_MINUTES) * ROUTE_ROUNDING_MINUTES;
}

export function isPlaceAvoided(place: TravelPlace, avoid: string[]): boolean {
  return avoid.some((word: string): boolean => word.length > 0 && place.name.indexOf(word) >= 0);
}

/** 地点在路径评分中的分值：必去点最高；可选点按评分、攻略推荐、是否命中兴趣，以及坏天气时是否在室内加分。 */
function placeValue(place: TravelPlace, interests: string[], badWeather: boolean): number {
  if (place.priority === 'must') return MUST_VISIT_SCORE;
  const interestMatched = place.topic.length > 0 && interests.indexOf(place.topic) >= 0;
  let value = place.recommended === true ? OPTIONAL_VISIT_SCORE + GUIDE_RECOMMENDED_BONUS : OPTIONAL_VISIT_SCORE;
  if (place.rating !== undefined) value += RATING_FULL_SCORE_BONUS * place.rating / RATING_SCALE;
  if (interestMatched) value += INTEREST_MATCH_BONUS;
  if (badWeather && place.indoor === true) value += BAD_WEATHER_INDOOR_BONUS;
  return value;
}

/** 从上一个地点到下一个地点的路程：在地图时间上加缓冲，票价或打车费用原样保留。 */
export function travelMinutes(lookup: TravelRouteLookup, from: TravelPlace | undefined, to: TravelPlace, mode: string): TravelRouteEstimate {
  if (from === undefined) return { minutes: 0, meters: 0, exact: true };
  const estimate = lookup(from, to, mode);
  const walking = Math.ceil(estimate.minutes * WALKING_ROUTE_BUFFER_RATIO / ROUTE_ROUNDING_MINUTES) * ROUTE_ROUNDING_MINUTES;
  const motorised = Math.max(MOTORISED_ROUTE_MIN_MINUTES, estimate.minutes + MOTORISED_ROUTE_BUFFER_MINUTES);
  const actualMode = estimate.mode ?? mode;
  const buffered = MOTORISED_MODES.includes(actualMode) || actualMode === 'metro' || actualMode === 'bus' ? motorised : walking;
  const travel: TravelRouteEstimate = { minutes: buffered, meters: estimate.meters, exact: estimate.exact };
  travel.mode = actualMode;
  travel.options = estimate.options;
  travel.walkingMeters = estimate.walkingMeters;
  if (estimate.costCny !== undefined) travel.costCny = estimate.costCny;
  return travel;
}

/** 固定时间块的步骤：用餐与固定事项；跨城交通由攻略按城市段统一生成，这里只占用时间。 */
function fixedBlockSteps(blocks: FixedBlock[], date: string): ScheduledStep[] {
  const steps: ScheduledStep[] = [];
  for (let i = 0; i < blocks.length; i++) {
    const block = blocks[i];
    if (block.kind === 'transfer') continue;
    const place = block.place;
    const step: ScheduledStep = { id: place === undefined ? block.kind + ':' + date + ':' + minutesClock(block.startTime) : 'visit:' + place.key,
      kind: block.kind, title: block.title, city: place === undefined ? '' : place.city, date: date,
      startTime: minutesClock(block.startTime), endTime: minutesClock(block.endTime), placeKey: place === undefined ? '' : place.key,
      fixed: true, required: place !== undefined, routeMinutes: 0, routeMeters: 0, routeExact: true,
      dwellMinutes: block.endTime - block.startTime, estimatedCny: place?.estimatedCny ?? 0,
      costState: place === undefined ? 'pending' : (place.costState ?? 'pending'), basis: place === undefined ? '' : place.basis };
    steps.push(step);
  }
  return steps;
}

function visitStep(place: TravelPlace, date: string, start: number, route: TravelRouteEstimate): ScheduledStep {
  const step: ScheduledStep = { id: 'visit:' + place.key, kind: place.fixedKind ?? 'visit', title: place.name, city: place.city, date: date,
    startTime: minutesClock(start), endTime: minutesClock(start + place.dwellMinutes), placeKey: place.key, fixed: false,
    required: place.priority === 'must', routeMinutes: route.minutes, routeMeters: route.meters, routeExact: route.exact,
    dwellMinutes: place.dwellMinutes, estimatedCny: place.estimatedCny ?? 0,
    costState: place.estimatedCny === undefined ? 'pending' : (place.costState ?? 'pending'), basis: place.basis };
  if (route.costCny !== undefined) step.routeCostCny = route.costCny;
  return step;
}

/** 一个开始时刻落在哪个时段：上午、下午或傍晚以后。 */
function periodOf(startMinute: number): TravelPeriod {
  if (startMinute < clockMinutes(AFTERNOON_START)) return 'morning';
  if (startMinute < clockMinutes(EVENING_START)) return 'afternoon';
  return 'evening';
}

/** 新增一个地点带来的分数变化：地点分值，减去路上时间、时段不合和必去点被排晚的代价。 */
function placementScore(place: TravelPlace, routeMinutes: number, arriveMinute: number, day: DayContext): number {
  let score = placeValue(place, day.interests, day.badWeather) - TRAVEL_MINUTE_PENALTY * routeMinutes;
  if (place.priority === 'must') {
    score -= MUST_LATENESS_PENALTY_PER_MINUTE * (arriveMinute - day.windowStart);
  }
  if (day.badWeather && place.priority !== 'must' && place.indoor === true) {
    score -= BAD_WEATHER_INDOOR_BONUS * (arriveMinute - day.windowStart) / (MINUTES_PER_HOUR * MINUTES_PER_HOUR);
  }
  if (place.preferredPeriod !== undefined && place.preferredPeriod !== periodOf(arriveMinute)) score -= PERIOD_MISMATCH_PENALTY;
  if (place.priority !== 'must') score += (place.representativeness ?? 0) * RATING_FULL_SCORE_BONUS;
  return score;
}

/** 排某一天时固定的上下文：空档、节奏限制、路线查询和用户偏好。 */
interface DayContext {
  date: string;
  /** 当天活动开始时间（从零点起的分钟数）。 */
  windowStart: number;
  gapStarts: number[];
  gapHeads: (TravelPlace | undefined)[];
  gapEnds: number[];
  mode: string;
  lookup: TravelRouteLookup;
  interests: string[];
  /** 当天有雨雪等坏天气。 */
  badWeather: boolean;
  /** 节奏偏好对应的建议数量。 */
  optionalTarget: number;
}

function legDistanceKm(from: TravelPlace | undefined, to: TravelPlace | undefined): number {
  if (from === undefined || to === undefined) return 0;
  const meters = travelStraightMeters(from.latitude, from.longitude, to.latitude, to.longitude);
  return Number.isFinite(meters) ? meters / METERS_PER_KILOMETER : 0;
}

const DETOUR_KILOMETER_PENALTY: number = 2;

/** 在路径的某个空档末尾追加一个地点。 */
function expandPath(path: PathState, place: TravelPlace, gapIndex: number, day: DayContext, earliestStart = 0): PathState | null {
  const optionalCount = path.steps.filter((step: ScheduledStep): boolean => !step.required).length;
  const pacePenalty = place.priority === 'must' ? 0 :
    Math.max(0, optionalCount - day.optionalTarget + 1) * OPTIONAL_VISIT_SCORE;
  const tail = path.gapTail[gapIndex];
  const route = travelMinutes(day.lookup, tail, place, day.mode);
  const arrival = path.gapEnd[gapIndex] + route.minutes;
  const arrive = Math.max(arrival, earliestStart, place.openHours === undefined ? arrival : openMinutesOf(place.openHours));
  if (place.openHours?.lastEntry && arrive > clockMinutes(place.openHours.lastEntry)) return null;
  const head = day.gapHeads[gapIndex];
  const returnMinutes = head === undefined ? 0 : travelMinutes(day.lookup, place, head, day.mode).minutes;
  const previousReturn = head === undefined || tail === undefined ? 0 : travelMinutes(day.lookup, tail, head, day.mode).minutes;
  // 插入地点时同时计入变更后的后续路段。距离分避免短途车程估算掩盖跨区往返。
  const addedMinutes = Math.max(0, route.minutes + returnMinutes - previousReturn);
  const changes = Math.max(0, (route.options?.[0]?.instructions?.length ?? 0) - 1);
  const activeMinutes = arrive - day.gapStarts[gapIndex];
  const fatigue = Math.max(0, activeMinutes + place.dwellMinutes - 240);
  const addedKm = Math.max(0, legDistanceKm(tail, place) + legDistanceKm(place, head) - legDistanceKm(tail, head));
  let latestEnd = day.gapEnds[gapIndex] - returnMinutes;
  if (place.openHours !== undefined) latestEnd = Math.min(latestEnd, closeMinutesOf(place.openHours));
  const duration = Math.min(place.dwellMinutes, latestEnd - arrive);
  if (duration < (place.minimumDwellMinutes ?? place.dwellMinutes)) return null;
  const step = visitStep({ ...place, dwellMinutes: duration }, day.date, arrive, route);
  const steps = path.steps.concat([step]);
  const placed = path.placed.concat([place.key]);
  const gapEnd = path.gapEnd.slice();
  const gapTail = path.gapTail.slice();
  gapEnd[gapIndex] = arrive + duration;
  gapTail[gapIndex] = place;
  return { steps: steps, placed: placed, gapEnd: gapEnd, gapTail: gapTail,
    score: path.score + placementScore(place, addedMinutes + changes * 5, arrive, day) - pacePenalty -
      DETOUR_KILOMETER_PENALTY * addedKm - fatigue * 0.002 -
      TRAVEL_MINUTE_PENALTY * (arrive - arrival + place.dwellMinutes - duration),
    finish: path.finish + arrive - path.gapEnd[gapIndex] + duration, order: path.order + '|' + place.key };
}

const AFTERNOON_VISIT_START: number = 13 * 60 + 30;
const AFTERNOON_VISIT_END: number = 17 * 60 + 30;

function afternoonVisitScore(steps: ScheduledStep[], day: TravelDayWindow): number {
  const afternoon = Math.min(clockMinutes(day.endTime), AFTERNOON_VISIT_END) -
    Math.max(clockMinutes(day.startTime), AFTERNOON_VISIT_START);
  if (afternoon < 120) return 0;
  const hasVisit = steps.some((step: ScheduledStep): boolean => step.kind !== 'meal' && step.placeKey.length > 0 &&
    Math.min(clockMinutes(step.endTime), AFTERNOON_VISIT_END) -
    Math.max(clockMinutes(step.startTime), AFTERNOON_VISIT_START) >= SCHEDULE_MIN_VISIT_MINUTES);
  const morning = Math.min(clockMinutes(day.endTime), 12 * 60) - clockMinutes(day.startTime);
  const hasMorningVisit = morning >= 120 && steps.some((step: ScheduledStep): boolean => step.kind !== 'meal' &&
    step.placeKey.length > 0 && Math.min(clockMinutes(step.endTime), 12 * 60) -
    Math.max(clockMinutes(step.startTime), clockMinutes(day.startTime)) >= SCHEDULE_MIN_VISIT_MINUTES);
  return (hasVisit ? OPTIONAL_VISIT_SCORE : 0) + (hasMorningVisit ? OPTIONAL_VISIT_SCORE : 0);
}

function mealsAlongRoute(day: TravelDayWindow, steps: ScheduledStep[], transfers: FixedBlock[],
  input: ScheduleInput): ScheduledStep[] {
  const result: ScheduledStep[] = [];
  const startOfDay = clockMinutes(day.startTime);
  const endOfDay = clockMinutes(day.endTime);
  const busy = steps.map((step: ScheduledStep): FixedBlock => {
    const place = input.places.find((item: TravelPlace): boolean => item.key === step.placeKey);
    return { title: step.title, kind: step.kind, startTime: clockMinutes(step.startTime) - step.routeMinutes,
      endTime: clockMinutes(step.endTime), place: place };
  }).concat(transfers);
  busy.sort((left: FixedBlock, right: FixedBlock): number => left.startTime - right.startTime);
  for (const slot of MEAL_SLOTS) {
    const earliest = Math.max(startOfDay, clockMinutes(slot.earliest));
    const latest = Math.min(endOfDay, clockMinutes(slot.latest));
    const preferred = clockMinutes(slot.clock);
    if (latest - earliest < MIN_MEAL_MINUTES) continue;
    const covered = steps.find((step: ScheduledStep): boolean => {
      if (step.kind === 'meal' && clockMinutes(step.startTime) < latest && clockMinutes(step.endTime) > earliest) return true;
      const place = input.places.find((item: TravelPlace): boolean => item.key === step.placeKey);
      return place !== undefined && /美食街|小吃街|夜市/.test(place.name + ' ' + place.topic) &&
        Math.min(latest, clockMinutes(step.endTime)) - Math.max(earliest, clockMinutes(step.startTime)) >= 45;
    });
    if (covered !== undefined) {
      continue;
    }
    let cursor = earliest;
    let bestStart = 0;
    let bestLength = 0;
    let bestScore = -Infinity;
    for (let i = 0; i <= busy.length; i++) {
      const block = busy[i];
      const end = Math.min(latest, block?.startTime ?? latest);
      const length = Math.min(MEAL_MINUTES, end - cursor);
      if (length >= MIN_MEAL_MINUTES) {
        const start = Math.max(cursor, Math.min(preferred, end - length));
        const score = length - Math.abs(start - preferred) / 2;
        if (score > bestScore) {
          bestStart = start;
          bestLength = length;
          bestScore = score;
        }
      }
      if (block !== undefined) cursor = Math.max(cursor, block.endTime);
      if (cursor >= latest) break;
    }
    if (bestLength === 0) continue;
    result.push({ id: 'meal:' + day.date + ':' + slot.title, kind: 'meal', title: slot.title, city: day.city,
      date: day.date, startTime: minutesClock(bestStart), endTime: minutesClock(bestStart + bestLength),
      placeKey: '', fixed: false, required: false, routeMinutes: 0, routeMeters: 0, routeExact: true,
      dwellMinutes: bestLength, estimatedCny: 0, costState: 'pending', basis: '' });
  }
  return result;
}

interface WalkingSummary {
  meters: number;
  partial: boolean;
}

// 只累加有地图证据的景点间步行，公交总里程不能充当步行里程。
export function dailyWalking(steps: ScheduledStep[], input: ScheduleInput): WalkingSummary {
  let meters = 0;
  let partial = false;
  let previous: TravelPlace | undefined;
  const ordered = steps.slice().sort((a: ScheduledStep, b: ScheduledStep): number => a.startTime.localeCompare(b.startTime));
  for (const step of ordered) {
    const place = input.places.find((item: TravelPlace): boolean => item.key === step.placeKey);
    if (place === undefined) continue;
    if (previous !== undefined) {
      const route = input.route(previous, place, input.transport);
      const mode = route.mode ?? input.transport;
      if (route.exact && mode === 'walk' && Number.isFinite(route.meters)) meters += route.meters;
      else if (route.exact && route.walkingMeters !== undefined) meters += route.walkingMeters;
      else if (!route.exact || !['drive', 'taxi'].includes(mode)) partial = true;
    }
    previous = place;
  }
  return { meters: meters, partial: partial };
}

interface DayOutcome {
  steps: ScheduledStep[];
  placedKeys: string[];
  issues: ScheduleIssue[];
  score?: number;
}

function onDate(place: TravelPlace, date: string): TravelPlace {
  if (!place.openTimeText) return place;
  const hours = parseOpenHours(place.openTimeText, date);
  if (hours) return { ...place, openHours: hours };
  if (place.openHours && place.openTimeText.includes('月')) {
    return { ...place, openHours: { ...place.openHours, closedWeekdays: [0,1,2,3,4,5,6] } };
  }
  return place;
}

function scheduleDay(day: TravelDayWindow, source: ScheduleInput,
  alreadyPlaced: Set<string>): DayOutcome {
  const input: ScheduleInput = { ...source, places: source.places.map((place: TravelPlace): TravelPlace => onDate(place, day.date)) };
  const issues: ScheduleIssue[] = [];
  const blocks: FixedBlock[] = [];
  const windowStart = clockMinutes(day.startTime);
  const windowEnd = clockMinutes(day.endTime);
  if (input.restWindow !== undefined) {
    const start = Math.max(windowStart, clockMinutes(input.restWindow.startTime));
    const end = Math.min(windowEnd, clockMinutes(input.restWindow.endTime));
    if (end > start) blocks.push({ title: '休息', kind: 'rest', startTime: start, endTime: end });
  }
  let pendingTransfer = false;
  for (let i = 0; i < input.transfers.length; i++) {
    const transfer = input.transfers[i];
    if (transfer.date !== day.date) continue;
    if (transfer.startTime === undefined) {
      // 跨城时间未知：保留待确认步骤，当天不安排游览；有固定事项时需要用户补充衔接时间。
      pendingTransfer = true;
      issues.push({ severity: 'soft', code: 'transfer_time_unknown', date: day.date,
        items: [transfer.fromCity + ' → ' + transfer.toCity], message: '跨城交通时间待确认，' + day.date + ' 暂未安排游览',
        neededInput: '说明从 ' + transfer.fromCity + ' 到 ' + transfer.toCity + ' 的时间或车次' });
      continue;
    }
    const start = clockMinutes(transfer.startTime);
    blocks.push({ title: transfer.fromCity + ' → ' + transfer.toCity, kind: 'transfer', startTime: start,
      endTime: Math.min(windowEnd, start + (transfer.durationMinutes ?? DEFAULT_TRANSFER_MINUTES)) });
  }
  for (let i = 0; i < input.places.length; i++) {
    const place = input.places[i];
    if (place.fixedDate !== day.date || place.city !== day.city || place.fixedStart === undefined ||
      place.bookingState === 'unavailable') continue;
    const start = clockMinutes(place.fixedStart);
    blocks.push({ title: place.name, kind: place.fixedKind ?? 'visit', startTime: start, endTime: start + place.dwellMinutes, place: place });
    if (pendingTransfer) {
      issues.push({ severity: 'hard', code: 'transfer_time_required', date: day.date, items: [place.name],
        message: '到达 ' + day.city + ' 的时间未定，无法安排当天的固定事项「' + place.name + '」',
        neededInput: '说明到达 ' + day.city + ' 的时间或车次' });
    }
  }
  blocks.sort((a: FixedBlock, b: FixedBlock): number => a.startTime - b.startTime || a.title.localeCompare(b.title));
  for (let i = 1; i < blocks.length; i++) {
    if (blocks[i].startTime < blocks[i - 1].endTime) {
      issues.push({ severity: 'hard', code: 'fixed_overlap', date: day.date, items: [blocks[i - 1].title, blocks[i].title],
        message: '固定事项「' + blocks[i - 1].title + '」与「' + blocks[i].title + '」时间重叠', neededInput: '调整其中一个事项的时间' });
    }
  }
  for (let i = 0; i < blocks.length; i++) {
    if (blocks[i].startTime < windowStart || blocks[i].endTime > windowEnd) {
      issues.push({ severity: 'hard', code: 'fixed_outside_window', date: day.date, items: [blocks[i].title],
        message: '「' + blocks[i].title + '」不在当天的活动时间 ' + day.startTime + ' 至 ' + day.endTime + ' 内',
        neededInput: '延长第 ' + day.date + ' 天的活动时间，或调整该事项的时间' });
    }
    const fixedPlace = blocks[i].place;
    if (fixedPlace !== undefined && fixedPlace.openHours !== undefined &&
      (blocks[i].startTime < openMinutesOf(fixedPlace.openHours) || blocks[i].endTime > closeMinutesOf(fixedPlace.openHours) ||
        (fixedPlace.openHours.lastEntry && blocks[i].startTime > clockMinutes(fixedPlace.openHours.lastEntry)))) {
      issues.push({ severity: 'hard', code: 'outside_opening_hours', date: day.date, items: [fixedPlace.name],
        message: '「' + fixedPlace.name + '」的开放时间是 ' + fixedPlace.openHours.open + '-' + fixedPlace.openHours.close +
          '，指定的时间 ' + minutesClock(blocks[i].startTime) + ' 不在开放时段内',
        neededInput: '把「' + fixedPlace.name + '」的时间改到开放时段内，或取消它的固定时间' });
    }
    if (fixedPlace !== undefined && isClosedOn(fixedPlace.openHours, day.date)) {
      issues.push({ severity: 'hard', code: 'closed_on_day', date: day.date, items: [fixedPlace.name],
        message: '「' + fixedPlace.name + '」在这一天闭馆，无法按指定的时间前往',
        neededInput: '把「' + fixedPlace.name + '」换到其它日期' });
    }
  }
  const fixedSteps = fixedBlockSteps(blocks, day.date);
  if (pendingTransfer) {
    return { steps: [], placedKeys: [], issues: issues };
  }
  const gapStarts: number[] = [];
  const gapEnds: number[] = [];
  const gapTails: (TravelPlace | undefined)[] = [];
  const gapHeads: (TravelPlace | undefined)[] = [];
  let cursor = windowStart;
  let lastPlace = day.startPlace;
  for (let i = 0; i < blocks.length; i++) {
    if (blocks[i].startTime - cursor >= SCHEDULE_MIN_VISIT_MINUTES) {
      gapStarts.push(cursor);
      gapEnds.push(blocks[i].startTime);
      gapTails.push(lastPlace);
      gapHeads.push(blocks[i].place);
    }
    cursor = Math.max(cursor, blocks[i].endTime);
    if (blocks[i].place !== undefined) lastPlace = blocks[i].place;
  }
  if (windowEnd - cursor >= SCHEDULE_MIN_VISIT_MINUTES) {
    gapStarts.push(cursor);
    gapEnds.push(windowEnd);
    gapTails.push(lastPlace);
    gapHeads.push(day.endPlace);
  }
  const badWeather = (input.badWeatherDates ?? []).indexOf(day.date) >= 0;
  // 当天闭馆的地点不参与这一天的排程；必去点在所有能排的日期都闭馆时，由整次排程报告出来。
  const candidates = input.places.filter((place: TravelPlace): boolean => place.city === day.city && !alreadyPlaced.has(place.key) &&
    place.bookingState !== 'unavailable' &&
    !(place.fixedDate === day.date && place.fixedStart !== undefined) && !isClosedOn(place.openHours, day.date) &&
    (place.fixedDate === undefined || place.fixedDate === day.date) && !isPlaceAvoided(place, input.avoid) &&
    (place.priority === 'must' || input.excludedOptionalKeysByDate?.[day.date]?.includes(place.key) !== true))
    .sort((a: TravelPlace, b: TravelPlace): number => Number(b.priority === 'must') - Number(a.priority === 'must') ||
      placeValue(b, input.interests, badWeather) - placeValue(a, input.interests, badWeather) || a.key.localeCompare(b.key));
  const required = candidates.filter((place: TravelPlace): boolean => place.priority === 'must');
  const pool = required.concat(candidates.filter((place: TravelPlace): boolean => place.priority !== 'must')
    .slice(0, SCHEDULE_MAX_CANDIDATES_PER_CITY));
  const dayContext: DayContext = { date: day.date, windowStart: windowStart, gapStarts: gapStarts, gapEnds: gapEnds,
    gapHeads: gapHeads, mode: input.transport, lookup: input.route, interests: input.interests, badWeather: badWeather,
    optionalTarget: PACE_OPTIONAL_LIMITS[input.pace] ?? DEFAULT_OPTIONAL_LIMIT };
  let beam: PathState[] = [{ steps: [], placed: [], gapEnd: gapStarts.slice(), gapTail: gapTails,
    score: 0, finish: 0, order: '' }];
  let best = beam[0];
  const mealScore = (meals: ScheduledStep[]): number => meals.reduce((score: number, meal: ScheduledStep): number => {
    const slot = MEAL_SLOTS.find((item: ScheduleMealSlot): boolean => item.title === meal.title);
    const spansMeal = slot && day.startTime <= slot.clock && slot.clock < day.endTime;
    return score + OPTIONAL_VISIT_SCORE * (spansMeal ? 4 : 1);
  }, 0);
  let bestScore = mealsAlongRoute(day, fixedSteps, blocks.filter((block: FixedBlock): boolean => block.kind === 'transfer'), input)
    .length * OPTIONAL_VISIT_SCORE;
  const transferBlocks = blocks.filter((block: FixedBlock): boolean => block.kind === 'transfer');
  for (let depth = 0; depth < pool.length && beam.length > 0; depth++) {
    const expanded: PathState[] = [];
    for (let b = 0; b < beam.length; b++) {
      const path = beam[b];
      for (const place of pool) {
        if (path.placed.indexOf(place.key) >= 0) continue;
        for (let g = 0; g < gapStarts.length; g++) {
          const next = expandPath(path, place, g, dayContext);
          if (next !== null) expanded.push(next);
          if (place.priority === 'optional' && dayContext.gapEnds[g] >= AFTERNOON_VISIT_START + SCHEDULE_MIN_VISIT_MINUTES &&
            path.gapEnd[g] < AFTERNOON_VISIT_START) {
            const afternoon = expandPath(path, place, g, dayContext, AFTERNOON_VISIT_START);
            if (afternoon !== null && afternoon.finish !== next?.finish) expanded.push(afternoon);
          }
        }
      }
    }
    // 分数相同时优先把地点排在更早的空档；再按地点顺序的稳定标识排序，保证结果可复现。
    expanded.sort((a: PathState, b: PathState): number =>
      b.score + afternoonVisitScore(b.steps, day) - a.score - afternoonVisitScore(a.steps, day) ||
      a.finish - b.finish || a.order.localeCompare(b.order));
    const signatures = new Set<string>();
    beam = expanded.filter((path: PathState): boolean => {
      const signature = path.placed.slice().sort().join('|') + ':' +
        path.gapTail.map((tail: TravelPlace | undefined): string => tail?.key ?? '').join('|') + ':' + path.gapEnd.join('|');
      if (signatures.has(signature)) return false;
      signatures.add(signature);
      return true;
    }).slice(0, SCHEDULE_BEAM_WIDTH);
    for (const path of beam) {
      const meals = mealsAlongRoute(day, fixedSteps.concat(path.steps), transferBlocks, input);
      const visits = fixedSteps.concat(path.steps);
      const walking = dailyWalking(visits, input);
      if (input.dailyWalkLimitMeters !== undefined && walking.meters > input.dailyWalkLimitMeters &&
        path.steps.some((step: ScheduledStep): boolean => !step.required)) continue;
      const score = path.score + mealScore(meals) + afternoonVisitScore(visits, day) -
        (input.preferLessWalking ? walking.meters / 100 : 0);
      if (score > bestScore) {
        best = path;
        bestScore = score;
      }
    }
  }
  const visits = fixedSteps.concat(best.steps);
  const meals = mealsAlongRoute(day, visits, transferBlocks, input);
  for (const visit of visits) {
    if (!/美食街|小吃街|夜市/.test(visit.title)) continue;
    const meal = MEAL_SLOTS.find((slot: ScheduleMealSlot): boolean =>
      Math.min(clockMinutes(slot.latest), clockMinutes(visit.endTime)) -
      Math.max(clockMinutes(slot.earliest), clockMinutes(visit.startTime)) >= 45);
    if (meal !== undefined) visit.basis += (visit.basis.length > 0 ? ' · ' : '') + '可在此安排' + meal.title;
  }
  const steps = visits.concat(meals).sort((a: ScheduledStep, b: ScheduledStep): number =>
    a.startTime.localeCompare(b.startTime));
  const fixedKeys = fixedSteps.filter((step: ScheduledStep): boolean => step.placeKey.length > 0)
    .map((step: ScheduledStep): string => step.placeKey);
  return { steps: steps, placedKeys: fixedKeys.concat(best.placed), issues: issues, score: bestScore };
}

/** 逐日排程：每个地点在整个行程里只安排一次，先到的日期优先。 */
function runDays(input: ScheduleInput, days: TravelDayWindow[]): DayOutcome[] {
  const placed = new Set<string>();
  return days.map((day: TravelDayWindow): DayOutcome => {
    const outcome = scheduleDay(day, input, placed);
    for (let i = 0; i < outcome.placedKeys.length; i++) placed.add(outcome.placedKeys[i]);
    return outcome;
  });
}

function tripRouteScore(outcomes: DayOutcome[]): number {
  return outcomes.reduce((total: number, day: DayOutcome): number => total + (day.score ?? 0) +
    (day.placedKeys.length > 0 ? OPTIONAL_VISIT_SCORE : 0), 0);
}

/**
 * 先安排固定事项和换城时间块，再对可选候选做增量搜索：每一步保留分数最好的若干条路径，同分按稳定标识排序。
 * 比较不同的日期分配顺序，并报告最终仍然放不下的必去点。
 */
export function scheduleTrip(input: ScheduleInput): ScheduleResult {
  if (input.days.length === 0) {
    return { steps: [], placedKeys: [], droppedKeys: [], issues: [{ severity: 'hard', code: 'no_dates', date: '',
      items: [], message: '行程日期尚未确定', neededInput: '说明出发和返程日期' }] };
  }
  let outcomes = runDays(input, input.days);
  if (input.days.length > 1) {
    const shortestFirst = input.days.slice().sort((a: TravelDayWindow, b: TravelDayWindow): number =>
      clockMinutes(a.endTime) - clockMinutes(a.startTime) - clockMinutes(b.endTime) + clockMinutes(b.startTime));
    for (const order of [shortestFirst, input.days.slice().reverse()]) {
      const candidate = runDays(input, order);
      if (tripRouteScore(candidate) > tripRouteScore(outcomes)) {
        outcomes = input.days.map((day: TravelDayWindow): DayOutcome => candidate[order.indexOf(day)]);
      }
    }
  }
  const steps: ScheduledStep[] = [];
  const placedKeys: string[] = [];
  const droppedKeys: string[] = [];
  const issues: ScheduleIssue[] = [];
  for (let i = 0; i < outcomes.length; i++) {
    const outcome = outcomes[i];
    for (let s = 0; s < outcome.steps.length; s++) steps.push(outcome.steps[s]);
    for (let p = 0; p < outcome.placedKeys.length; p++) placedKeys.push(outcome.placedKeys[p]);
    for (let q = 0; q < outcome.issues.length; q++) issues.push(outcome.issues[q]);
  }
  const visited = new Set<string>(placedKeys);
  const allowedDates = new Set<string>(input.days.map((day: TravelDayWindow): string => day.date));
  const cityDays = new Map<string, string>();
  for (let i = 0; i < input.days.length; i++) {
    if (!cityDays.has(input.days[i].city)) cityDays.set(input.days[i].city, input.days[i].date + ' ' + input.days[i].startTime + ' 至 ' +
      input.days[i].endTime);
  }
  for (let i = 0; i < input.places.length; i++) {
    const place = input.places[i];
    if (visited.has(place.key) || isPlaceAvoided(place, input.avoid)) continue;
    if (place.fixedDate !== undefined && !allowedDates.has(place.fixedDate)) {
      if (place.priority === 'must') {
        issues.push({ severity: 'hard', code: 'must_visit_outside_trip', date: place.fixedDate, items: [place.name],
          message: '「' + place.name + '」指定的日期 ' + place.fixedDate + ' 不在行程内', neededInput: '调整该地点的日期或行程日期' });
      }
      continue;
    }
    if (place.priority === 'must') {
      // 指定了具体时间的必去点按固定事项处理，其冲突已在当天报告。
      if (place.fixedStart !== undefined && issues.some((issue: ScheduleIssue): boolean =>
        issue.severity === 'hard' && issue.items.includes(place.name))) continue;
      if (closedOnEveryPossibleDay(input, place)) {
        issues.push({ severity: 'hard', code: 'closed_on_day', date: place.fixedDate ?? '', items: [place.name],
          message: '「' + place.name + '」在这次行程能安排的日期都闭馆，开放时间是 ' + (place.openHours?.open ?? '') + '-' +
            (place.openHours?.close ?? ''),
          neededInput: '调整行程日期，或者把「' + place.name + '」从必去地点里去掉' });
        continue;
      }
      const arrival = pendingArrival(input, place.city);
      issues.push({ severity: 'hard', code: arrival === undefined ? 'must_visit_unplaced' : 'transfer_time_required',
        date: place.fixedDate ?? (cityDays.get(place.city) ?? ''),
        items: [place.name], message: arrival === undefined ? '必去点「' + place.name + '」放不进 ' + place.city + ' 的活动时间' +
          (cityDays.has(place.city) ? '（' + (cityDays.get(place.city) ?? '') + '）' : '') :
          '到达 ' + place.city + ' 的时间未定，无法安排必去点「' + place.name + '」',
        neededInput: arrival === undefined ? '延长活动时间、减少必去点，或增加 ' + place.city + ' 的天数' :
          '说明从 ' + arrival.fromCity + ' 到 ' + arrival.toCity + ' 的时间或车次' });
      continue;
    }
    if (cityDays.has(place.city)) droppedKeys.push(place.key);
  }
  return { steps: steps, placedKeys: placedKeys, droppedKeys: droppedKeys, issues: issues };
}

/** 该城市到达日的跨城时间是否仍未确定；未确定时返回那段跨城交通。 */
function pendingArrival(input: ScheduleInput, city: string): TravelTransferBlock | undefined {
  for (let i = 0; i < input.transfers.length; i++) {
    const transfer = input.transfers[i];
    if (transfer.toCity === city && transfer.startTime === undefined &&
      input.days.some((day: TravelDayWindow): boolean => day.date === transfer.date)) return transfer;
  }
  return undefined;
}

/** 这个地点在行程里所有可能安排的日期都闭馆。 */
function closedOnEveryPossibleDay(input: ScheduleInput, place: TravelPlace): boolean {
  if (place.openHours === undefined) return false;
  let possibleDays = 0;
  for (let i = 0; i < input.days.length; i++) {
    const day = input.days[i];
    if (day.city !== place.city || (place.fixedDate !== undefined && place.fixedDate !== day.date)) continue;
    possibleDays++;
    if (!isClosedOn(place.openHours, day.date)) return false;
  }
  return possibleDays > 0;
}

/**
 * 独立检查：只依据排程结果核对日期、城市、必去点、重复、停留、路线缓冲、活动重叠和已知费用。
 */
export function checkSchedule(result: ScheduleResult, input: ScheduleInput): ScheduleIssue[] {
  const issues: ScheduleIssue[] = result.issues.slice();
  const days = new Set<string>(input.days.map((day: TravelDayWindow): string => day.date));
  const cityOf = new Map<string, string>();
  const windowOf = new Map<string, TravelDayWindow>();
  for (let i = 0; i < input.days.length; i++) {
    cityOf.set(input.days[i].date, input.days[i].city);
    windowOf.set(input.days[i].date, input.days[i]);
  }
  const byDate = new Map<string, ScheduledStep[]>();
  for (let i = 0; i < result.steps.length; i++) {
    const step = result.steps[i];
    if (step.startTime === '') continue;
    const list = byDate.get(step.date) ?? [];
    list.push(step);
    byDate.set(step.date, list);
  }
  const placeOf = new Map<string, TravelPlace>();
  for (let i = 0; i < input.places.length; i++) placeOf.set(input.places[i].key, input.places[i]);
  const counts = new Map<string, number>();
  let knownCost = 0;
  let estimatedCost = 0;
  let pendingCosts = 0;
  for (const entry of Array.from(byDate.entries())) {
    const date = entry[0];
    const steps = entry[1].slice().sort((a: ScheduledStep, b: ScheduledStep): number => a.startTime.localeCompare(b.startTime));
    const walking = dailyWalking(steps, input);
    if (input.dailyWalkLimitMeters !== undefined && walking.meters > input.dailyWalkLimitMeters) {
      issues.push({ severity: 'hard', code: 'walk_limit_exceeded', date: date, items: steps.map((s: ScheduledStep): string => s.title),
        message: date + ' 景点间步行已达 ' + walking.meters + ' 米，超过每日上限', neededInput: '调整交通方式或减少景点' });
    }
    if (walking.partial && input.dailyWalkLimitMeters !== undefined) {
      issues.push({ severity: 'soft', code: 'walk_unverified', date: date, items: [], message: date + ' 部分步行距离无法核实' });
    }
    for (let i = 0; i < steps.length; i++) {
      const step = steps[i];
      if (!days.has(date) || !isBriefDate(date)) {
        issues.push({ severity: 'hard', code: 'step_outside_trip', date: date, items: [step.title], message: '「' + step.title + '」不在行程日期内' });
      }
      if (step.city !== '' && step.city !== (cityOf.get(date) ?? '')) {
        issues.push({ severity: 'hard', code: 'step_wrong_city', date: date, items: [step.title], message: '「' + step.title + '」不在当天所在的城市' });
      }
      const window = windowOf.get(date);
      if (window !== undefined && (step.startTime < window.startTime || step.endTime > window.endTime)) {
        issues.push({ severity: 'hard', code: 'step_outside_window', date: date, items: [step.title],
          message: '「' + step.title + '」超出当天的活动时间', neededInput: '延长 ' + date + ' 的活动时间' });
      }
      if (i > 0 && steps[i].startTime < steps[i - 1].endTime) {
        issues.push({ severity: 'hard', code: 'activity_overlap', date: date, items: [steps[i - 1].title, step.title],
          message: '「' + steps[i - 1].title + '」与「' + step.title + '」时间重叠', neededInput: '减少 ' + date + ' 的安排或延长时间' });
      }
      if (step.placeKey.length > 0) {
        counts.set(step.placeKey, (counts.get(step.placeKey) ?? 0) + 1);
        const rawPlace = placeOf.get(step.placeKey);
        const place = rawPlace ? onDate(rawPlace, date) : undefined;
        if (place !== undefined) {
          if (step.dwellMinutes < SCHEDULE_MIN_VISIT_MINUTES) {
            issues.push({ severity: 'hard', code: 'dwell_too_short', date: date, items: [step.title], message: '「' + step.title + '」的停留时间不足' });
          }
          if (step.fixed && place.fixedStart !== undefined && step.startTime !== place.fixedStart) {
            issues.push({ severity: 'hard', code: 'fixed_time_changed', date: date, items: [step.title], message: '「' + step.title + '」没有按指定时间开始' });
          }
          // 有开放时间的地点：不能安排在闭馆日，游览必须落在开放时段内。
          if (place.openHours !== undefined) {
            if (isClosedOn(place.openHours, date)) {
              issues.push({ severity: 'hard', code: 'closed_on_day', date: date, items: [step.title],
                message: '「' + step.title + '」在 ' + date + ' 闭馆' });
            } else if (clockMinutes(step.startTime) < openMinutesOf(place.openHours) ||
              clockMinutes(step.endTime) > closeMinutesOf(place.openHours) ||
              (place.openHours.lastEntry && step.startTime > place.openHours.lastEntry)) {
              issues.push({ severity: 'hard', code: 'outside_opening_hours', date: date, items: [step.title],
                message: '「' + step.title + '」的开放时间是 ' + place.openHours.open + '-' + place.openHours.close +
                  '，安排的 ' + step.startTime + '-' + step.endTime + ' 不在开放时段内' });
            }
          }
          // 同一空档内相邻的两个地点之间必须留足地图路线时间（含缓冲）。
          if (i > 0 && step.routeMinutes > 0 && steps[i - 1].placeKey.length > 0) {
            const previous = placeOf.get(steps[i - 1].placeKey);
            if (previous !== undefined) {
              const raw = input.route(previous, place, input.transport).minutes;
              const gap = clockMinutes(step.startTime) - clockMinutes(steps[i - 1].endTime);
              if (gap < raw || step.routeMinutes < raw) {
                issues.push({ severity: 'hard', code: 'route_buffer_missing', date: date, items: [steps[i - 1].title, step.title],
                  message: '「' + steps[i - 1].title + '」到「' + step.title + '」没有留足路上时间', neededInput: '减少 ' + date + ' 的安排' });
              }
            }
          }
          if (isPlaceAvoided(place, input.avoid)) {
            issues.push({ severity: 'hard', code: 'avoided_place', date: date, items: [step.title], message: '「' + step.title + '」是用户要求回避的地点' });
          }
        }
      }
      if (step.kind === 'transfer' || step.kind === 'rest') continue;
      if (step.costState === 'map') knownCost += step.estimatedCny;
      else if (step.costState === 'rough') estimatedCost += step.estimatedCny;
      else if (placeOf.get(step.placeKey)?.costCny !== undefined) estimatedCost += placeOf.get(step.placeKey)?.costCny ?? 0;
      else pendingCosts++;
      if (step.routeCostCny !== undefined) {
        if (!step.routeExact || (step.routeMode ?? input.transport) === 'taxi') estimatedCost += step.routeCostCny;
        else knownCost += step.routeCostCny;
      }
      else if (step.routeMinutes > 0 && (step.routeMode ?? input.transport) !== 'walk') pendingCosts++;
    }
  }
  for (let i = 0; i < input.places.length; i++) {
    const place = input.places[i];
    if (place.priority !== 'must' || isPlaceAvoided(place, input.avoid)) continue;
    const count = counts.get(place.key) ?? 0;
    if (count === 0) {
      issues.push({ severity: 'hard', code: 'must_visit_missing', date: place.fixedDate ?? '', items: [place.name],
        message: '必去点「' + place.name + '」没有排进行程', neededInput: '延长活动时间或减少必去点' });
    } else if (count > 1) {
      issues.push({ severity: 'hard', code: 'duplicate_visit', date: place.fixedDate ?? '', items: [place.name], message: '「' + place.name + '」被重复安排' });
    }
  }
  if (input.budgetCny > 0 && knownCost > input.budgetCny) {
    issues.push({ severity: 'hard', code: 'budget_exceeded', date: '', items: [], message: '已知费用 ' + knownCost.toString() +
      ' 元超过预算 ' + input.budgetCny.toString() + ' 元', neededInput: '提高预算或去掉部分收费项目' });
  }
  if (estimatedCost > 0) {
    const over = input.budgetCny > 0 && knownCost + estimatedCost > input.budgetCny;
    issues.push({ severity: 'soft', code: over ? 'estimated_over_budget' : 'cost_estimated', date: '', items: [],
      message: '已知费用 ' + knownCost + ' 元，另有估算费用 ' + estimatedCost + ' 元' + (over ? '，可能超出预算' : '') });
  }
  if (pendingCosts > 0) {
    issues.push({ severity: 'soft', code: 'cost_unverified', date: '', items: [],
      message: '已知费用小计 ' + knownCost.toString() + ' 元，另有 ' + pendingCosts.toString() + ' 项费用待核验' });
  }
  return issues;
}

export function hasHardIssues(issues: ScheduleIssue[]): boolean {
  return issues.some((issue: ScheduleIssue): boolean => issue.severity === 'hard');
}

export function firstNeededInput(issues: ScheduleIssue[]): string {
  for (let i = 0; i < issues.length; i++) {
    if (issues[i].severity === 'hard') return issues[i].neededInput ?? issues[i].message;
  }
  return '';
}

export function isScheduleClock(value: string): boolean {
  return isBriefClock(value);
}
