import { DEFAULT_VISIT_MINUTES,
  MIN_VISIT_MINUTES,
  MAX_VISIT_MINUTES,
  AMBIGUOUS_PLACE_CHOICES,
  MAX_GUIDE_VERIFICATIONS_PER_CITY,
  MIN_OPTIONAL_RATING,
  RELAXED_MIN_OPTIONAL_RATING,
  MIN_OPTIONAL_PER_CITY,
  MIN_GUIDE_RATING,
  MEAL_SEARCH_RADIUS_METERS,
  MEAL_WIDE_SEARCH_RADIUS_METERS,
  MIN_RESTAURANT_RATING,
  RESTAURANT_CANDIDATE_COUNT,
  ARRIVAL_EXIT_MINUTES,
  NIGHT_ARRIVAL_MINUTES,
  OVERNIGHT_REST_MINUTES,
  TRAIN_DEPARTURE_BUFFER_MINUTES,
  FLIGHT_DEPARTURE_BUFFER_MINUTES,
  LAST_MINUTE_OF_DAY } from './TravelPlanningPolicy';
// 规划管线（docs/superpowers/specs/2026-12-14-travel-planning-design.md §5、§6）。
// 阶段：参考攻略推荐、在高德上核实地点并查天气、估算路线、排程、检查；只有检查通过的结果才由调用方保存为草稿。
// 地点先由攻略参考给出值得去的清单，再逐个到地图上核实；地图热度和用户兴趣用来补足。
// 按输入指纹复用候选、天气与路线；城市、日期或交通模式变化时重新查询相关数据。

import type { BriefHotel, BriefJourneyTime, PlanningBrief, BriefCitySegment, BriefDayWindow } from './PlanningBrief';
import { BRIEF_DEFAULT_TIME_ZONE, briefDateOfDay, briefDayCount } from './PlanningBrief';
import type { ScheduledStep, ScheduleInput, ScheduleIssue, ScheduleResult, TravelDayWindow, TravelPlace, TravelRouteEstimate,
  TravelRouteLookup, TravelTransferBlock } from './TripScheduler';
import { SCHEDULE_MEAL_TITLES, checkSchedule, dailyWalking, hasHardIssues, isPlaceAvoided, roughRouteMinutes, scheduleTrip,
  clockMinutes, minutesClock, travelMinutes, travelStraightMeters } from './TripScheduler';
import type { TravelTaskPhase, TravelWaitingInput } from './TravelTask';
import type { TripPlanDay, TripStepInput, TripStepRoute } from './TripPlan';
import { parseOpenHours } from './TravelOpenHours';
import { openHoursText, weekdayOfDate } from './TravelOpenHours';
import { tripLocalTime } from './TripPlan';
import { TRAVEL_TRANSPORT_LABELS } from './TravelText';
import { isScenicFacility } from './TravelPlaceFacts';

/** 某个城市某一天的天气：展示用的文字，以及用来给出出行提示的分项。 */
export interface TravelWeatherDay {
  date: string;
  city: string;
  text: string;
  dayWeather?: string;
  nightWeather?: string;
  /** 白天和夜间的气温（摄氏度）。 */
  dayTemp?: number;
  nightTemp?: number;
}

/** 地图与路线端口：高德适配器实现，测试用固定数据实现。 */
export interface TravelMapPort {
  /** 按城市查询地点，返回按地图相关度排序的候选，带有地点类别。 */
  searchPlaces(city: string, keyword: string): Promise<TravelPlace[]>;
  /** 目的地未来几天的天气；预报窗口之外没有对应日期。 */
  forecast(city: string): Promise<TravelWeatherDay[]>;
  route(from: TravelPlace, to: TravelPlace, mode: string): Promise<TravelRouteEstimate | null>;
  /** 查找某个位置附近的餐厅，返回带评分和人均消费的候选。 */
  searchRestaurants(latitude: number, longitude: number, radiusMeters: number): Promise<TravelPlace[]>;
}

/** 一天里适合到访的时段；any 表示不限。 */
export type TravelGuidePeriod = 'any' | 'morning' | 'afternoon' | 'evening';

/** 从候选餐厅里为一天的午餐和晚餐各选一家。 */
export interface TravelMealPick {
  lunch: string;
  dinner: string;
}

/** 请攻略参考给出一个城市里值得安排的地点；推荐只是线索，之后仍要到地图上核实。 */
export interface TravelGuideRequest {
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

export interface TravelGuideSuggestion {
  /** 地点的常用全名，用于到地图上核实。 */
  name: string;
  topic: string;
  dwellMinutes: number;
  minimumDwellMinutes?: number;
  representativeness?: number;
  /** 一句话推荐理由，写进攻略里这一步的依据。 */
  reason: string;
  /** 适合到访的时段；省略或 any 表示不限。 */
  preferredPeriod?: TravelGuidePeriod;
  /** 是否主要在室内；省略表示不确定。 */
  indoor?: boolean;
}

/** 请攻略参考为某一天的午餐和晚餐各挑一家餐厅：只能从给出的候选里选。 */
export interface TravelMealRequest {
  city: string;
  /** 星期几，例如周六。 */
  weekday: string;
  interests: string[];
  avoid: string[];
  lunch: TravelGuideRestaurantOption[];
  dinner: TravelGuideRestaurantOption[];
}

export interface TravelGuideRestaurantOption {
  name: string;
  rating: number;
  /** 人均消费（元）；没有时省略。 */
  costCny?: number;
  address: string;
}

/** 攻略参考端口：由云端模型适配器实现，测试用固定数据实现。 */
export interface TravelGuidePort {
  suggest(request: TravelGuideRequest): Promise<TravelGuideSuggestion[]>;
  /** 从候选餐厅里为一天的午餐和晚餐各选一家；模型不可用时由规划管线按评分挑选。 */
  pickMeals?(request: TravelMealRequest): Promise<TravelMealPick>;
  /** 取消正在进行的请求；规划任务被取消时调用。 */
  cancel?(): void;
}

export interface TravelTaskSignal {
  readonly cancelled: boolean;
  throwIfCancelled(): void;
  /** 订阅取消信号，用来中止地图和模型请求；返回取消订阅的函数。 */
  onCancel?(listener: () => void): () => void;
}

export interface TravelCheckpoint {
  fingerprint: string;
  places: TravelPlace[];
  emptySearches?: string[];
  weather: TravelWeatherDay[];
  routes: Record<string, TravelRouteEstimate>;
  routeFormat?: number;
}

export interface TravelProgressPort {
  phase(phase: TravelTaskPhase, detail?: string): Promise<void>;
}

export type PlanRunOutcome = { kind: 'draft'; steps: TripStepInput[]; days: TripPlanDay[]; notes: string[];
  issues: ScheduleIssue[] } |
  { kind: 'waiting'; waitingFor: TravelWaitingInput[]; notes: string[] } |
  { kind: 'failed'; error: string };

export interface PlanRunInput {
  brief: PlanningBrief;
  checkpoint: TravelCheckpoint;
  /** 修订时只重算这些日期；其余日期的步骤由调用方沿用。 */
  onlyDates?: string[];
  retainedSteps?: TripStepInput[];
}

interface CollectedPlaces {
  places: TravelPlace[];
  waitingFor: TravelWaitingInput[];
}

interface GuideSuggestionsByCity {
  city: string;
  suggestions: TravelGuideSuggestion[];
}

/** 按关键词在地图上找地点时的筛选方式。 */
interface TravelResearchTopic {
  keyword: string;
  topic: string;
  /** 只保留属于这些类别的地点；为空表示不按类别筛选。 */
  categories: string[];
  /** 这批地点写进攻略依据的来源说明。 */
  basis: string;
}

export function emptyTravelCheckpoint(): TravelCheckpoint {
  return { fingerprint: '', places: [], weather: [], routes: {} };
}

export function travelRouteCacheKey(from: TravelPlace, to: TravelPlace, mode: string): string {
  return from.city + '|' + from.key + '|' + to.city + '|' + to.key + '|' + mode;
}

export function briefFingerprint(brief: PlanningBrief): string {
  return brief.cities.map((segment: BriefCitySegment): string => segment.city).join('>') + '|' + brief.startDate + '|' +
    brief.endDate + '|' + brief.transport;
}

/** 用户没有给出停留时间时，一次游览默认按 90 分钟安排。 */
const LUNCH_TITLE: string = '午餐';
const DINNER_TITLE: string = '晚餐';
/** 候选地点的标识前缀：按来源区分，保证同一次规划内稳定且不重复。 */
const PLACE_KEY_PREFIX = { searchResult: 'search:', mustVisit: 'must:', suggestion: 'sugg:', guide: 'guide:', topic: 'topic:', meal: 'meal:' };
/** 地图查询结果在检查点里的分隔符：城市、关键词与结果序号之间。 */
const SEARCH_KEY_SEPARATOR: string = '#';
/**
 * 没有攻略参考、或参考的地点不够时，按通用游览关键词在地图上找景点。
 * 只保留属于游览类别的地点（景点、博物馆、纪念馆和宗教场所），避免把写字楼、车站和道路排进行程。
 */
const FALLBACK_RESEARCH_TOPICS: TravelResearchTopic[] = [{ keyword: '旅游', topic: '观光',
  categories: ['风景名胜', '旅游景点', '博物馆', '纪念馆', '展览馆', '宗教场所'], basis: '地图热度' }];
const SCENIC_DISCOVERY_KEYWORDS: string[] = ['热门景区', '博物馆', '城市公园', '小吃街', '夜市'];
const ROUTE_REPAIR_ATTEMPTS: number = 4;
const ROUTE_FORMAT: number = 3;
const WEATHER_WAIT_MS: number = 2500;
/** 坏天气关键词：白天或夜间的天气描述里出现任何一个，就按坏天气给出提示。 */
const BAD_WEATHER_KEYWORDS: string[] = ['雨', '雪', '冰雹', '雾', '霾', '沙尘', '雷'];
/** 出行提示使用的温度阈值（摄氏度）。 */
const HIGH_TEMPERATURE_C: number = 30;
const LOW_TEMPERATURE_C: number = 5;
const LARGE_DIURNAL_RANGE_C: number = 10;
/** 主要在室内的地点类别。 */
const INDOOR_CATEGORY_KEYWORDS: string[] = ['博物馆', '展览馆', '纪念馆', '美术馆', '科技馆', '天文馆', '图书馆'];
/** 游客不会专程前往的地点类别；按类别名称的前缀判断。 */
const NON_VISIT_CATEGORY_PREFIXES: string[] = ['交通设施服务', '地名地址信息', '商务住宅', '公司企业', '汽车服务', '汽车销售',
  '汽车维修', '金融保险服务', '政府机构及社会团体', '通行设施', '室内设施'];

function clonePlace(source: TravelPlace, key: string, priority: string, topic: string, dwellMinutes: number, basis: string,
  fixed?: { date?: string; start?: string; kind?: string }): TravelPlace {
  const place: TravelPlace = { key: key, name: source.name, city: source.city, poiId: source.poiId, address: source.address,
    latitude: source.latitude, longitude: source.longitude, priority: priority === 'must' ? 'must' : 'optional',
    topic: topic, dwellMinutes: dwellMinutes, estimatedCny: source.estimatedCny, costState: source.costState, basis: basis };
  if (source.category !== undefined) place.category = source.category;
  place.bookingState = source.bookingState;
  place.indoor = source.indoor;
  place.openHours = source.openHours;
  if (isIndoorCategory(source.category ?? '')) place.indoor = true;
  if (source.rating !== undefined) place.rating = source.rating;
  if (source.costCny !== undefined) place.costCny = source.costCny;
  if (source.openTimeText !== undefined) {
    const hours = parseOpenHours(source.openTimeText);
    place.openTimeText = source.openTimeText;
    if (hours !== null) place.openHours = hours;
  }
  if (source.preferredPeriod !== undefined) place.preferredPeriod = source.preferredPeriod;
  if (fixed !== undefined && fixed.date !== undefined) place.fixedDate = fixed.date;
  if (fixed !== undefined && fixed.start !== undefined) place.fixedStart = fixed.start;
  if (fixed !== undefined && fixed.kind !== undefined) place.fixedKind = fixed.kind;
  return place;
}

/** 类别里出现室内场所的地点，坏天气那天优先安排。 */
function isIndoorCategory(category: string): boolean {
  return INDOOR_CATEGORY_KEYWORDS.some((keyword: string): boolean => category.indexOf(keyword) >= 0);
}

function poiIdentity(place: TravelPlace): string {
  return place.poiId.length > 0 ? place.poiId : place.city + ':' + place.name + ':' + place.address;
}

function isVisitable(place: TravelPlace): boolean {
  const category = place.category ?? '';
  return !isScenicFacility(place.name) && !NON_VISIT_CATEGORY_PREFIXES.some((prefix: string): boolean => category.startsWith(prefix));
}

function matchesCategories(place: TravelPlace, categories: string[]): boolean {
  const category = place.category ?? '';
  return categories.length === 0 || categories.some((expected: string): boolean => category.indexOf(expected) >= 0);
}

/**
 * 值得游客前往的地点类别，用来在几个名称相近的结果里挑出真正的景点或展馆，
 * 而不是同名衍生出来的停车场、出入口或周边商户。
 */
const VISIT_WORTHY_CATEGORY_PREFIXES: string[] = ['风景名胜', '科教文化服务', '体育休闲服务'];
/** 用户说法里常见的通用后缀：完整名称查不到时，去掉后缀再找一次。 */
const GENERIC_NAME_SUFFIXES: string[] = ['观景平台', '观景台', '风景区', '景区', '古镇', '古街', '步行街', '街区', '展览馆', '博物馆', '纪念馆', '公园', '站'];
/** 逐步放宽名称匹配时，名称至少要保留的字数。 */
const MIN_NAME_PREFIX_LENGTH: number = 2;

interface NamedPlaceChoice {
  /** 最可能的那个地点；需要用户选择或没有找到时为 null。 */
  place: TravelPlace | null;
  /** 同名但地址不同的几个地点，供用户选择。 */
  candidates: TravelPlace[];
}

function visitWorthyRank(place: TravelPlace): number {
  const category = place.category ?? '';
  return VISIT_WORTHY_CATEGORY_PREFIXES.some((prefix: string): boolean => category.startsWith(prefix)) ? 0 : 1;
}

/** 几个名称相近的结果里，先选景点或展馆，再选名称最接近实际用来匹配的说法的，最后保持地图的相关度顺序。 */
function compareNamedCandidates(needle: string): (a: TravelPlace, b: TravelPlace) => number {
  const nameRank = (place: TravelPlace): number => {
    if (place.name === needle) return 0;
    const city = place.city.replace(/市$/, '');
    const name = place.name.startsWith(city) ? place.name.slice(city.length).replace(/^市/, '') : place.name;
    return name === needle || name.replace(/(博物馆|纪念馆|风景区|景区|古街|步行街)$/, '') === needle ? 1 : 2;
  };
  return (a: TravelPlace, b: TravelPlace): number => visitWorthyRank(a) - visitWorthyRank(b) ||
    nameRank(a) - nameRank(b) ||
    Math.abs(a.name.length - needle.length) - Math.abs(b.name.length - needle.length) || 0;
}

/**
 * 在地图结果里找出用户说的那个地点。先找名称包含完整说法的结果；找不到时去掉通用后缀，
 * 再按名称开头的说法从长到短逐级放宽。排最前的地点如果有多个同名但地址不同的结果，需要用户选择。
 */
function resolveNamedPlace(results: TravelPlace[], keyword: string): NamedPlaceChoice {
  const visitable = results.filter((place: TravelPlace): boolean => isVisitable(place));
  const attempt = (needle: string): TravelPlace[] =>
    visitable.filter((place: TravelPlace): boolean => place.name.indexOf(needle) >= 0);
  let needle = keyword;
  let matched = attempt(needle);
  if (matched.length === 0) {
    let core = keyword;
    for (let i = 0; i < GENERIC_NAME_SUFFIXES.length; i++) {
      const suffix = GENERIC_NAME_SUFFIXES[i];
      if (core.length - suffix.length >= MIN_NAME_PREFIX_LENGTH && core.endsWith(suffix)) {
        core = core.slice(0, core.length - suffix.length);
        break;
      }
    }
    needle = core;
    matched = attempt(needle);
    for (let length = keyword.length - 1; matched.length === 0 && length >= MIN_NAME_PREFIX_LENGTH; length--) {
      needle = keyword.slice(0, length);
      matched = attempt(needle);
    }
  }
  if (matched.length === 0) return { place: null, candidates: [] };
  const ranked = matched.slice().sort(compareNamedCandidates(needle));
  const topName = ranked[0].name;
  const sameName = ranked.filter((place: TravelPlace): boolean => place.name === topName);
  if (sameName.length > 1) return { place: null, candidates: sameName.slice(0, AMBIGUOUS_PLACE_CHOICES) };
  return { place: ranked[0], candidates: [] };
}

function clampVisitMinutes(minutes: number): number {
  if (!Number.isFinite(minutes)) return DEFAULT_VISIT_MINUTES;
  return Math.min(MAX_VISIT_MINUTES, Math.max(MIN_VISIT_MINUTES, Math.round(minutes)));
}

/** 查询结果按城市与关键词保存在检查点里，输入指纹不变时直接复用。 */
async function cachedSearch(city: string, keyword: string, checkpoint: TravelCheckpoint, map: TravelMapPort,
  signal: TravelTaskSignal): Promise<TravelPlace[]> {
  const cacheKey = PLACE_KEY_PREFIX.searchResult + city + ':' + keyword + SEARCH_KEY_SEPARATOR;
  const cached = checkpoint.places.filter((place: TravelPlace): boolean => place.city === city && place.key.startsWith(cacheKey));
  if (cached.length > 0) return cached;
  if (checkpoint.emptySearches?.includes(cacheKey) === true) return [];
  signal.throwIfCancelled();
  const seen = new Set<string>();
  const results = (await map.searchPlaces(city, keyword)).filter((place: TravelPlace): boolean => {
    const id = poiIdentity(place);
    if (place.city !== city || seen.has(id) || !Number.isFinite(place.latitude) || !Number.isFinite(place.longitude)) return false;
    seen.add(id);
    return true;
  });
  signal.throwIfCancelled();
  if (results.length === 0) {
    const empty = checkpoint.emptySearches ?? [];
    empty.push(cacheKey);
    checkpoint.emptySearches = empty;
  }
  const stored: TravelPlace[] = results.map((place: TravelPlace, index: number): TravelPlace =>
    clonePlace(place, cacheKey + index.toString(), place.priority, place.topic, place.dwellMinutes, place.basis));
  for (let i = 0; i < stored.length; i++) checkpoint.places.push(stored[i]);
  return stored;
}

/** 请攻略参考为每个城市给出值得安排的地点；参考不可用时退回按地图热度安排。 */
async function researchGuide(brief: PlanningBrief, guide: TravelGuidePort | undefined, signal: TravelTaskSignal,
  notes: string[], places: TravelPlace[]): Promise<GuideSuggestionsByCity[]> {
  if (guide === undefined) return [];
  // 任务被取消时同步中止模型请求，不让被取消的规划继续占用模型额度。
  const unsubscribe = signal.onCancel === undefined ? (): void => {} :
    signal.onCancel((): void => { if (guide.cancel !== undefined) guide.cancel(); });
  try {
    const result: GuideSuggestionsByCity[] = [];
    for (let i = 0; i < brief.cities.length; i++) {
      const segment = brief.cities[i];
      signal.throwIfCancelled();
      const suggestions = await guide.suggest({ city: segment.city, days: briefDayCount(segment.startDate, segment.endDate),
        startDate: segment.startDate, endDate: segment.endDate, dailyWalkLimitMeters: brief.dailyWalkLimitMeters,
        areas: (brief.hotels ?? []).filter((hotel: BriefHotel): boolean => hotel.city === segment.city)
          .map((hotel: BriefHotel): string => hotel.address || hotel.name || ''),
        candidateNames: places.filter((place: TravelPlace): boolean => place.city === segment.city &&
          place.priority === 'optional').slice(0, 24).map((place: TravelPlace): string => place.name),
        interests: brief.interests, avoid: brief.avoid, companions: brief.companions, pace: brief.pace });
      signal.throwIfCancelled();
      result.push({ city: segment.city, suggestions: suggestions });
    }
    return result;
  } catch (error) {
    if (signal.cancelled) throw error as Error;
    notes.push('攻略参考暂时不可用，这次只按地图热度安排地点');
    return [];
  } finally {
    unsubscribe();
  }
}

/**
 * 收集候选：必去点逐个核实；攻略参考的推荐地点到地图上核实后优先安排；
 * 再用用户兴趣和通用游览关键词补足。只有匹配到具体地点的才会参与排程。
 */
async function collectPlaces(brief: PlanningBrief, checkpoint: TravelCheckpoint, map: TravelMapPort,
  guide: TravelGuidePort | undefined, signal: TravelTaskSignal, notes: string[]): Promise<CollectedPlaces> {
  const places: TravelPlace[] = [];
  const waitingFor: TravelWaitingInput[] = [];
  const cities = brief.cities.map((segment: BriefCitySegment): string => segment.city);
  for (let i = 0; i < brief.mustVisit.length; i++) {
    const item = brief.mustVisit[i];
    if (item.unmatched === true || cities.indexOf(item.city) < 0) {
      waitingFor.push({ field: 'must_visit', date: '', items: [item.name],
        message: '「' + item.name + '」还没有对应到行程中的城市，请说明它在哪个城市' });
      continue;
    }
    const choice = resolveNamedPlace(await cachedSearch(item.city, item.name, checkpoint, map, signal), item.name);
    if (choice.place === null && choice.candidates.length === 0) {
      waitingFor.push({ field: 'places', date: '', items: [item.name],
        message: '高德没有找到「' + item.name + '」，请换一个名称或说明它的具体位置' });
      continue;
    }
    if (choice.place === null) {
      waitingFor.push({ field: 'places', date: '', items: choice.candidates.map((place: TravelPlace): string => place.name + '，' + place.address),
        message: '「' + item.name + '」在' + item.city + '有多个同名地点，请选择要去的一个' });
      continue;
    }
    const dayIndex = item.dayIndex === undefined ? 0 : item.dayIndex;
    const date = item.dayIndex === undefined ? undefined : briefDateOfDay(brief, dayIndex);
    const verified = choice.place;
    if (item.bookingState === 'unavailable' || verified.bookingState === 'unavailable') {
      waitingFor.push({ field: 'must_visit', date: date ?? '', items: [item.name],
        message: '「' + item.name + '」预约不可用，请核实预约或调整日期' });
      continue;
    }
    const duplicate = places.find((place: TravelPlace): boolean =>
      poiIdentity(place) === poiIdentity(verified) &&
      (place.fixedDate === undefined || date === undefined || place.fixedDate === date) &&
      (place.fixedStart === undefined || item.startTime === undefined || place.fixedStart === item.startTime));
    if (duplicate !== undefined) {
      duplicate.fixedDate = duplicate.fixedDate ?? date;
      duplicate.fixedStart = duplicate.fixedStart ?? item.startTime;
      if (item.durationMinutes !== undefined) {
        duplicate.dwellMinutes = item.durationMinutes;
        duplicate.dwellFromUser = true;
      }
      if (item.kind === 'reservation') duplicate.fixedKind = item.kind;
      if (item.bookingState === 'confirmed') {
        duplicate.bookingState = item.bookingState;
        duplicate.bookingFromUser = true;
      }
      continue;
    }
    const must = clonePlace(verified, PLACE_KEY_PREFIX.mustVisit + item.id, 'must', '', item.durationMinutes ?? DEFAULT_VISIT_MINUTES, '用户必去',
      { date: date, start: item.startTime, kind: item.kind });
    must.dwellFromUser = item.durationMinutes !== undefined;
    if (item.bookingState !== undefined && item.bookingState !== 'unknown') {
      must.bookingState = item.bookingState;
      must.bookingFromUser = true;
    }
    places.push(must);
  }
  const seen = new Set<string>(places.map((place: TravelPlace): string => poiIdentity(place)));
  const addOptional = (source: TravelPlace, key: string, topic: string, dwellMinutes: number, basis: string,
    recommended: boolean): TravelPlace | null => {
    const identity = poiIdentity(source);
    if (seen.has(identity) || !isVisitable(source) || source.bookingState === 'unavailable') return null;
    if (/(景区|公园|博物馆|纪念馆|古街|古镇|园区)[-·—]/.test(source.name)) return null;
    seen.add(identity);
    const place = clonePlace(source, key, 'optional', topic, dwellMinutes, basis);
    if (recommended) place.recommended = true;
    if (isIndoorCategory(topic)) place.indoor = true;
    places.push(place);
    return place;
  };
  for (let i = 0; i < brief.suggestions.length; i++) {
    const item = brief.suggestions[i];
    if (item.unmatched === true || cities.indexOf(item.city) < 0) continue;
    const choice = resolveNamedPlace(await cachedSearch(item.city, item.name, checkpoint, map, signal), item.name);
    if (choice.place === null) {
      notes.push('没有找到建议地点「' + item.name + '」，已跳过');
      continue;
    }
    const added = addOptional(choice.place, PLACE_KEY_PREFIX.suggestion + item.city + ':' + item.name, item.topic ?? '',
      item.durationMinutes ?? DEFAULT_VISIT_MINUTES, '旅行建议', false);
    if (added !== null) added.dwellFromUser = item.durationMinutes !== undefined;
  }
  const topics: TravelResearchTopic[] = FALLBACK_RESEARCH_TOPICS.slice();
  for (let k = 0; k < brief.interests.length; k++) {
    const interest = brief.interests[k];
    topics.push({ keyword: interest, topic: interest, categories: [], basis: '兴趣：' + interest });
  }
  const failures: string[] = [];
  // 评分略低于要求的地点先留着：某个城市按评分筛完可选地点太少时，再用它们补足。
  const secondTier: TravelPlace[][] = cities.map((): TravelPlace[] => []);
  for (let c = 0; c < cities.length; c++) {
    const city = cities[c];
    for (let t = 0; t < topics.length; t++) {
      const topic = topics[t];
      signal.throwIfCancelled();
      let results: TravelPlace[] = [];
      try {
        results = await cachedSearch(city, topic.keyword, checkpoint, map, signal);
      } catch (error) {
        if (signal.cancelled) throw error as Error;
        failures.push((error as Error).message);
        continue;
      }
      for (let r = 0; r < results.length; r++) {
        if (!matchesCategories(results[r], topic.categories) || isPlaceAvoided(results[r], brief.avoid)) continue;
        const rating = results[r].rating;
        if (rating !== undefined && rating >= MIN_OPTIONAL_RATING) {
          addOptional(results[r], PLACE_KEY_PREFIX.topic + city + ':' + poiIdentity(results[r]), topic.topic, DEFAULT_VISIT_MINUTES,
            topic.basis, false);
        } else if (rating !== undefined && rating >= RELAXED_MIN_OPTIONAL_RATING) {
          secondTier[c].push(results[r]);
        }
      }
    }
  }
  for (let c = 0; c < cities.length; c++) {
    const city = cities[c];
    const optional = places.filter((place: TravelPlace): boolean => place.priority === 'optional' && place.city === city);
    if (optional.length >= MIN_OPTIONAL_PER_CITY) continue;
    const ranked = secondTier[c].slice().sort((a: TravelPlace, b: TravelPlace): number => (b.rating ?? 0) - (a.rating ?? 0));
    let added = 0;
    for (let i = 0; i < ranked.length && optional.length + added < MIN_OPTIONAL_PER_CITY; i++) {
      if (addOptional(ranked[i], PLACE_KEY_PREFIX.topic + cities[c] + ':' + poiIdentity(ranked[i]), '', DEFAULT_VISIT_MINUTES,
        '地图热度', false) !== null) added++;
    }
    if (added > 0) notes.push(cities[c] + '评分较高的地点不多，补进了 ' + added.toString() + ' 个评分 ' + RELAXED_MIN_OPTIONAL_RATING.toString() + ' 分以上的地点');
    if (optional.length + added >= MIN_OPTIONAL_PER_CITY) continue;
    for (const keyword of SCENIC_DISCOVERY_KEYWORDS) {
      let results: TravelPlace[];
      try {
        results = await cachedSearch(city, city + keyword, checkpoint, map, signal);
      } catch (error) {
        if (signal.cancelled) throw error as Error;
        failures.push((error as Error).message);
        continue;
      }
      for (const place of results) {
        if (place.city !== city || !isVisitable(place) || isPlaceAvoided(place, brief.avoid) ||
          !Number.isFinite(place.latitude) || !Number.isFinite(place.longitude) ||
          (place.rating !== undefined && place.rating < RELAXED_MIN_OPTIONAL_RATING)) continue;
        if (!matchesCategories(place, FALLBACK_RESEARCH_TOPICS[0].categories.concat(['公园', '美食街', '小吃街', '夜市'])) &&
          !/美食街|小吃街|夜市/.test(place.name)) continue;
        // 已有已评分景点时优先使用原候选，无评分地点用于补足空池。
        if (place.rating === undefined && optional.length + added > 0) continue;
        if (addOptional(place, PLACE_KEY_PREFIX.topic + city + ':' + poiIdentity(place), keyword, DEFAULT_VISIT_MINUTES,
          '高德分类搜索', false) !== null) added++;
        if (optional.length + added >= MIN_OPTIONAL_PER_CITY) break;
      }
      if (optional.length + added >= MIN_OPTIONAL_PER_CITY) break;
    }
  }
  const guideSuggestions = await researchGuide(brief, guide, signal, notes, places);
  for (let c = 0; c < guideSuggestions.length; c++) {
    const entry = guideSuggestions[c];
    if (cities.indexOf(entry.city) < 0) continue;
    let notFound = 0;
    const suggestions = entry.suggestions.slice(0, MAX_GUIDE_VERIFICATIONS_PER_CITY);
    for (let i = 0; i < suggestions.length; i++) {
      const suggestion = suggestions[i];
      if (suggestion.name.trim().length === 0) continue;
      const choice = resolveNamedPlace(await cachedSearch(entry.city, suggestion.name, checkpoint, map, signal), suggestion.name);
      if (choice.place === null) {
        notFound++;
        continue;
      }
      // 攻略推荐的地点评分要求略宽：没有评分或评分偏低的也保留，由排程按评分排序。
      if (choice.place.rating !== undefined && choice.place.rating < MIN_GUIDE_RATING) {
        notFound++;
        continue;
      }
      const existing = places.find((item: TravelPlace): boolean => item.priority === 'optional' &&
        poiIdentity(item) === poiIdentity(choice.place as TravelPlace));
      const place = existing ?? addOptional(choice.place, PLACE_KEY_PREFIX.guide + entry.city + ':' + poiIdentity(choice.place), suggestion.topic,
        clampVisitMinutes(suggestion.dwellMinutes), '攻略推荐：' + suggestion.reason, true);
      if (place === null) continue;
      if (existing !== undefined) {
        place.topic = suggestion.topic;
        if (!place.dwellFromUser) place.dwellMinutes = clampVisitMinutes(suggestion.dwellMinutes);
        place.basis = '攻略推荐：' + suggestion.reason;
        place.recommended = true;
      }
      if (suggestion.preferredPeriod !== undefined && suggestion.preferredPeriod !== 'any') {
        place.preferredPeriod = suggestion.preferredPeriod;
      }
      if (suggestion.indoor !== undefined && place.indoor === undefined) {
        place.indoor = suggestion.indoor;
        place.indoorFromGuide = true;
      }
      if (!place.dwellFromUser && suggestion.minimumDwellMinutes !== undefined) {
        place.minimumDwellMinutes = Math.min(place.dwellMinutes, clampVisitMinutes(suggestion.minimumDwellMinutes));
      }
      place.representativeness = suggestion.representativeness;
    }
    if (notFound > 0) notes.push('有 ' + notFound.toString() + ' 个攻略推荐的地点在' + entry.city + '没有查到或评分偏低，这次没有安排');
  }
  if (places.length === 0 && waitingFor.length === 0) {
    // 一个地点都安排不了时如实说明原因，而不是生成一份只有用餐时间的攻略。
    if (failures.length > 0) throw new Error(failures[0]);
    throw new Error('地图暂未返回可安排的地点，请稍后重试');
  }
  for (const city of cities) {
    if (places.filter((place: TravelPlace): boolean => place.city === city).length < MIN_OPTIONAL_PER_CITY) {
      notes.push(city + '扩大同城搜索后可核实的景点仍较少，空档可自由安排');
    }
  }
  return { places: places, waitingFor: waitingFor };
}

async function collectWeather(brief: PlanningBrief, checkpoint: TravelCheckpoint, map: TravelMapPort,
  signal: TravelTaskSignal): Promise<void> {
  for (let i = 0; i < brief.cities.length; i++) {
    const city = brief.cities[i].city;
    if (checkpoint.weather.some((day: TravelWeatherDay): boolean => day.city === city)) continue;
    signal.throwIfCancelled();
    try {
      const forecast = await map.forecast(city);
      for (let i = 0; i < forecast.length; i++) checkpoint.weather.push(forecast[i]);
    } catch (error) {
      signal.throwIfCancelled();
    }
  }
}

/** 分批预取路线：必去点之间，以及它们到排名靠前的可选点；其余路段在排程时按保守时间粗估。 */
function routeLookup(checkpoint: TravelCheckpoint, conservative = false):
  (from: TravelPlace, to: TravelPlace, mode: string) => TravelRouteEstimate {
  return (from: TravelPlace, to: TravelPlace, mode: string): TravelRouteEstimate => {
    const cached = checkpoint.routes[travelRouteCacheKey(from, to, mode)];
    if (cached !== undefined) return cached;
    const meters = travelStraightMeters(from.latitude, from.longitude, to.latitude, to.longitude);
    const estimate = roughRouteMinutes(meters, mode);
    return { minutes: conservative ? Math.max(estimate, roughRouteMinutes(meters, 'walk')) : estimate,
      meters: meters, exact: false };
  };
}

async function cacheEndpointRoute(from: TravelPlace, to: TravelPlace, mode: string, checkpoint: TravelCheckpoint,
  map: TravelMapPort, signal: TravelTaskSignal): Promise<void> {
  const key = travelRouteCacheKey(from, to, mode);
  if (checkpoint.routes[key] !== undefined) return;
  signal.throwIfCancelled();
  try {
    const estimate = await map.route(from, to, mode);
    if (estimate !== null) checkpoint.routes[key] = estimate;
  } catch (error) {
    if (signal.cancelled) throw error as Error;
  }
  signal.throwIfCancelled();
}

interface TravelLodgingDay {
  start?: TravelPlace;
  end?: TravelPlace;
}

interface TravelEndpoints {
  lodging: Map<string, TravelLodgingDay>;
  arrival?: TravelPlace;
  departure?: TravelPlace;
}

async function resolveEndpoints(brief: PlanningBrief, checkpoint: TravelCheckpoint, map: TravelMapPort,
  signal: TravelTaskSignal, notes: string[]): Promise<TravelEndpoints> {
  const lodging = new Map<string, TravelLodgingDay>();
  const endpoints: TravelEndpoints = { lodging: lodging };
  const find = async (city: string, name: string, address: string): Promise<TravelPlace | undefined> => {
    try {
      const results = await cachedSearch(city, name, checkpoint, map, signal);
      const hasAddress = (place: TravelPlace): boolean =>
        place.address.length > 0 && (place.address.includes(address) || address.includes(place.address));
      const matches = results.filter((place: TravelPlace): boolean =>
        (place.name.includes(name) || (name === address && hasAddress(place))) &&
        Number.isFinite(place.latitude) && Number.isFinite(place.longitude));
      const scoped = address ? matches.filter(hasAddress) : matches;
      if (scoped.length === 1) return scoped[0];
      const exact = scoped.filter((place: TravelPlace): boolean => place.name === name);
      if (!address && exact.length === 1) return exact[0];
    } catch (error) {
      if (signal.cancelled) throw error as Error;
    }
    notes.push('「' + name + '」的具体位置待确认，相关接驳时间暂定');
    return undefined;
  };
  const station = async (item: BriefJourneyTime | undefined, city: string): Promise<TravelPlace | undefined> => {
    if (item?.station) return find(city, item.station, '');
    if (item !== undefined && item.mode !== 'drive') notes.push(item.clock + ' 对应的车站或机场待确认，接驳时间暂定');
    return undefined;
  };
  endpoints.arrival = await station(brief.arrival, brief.cities[0]?.city ?? '');
  endpoints.departure = await station(brief.departure, brief.cities[brief.cities.length - 1]?.city ?? '');
  if (brief.arrival === undefined) notes.push('首日抵达时刻待确认，活动时段暂定');
  if (brief.departure === undefined) notes.push('末日返程时刻待确认，活动时段暂定');
  const hotels = new Map<BriefHotel, TravelPlace>();
  const staysInTrip: BriefHotel[] = [];
  for (const hotel of brief.hotels ?? []) {
    const city = hotel.city || (brief.cities.length === 1 ? brief.cities[0].city : '');
    const segment = brief.cities.find((item: BriefCitySegment): boolean =>
      item.city.replace(/市$/, '') === city.replace(/市$/, '') &&
      (!hotel.checkOut || item.startDate <= hotel.checkOut) && (!hotel.checkIn || item.endDate >= hotel.checkIn));
    if (segment === undefined) {
      notes.push('「' + hotel.name + '」的住宿城市或日期与行程未匹配，路线起点待确认');
      continue;
    }
    const stay: BriefHotel = { ...hotel, city: segment.city, checkIn: hotel.checkIn || segment.startDate,
      checkOut: hotel.checkOut || segment.endDate };
    staysInTrip.push(stay);
    const place = await find(stay.city, stay.name, stay.address ?? '');
    if (place !== undefined) hotels.set(stay, place);
  }
  const total = briefDayCount(brief.startDate, brief.endDate);
  for (let index = 1; index <= total; index++) {
    const date = briefDateOfDay(brief, index);
    const city = brief.cities.find((item: BriefCitySegment): boolean => item.startDate <= date && date <= item.endDate)?.city;
    const stays = staysInTrip.filter((hotel: BriefHotel): boolean => hotel.city === city &&
      hotel.checkIn <= date && date <= hotel.checkOut);
    const previous = stays.filter((hotel: BriefHotel): boolean => hotel.checkIn < date);
    const tonight = stays.filter((hotel: BriefHotel): boolean => date < hotel.checkOut);
    if (previous.length > 1 || tonight.length > 1) {
      notes.push(date + ' 有重叠的酒店订单，请确认当天的住宿地点');
      continue;
    }
    const start = previous[0] ?? tonight[0] ?? stays[0];
    const end = tonight[0] ?? previous[0] ?? stays[0];
    lodging.set(date, {
      start: start === undefined || (date === brief.startDate && brief.arrival?.direct) ? undefined : hotels.get(start),
      end: end === undefined || (date === brief.endDate && brief.departure?.direct) ? undefined : hotels.get(end)
    });
  }
  return endpoints;
}

function departureBuffer(journey: BriefJourneyTime): number {
  return Math.max(journey.bufferMinutes ?? 0,
    journey.mode === 'flight' ? FLIGHT_DEPARTURE_BUFFER_MINUTES : TRAIN_DEPARTURE_BUFFER_MINUTES);
}

function arrivalReady(brief: PlanningBrief, endpoints: TravelEndpoints | undefined, lookup: TravelRouteLookup): number {
  const arrival = brief.arrival;
  if (!arrival) return 0;
  const hotel = endpoints?.lodging.get(brief.startDate)?.start;
  const access = !hotel || !endpoints?.arrival || arrival.mode === 'drive' ? 0 :
    travelMinutes(lookup, endpoints.arrival, hotel, brief.transport).minutes;
  return clockMinutes(arrival.clock) + Math.max(arrival.mode === 'drive' ? 0 : ARRIVAL_EXIT_MINUTES,
    arrival.bufferMinutes ?? 0) + access + (arrival.luggageMinutes ?? 0);
}

export function buildScheduleInput(brief: PlanningBrief, places: TravelPlace[], checkpoint: TravelCheckpoint,
  onlyDates?: string[], endpoints?: TravelEndpoints): ScheduleInput {
  const days: TravelDayWindow[] = [];
  const total = briefDayCount(brief.startDate, brief.endDate);
  const wanted = new Set<string>(onlyDates ?? []);
  for (let day = 1; day <= total; day++) {
    const date = briefDateOfDay(brief, day);
    if (wanted.size > 0 && !wanted.has(date)) continue;
    const segment = brief.cities.find((item: BriefCitySegment): boolean => date >= item.startDate && date <= item.endDate);
    if (segment === undefined) continue;
    const window = brief.dayWindows.find((item: BriefDayWindow): boolean => item.dayIndex === day);
    let startTime = window?.startTime ?? brief.window.startTime;
    let endTime = window?.endTime ?? brief.window.endTime;
    if (date === brief.startDate && brief.arrival !== undefined && brief.arrival.clock > startTime) {
      startTime = brief.arrival.clock;
    }
    if (date === brief.endDate && brief.departure !== undefined && brief.departure.clock < endTime) {
      endTime = brief.departure.clock;
    }
    const lodging = endpoints?.lodging.get(date);
    const lookup = routeLookup(checkpoint);
    const ready = arrivalReady(brief, endpoints, lookup);
    if (day === 1 || (day === 2 && ready >= NIGHT_ARRIVAL_MINUTES)) {
      const earliest = day === 1 ? ready : ready + OVERNIGHT_REST_MINUTES - 1440;
      startTime = minutesClock(Math.max(clockMinutes(startTime), Math.min(LAST_MINUTE_OF_DAY, earliest)));
    }
    if (date === brief.endDate && brief.departure !== undefined && brief.departure.mode !== 'drive') {
      const access = lodging?.end === undefined || endpoints?.departure === undefined ? 0 :
        travelMinutes(lookup, lodging.end, endpoints.departure, brief.transport).minutes;
      const buffer = departureBuffer(brief.departure) + (brief.departure.luggageMinutes ?? 0);
      endTime = minutesClock(Math.max(0, Math.min(clockMinutes(endTime), clockMinutes(brief.departure.clock) - buffer - access)));
    }
    days.push({ date: date, city: segment.city, startTime: startTime, endTime: endTime,
      startPlace: lodging?.start ?? (date === brief.startDate ? endpoints?.arrival : undefined),
      endPlace: lodging?.end ?? (date === brief.endDate ? endpoints?.departure : undefined) });
  }
  const transfers: TravelTransferBlock[] = [];
  for (let i = 1; i < brief.cities.length; i++) {
    const from = brief.cities[i - 1];
    const to = brief.cities[i];
    if (from.city === to.city) continue;
    const date = to.startDate;
    const transfer = brief.transfers.find((item): boolean => item.fromCity === from.city && item.toCity === to.city &&
      briefDateOfDay(brief, item.dayIndex) === date);
    const block: TravelTransferBlock = { date: date, fromCity: from.city, toCity: to.city, mode: transfer?.mode ?? '' };
    if (transfer !== undefined && transfer.startTime !== undefined) block.startTime = transfer.startTime;
    if (transfer !== undefined && transfer.durationMinutes !== undefined) block.durationMinutes = transfer.durationMinutes;
    transfers.push(block);
  }
  // 修订时，固定在其他日期的必去点已经沿用原安排，不再参与重算。
  const scopedPlaces = places.filter((place: TravelPlace): boolean => place.fixedDate === undefined ||
    wanted.size === 0 || wanted.has(place.fixedDate));
  const badWeatherDates: string[] = [];
  for (let i = 0; i < days.length; i++) {
    if (isBadWeatherDay(weatherOf(checkpoint, days[i].date, days[i].city))) badWeatherDates.push(days[i].date);
  }
  return { days: days, places: scopedPlaces, transfers: transfers, route: routeLookup(checkpoint), transport: brief.transport,
    dailyWalkLimitMeters: brief.dailyWalkLimitMeters, restWindow: brief.restWindow,
    preferLessWalking: /少走|少步行|行动不便|腿脚|轮椅/.test([brief.companions].concat(brief.interests, brief.avoid).join(' ')),
    pace: brief.pace, interests: brief.interests, avoid: brief.avoid, budgetCny: brief.budgetCny, badWeatherDates: badWeatherDates };
}

function weatherOf(checkpoint: TravelCheckpoint, date: string, city: string): TravelWeatherDay | undefined {
  return checkpoint.weather.find((item: TravelWeatherDay): boolean => item.date === date && item.city === city);
}

function weatherText(checkpoint: TravelCheckpoint, date: string, city: string): string {
  const day = weatherOf(checkpoint, date, city);
  return day?.text ?? '';
}

/** 当天白天或夜间有雨、雪、雾等坏天气。 */
export function isBadWeatherDay(day: TravelWeatherDay | undefined): boolean {
  if (day === undefined) return false;
  return BAD_WEATHER_KEYWORDS.some((keyword: string): boolean => (day.dayWeather ?? '').indexOf(keyword) >= 0 ||
    (day.nightWeather ?? '').indexOf(keyword) >= 0);
}

/** 根据当天的天气和温度给出出行提示；没有预报时提醒出发前再看。 */
export function weatherAdvice(day: TravelWeatherDay | undefined): string {
  if (day === undefined || (!day.dayWeather && !day.nightWeather && day.dayTemp === undefined && day.nightTemp === undefined)) {
    return '';
  }
  const tips: string[] = [];
  if (isBadWeatherDay(day)) {
    const weather = /雨|雪|雷|冰雹/.test(day.dayWeather ?? '') ? day.dayWeather : day.nightWeather;
    tips.push('当天有' + (weather ?? '') + '，出门带伞，室外的地点可以和室内的展馆调换');
  }
  if (day.dayTemp !== undefined && day.dayTemp >= HIGH_TEMPERATURE_C) {
    tips.push('最高 ' + day.dayTemp.toString() + '℃，注意防晒和补水，正午多安排室内');
  }
  if (day.nightTemp !== undefined && day.nightTemp <= LOW_TEMPERATURE_C) {
    tips.push('最低 ' + day.nightTemp.toString() + '℃，注意保暖');
  }
  if (day.dayTemp !== undefined && day.nightTemp !== undefined && day.dayTemp - day.nightTemp >= LARGE_DIURNAL_RANGE_C) {
    tips.push('昼夜温差 ' + (day.dayTemp - day.nightTemp).toString() + '℃，早晚加一件外套');
  }
  return tips.join('；');
}

/** 当天的交通说明：有跨城交通时写明区间与时间，否则写市内交通方式。 */
function dayTransportText(date: string, scheduleInput: ScheduleInput, last?: TravelPlace, hotel?: TravelPlace): string {
  const transfer = scheduleInput.transfers.find((item: TravelTransferBlock): boolean => item.date === date);
  if (transfer !== undefined) {
    return transfer.fromCity + ' → ' + transfer.toCity + (transfer.startTime === undefined ? '（待确认车次）' : ' ' + transfer.startTime);
  }
  const day = scheduleInput.days.find((item: TravelDayWindow): boolean => item.date === date);
  const label = TRAVEL_TRANSPORT_LABELS[scheduleInput.transport] ?? TRAVEL_TRANSPORT_LABELS.mixed;
  if (day?.startPlace === undefined && day?.endPlace === undefined) return label;
  const homeward = last !== undefined && hotel !== undefined && last.key !== hotel.key ?
    travelMinutes(scheduleInput.route, last, hotel, scheduleInput.transport) : undefined;
  return label + (day.startPlace === undefined ? '' : ' · 从' + day.startPlace.name + '出发') +
    (day.endPlace === undefined ? '' : ' · ' + day.endTime + '前到达' + day.endPlace.name) +
    (homeward === undefined ? '' : '\n最后一站 → ' + hotel?.name + ' · ' +
      (homeward.exact ? '约 ' : '粗估 ') + homeward.minutes + ' 分钟（含缓冲）');
}

function journeyTerminal(journey: BriefJourneyTime, resolved: TravelPlace | undefined): string {
  if (resolved !== undefined) return resolved.name;
  if (journey.station) return journey.station + '（位置待确认）';
  return journey.mode === 'flight' ? '机场待确认' : journey.mode === 'train' ? '车站待确认' : '机场或车站待确认';
}

function arrivalNote(journey: BriefJourneyTime, day: TravelDayWindow, station: TravelPlace | undefined,
  hotel: TravelPlace | undefined, lookup: TravelRouteLookup, mode: string, first: TravelPlace | undefined): string {
  if (journey.mode === 'drive') return journey.clock + ' 自驾抵达，活动从 ' + day.startTime + ' 后开始。';
  const exit = journey.mode === 'flight' ? '出机场' : journey.mode === 'train' ? '离站' : '离站或出机场';
  const start = journey.clock + ' 抵达' + journeyTerminal(journey, station) + '，预留 ' +
    Math.max(ARRIVAL_EXIT_MINUTES, journey.bufferMinutes ?? 0) + ' 分钟' + exit + '。' +
    (journey.luggageMinutes ? '酒店寄存行李预留 ' + journey.luggageMinutes + ' 分钟。' : '');
  if (journey.direct) return start + ' 直接前往' + (first?.name ?? '下一站') + '。';
  if (hotel !== undefined && station !== undefined) {
    const route = travelMinutes(lookup, station, hotel, mode);
    return start + ' 随后前往' + hotel.name + '，接驳' + (route.exact ? '约 ' : '粗估 ') + route.minutes +
      ' 分钟（含缓冲）。' + (day.startTime < day.endTime ? '活动从 ' + day.startTime + ' 后开始。' : '');
  }
  if (hotel !== undefined) return start + ' 随后前往' + hotel.name + '，接驳耗时待确认。';
  return start + ' 酒店待确认。' +
    (first === undefined ? '接驳目的地待定。' : '如直接前往' + first.name + '，请' +
      (station === undefined ? '确认交通时间后再出发。' : '参考当天第一段交通安排。'));
}

function departureNote(journey: BriefJourneyTime, day: TravelDayWindow, station: TravelPlace | undefined,
  hotel: TravelPlace | undefined, lookup: TravelRouteLookup, mode: string,
  last: TravelPlace | undefined, hasAfternoonVisit: boolean, mealAtHotel?: string): string {
  if (journey.mode === 'drive') return journey.clock + ' 自驾返程，活动最晚安排到 ' + day.endTime + '。';
  const flight = journey.mode === 'flight';
  const buffer = departureBuffer(journey);
  const terminalMinutes = clockMinutes(journey.clock) - buffer;
  const terminal = journeyTerminal(journey, station);
  const reason = flight ? '值机和安检' : journey.mode === 'train' ? '进站和候车' : '进站或候车';
  const prefix = journey.clock + (flight ? ' 航班起飞' : journey.mode === 'train' ? ' 列车发车' : ' 返程') +
    '，预留 ' + buffer + ' 分钟' + reason + '。';
  const afternoon = !hasAfternoonVisit && day.endTime <= '14:30' ? ' 下午留给返程接驳和候乘。' : '';
  if (terminalMinutes < 0) {
    return prefix + ' 需在前一晚 ' + minutesClock(terminalMinutes + 24 * 60) + ' 前到达' +
      (station === undefined ? '出发站点（' + terminal + '）' : terminal) + '，请提前确认夜间接驳。';
  }
  const terminalTime = minutesClock(terminalMinutes);
  if (station === undefined) {
    return prefix + ' 按 ' + terminalTime + ' 前到达预留时间（' + terminal + '），' +
      '活动暂排至 ' + day.endTime + ' 前，接驳起点和出发时间待确认。' + afternoon;
  }
  if (journey.luggageMinutes && !hotel) return prefix + ' 取行李需 ' + journey.luggageMinutes +
    ' 分钟，酒店地址待确认，暂无法推算出发时间。';
  const from = hotel ?? last;
  if (from === undefined) {
    return prefix + ' 请在 ' + terminalTime + ' 前到达' + terminal + '，接驳起点和出发时间待确认。' + afternoon;
  }
  const route = travelMinutes(lookup, from, station, mode);
  const leaveMinutes = terminalMinutes - route.minutes;
  const leave = leaveMinutes < 0 ? '前一晚 ' + minutesClock(leaveMinutes + 24 * 60) : minutesClock(leaveMinutes);
  const home = hotel && last ? travelMinutes(lookup, last, hotel, mode) : undefined;
  const end = Math.min(clockMinutes(day.endTime), leaveMinutes - (journey.luggageMinutes ?? 0)) - (home?.minutes ?? 0);
  const cutoff = home && last && end >= 0 ? (home.exact && route.exact ? ' 最晚 ' : ' 暂估 ') +
    minutesClock(end) + ' 离开' + last.name + '，' + home.minutes + ' 分钟回酒店。' : '';
  const meal = mealAtHotel && home ? ' 如按计划用餐，请在 ' + minutesClock(clockMinutes(mealAtHotel) - home.minutes) +
    ' 前离开末站。' : '';
  return prefix + cutoff + meal + (journey.luggageMinutes ? ' 取行李预留 ' + journey.luggageMinutes + ' 分钟。' : '') +
    (route.exact ? ' 最晚 ' : ' 暂估 ') + leave + ' 从' + from.name + '出发，接驳' + (route.exact ? '约 ' : '粗估 ') + route.minutes +
    ' 分钟（含缓冲），在 ' + terminalTime + ' 前到达' + terminal + '。' + afternoon;
}

/** 排程结果转成攻略步骤：时间带城市时区，路段与费用保留估算状态；逐日列表覆盖行程里的每一天。 */
export function buildPlanSteps(result: ScheduleResult, brief: PlanningBrief, scheduleInput: ScheduleInput, places: TravelPlace[],
  checkpoint: TravelCheckpoint, endpoints?: TravelEndpoints): { steps: TripStepInput[]; days: TripPlanDay[] } {
  const steps: TripStepInput[] = [];
  const days: TripPlanDay[] = [];
  const sorted = result.steps.slice().sort((a: ScheduledStep, b: ScheduledStep): number => a.date.localeCompare(b.date) ||
    a.startTime.localeCompare(b.startTime));
  for (let i = 0; i < sorted.length; i++) {
    const step = sorted[i];
    const place = places.find((item: TravelPlace): boolean => item.key === step.placeKey);
    const segment = brief.cities.find((item: BriefCitySegment): boolean => step.date >= item.startDate && step.date <= item.endDate);
    const title = step.kind === 'meal' && step.placeKey.length === 0 ? step.title + ' · 餐厅待定' : step.title;
    const input: TripStepInput = { id: step.id, kind: step.kind, city: segment?.city ?? '', date: step.date, title: title,
      durationMinutes: step.dwellMinutes, required: step.required, basis: step.basis,
      estimateState: step.routeMinutes > 0 && !step.routeExact ? 'rough' : 'map', costState: 'pending' };
    const timeZone = segment?.timeZone ?? BRIEF_DEFAULT_TIME_ZONE;
    if (step.startTime.length > 0) {
      input.startsAt = tripLocalTime(step.date, step.startTime, timeZone);
      input.endsAt = tripLocalTime(step.date, step.endTime, timeZone);
    }
    if (place !== undefined) {
      input.poiId = place.poiId;
      if (step.kind !== 'meal') {
        input.bookingState = place.bookingState ?? 'unknown';
        input.factSource = '停留时长按' + (place.dwellFromUser ? '用户指定' : place.recommended ? '攻略估计' : '默认估计') +
          (place.indoor === undefined ? '' : '，室内外按' + (place.indoorFromGuide ? '攻略判断' : '地图类别判断')) +
          (place.openHours === undefined ? '' : '，开放时间来自地图') +
          (place.bookingFromUser ? '，预约由用户说明' : place.bookingState === 'required' ? '，预约要求来自地图' : '');
      }
      input.address = place.address;
      input.latitude = place.latitude;
      input.longitude = place.longitude;
      input.topic = place.topic;
      input.indoor = place.indoor;
      if (place.rating !== undefined) input.rating = place.rating;
      // 高德给出的人均消费或门票按估算费用记入已知小计；没有给出时留作待核验。
      if (place.costCny !== undefined) {
        input.estimatedCny = place.costCny;
        input.costState = 'rough';
      } else if (place.estimatedCny !== undefined) {
        input.estimatedCny = place.estimatedCny;
        input.costState = place.costState ?? 'pending';
      }
      if (place.openHours !== undefined || (place.openTimeText ?? '').length > 0) {
        const hours = parseOpenHours(place.openTimeText ?? '', step.date) ?? place.openHours;
        input.openingNote = openHoursText(hours, place.openTimeText ?? '');
        if (hours) {
          input.opensAt = tripLocalTime(step.date, hours.open, timeZone);
          input.closesAt = tripLocalTime(step.date, hours.close, timeZone);
          if (hours.lastEntry) input.lastEntryAt = tripLocalTime(step.date, hours.lastEntry, timeZone);
        }
      } else if (step.kind === 'visit') {
        input.openingNote = '开放时间待核实，请在出发前确认';
      }
    }
    if (step.routeMinutes > 0) {
      const route: TripStepRoute = { mode: step.routeMode ?? brief.transport, minutes: step.routeMinutes, meters: step.routeMeters,
        exact: step.routeExact, fromName: step.routeFromName, options: step.routeOptions };
      if (step.routeCostCny !== undefined) route.costCny = step.routeCostCny;
      input.route = route;
    }
    if (step.kind === 'rest') {
      input.costState = 'map';
      input.estimatedCny = 0;
    }
    steps.push(input);
  }
  for (let d = 0; d < scheduleInput.days.length; d++) {
    const day = scheduleInput.days[d];
    const date = day.date;
    const daySteps = steps.filter((step: TripStepInput): boolean => step.date === date);
    const located = sorted.filter((step: ScheduledStep): boolean => step.date === date && step.placeKey.length > 0);
    const last = located[located.length - 1];
    const lastPlace = places.find((place: TravelPlace): boolean => place.key === last?.placeKey);
    const lodging = endpoints?.lodging.get(date);
    const segment = brief.cities.find((item: BriefCitySegment): boolean => date >= item.startDate && date <= item.endDate);
    let cost = 0;
    let pending = 0;
    for (let i = 0; i < daySteps.length; i++) {
      if (daySteps[i].costState === 'pending' || daySteps[i].estimatedCny === undefined) pending++;
      else cost += daySteps[i].estimatedCny ?? 0;
      cost += daySteps[i].route?.costCny ?? 0;
    }
    const advice = weatherAdvice(weatherOf(checkpoint, date, segment?.city ?? ''));
    const dayView: TripPlanDay = { date: date, city: segment?.city ?? '', weather: weatherText(checkpoint, date, segment?.city ?? ''),
      transport: dayTransportText(date, scheduleInput, lastPlace, lodging?.end), costCny: Math.round(cost), pendingCosts: pending };
    if (located.some((step: ScheduledStep): boolean => /山(?:景区|风景区)?$|峡谷|登山/.test(step.title))) {
      dayView.transport += ' · 山路通行及接驳待核实';
    }
    if (scheduleInput.transport === 'drive') dayView.transport += ' · 停车位置及耗时待核实';
    if (located.length > 1) {
      const walking = dailyWalking(located, scheduleInput);
      dayView.transport += walking.partial && walking.meters === 0 ? ' · 景点间步行距离无法核实' :
        ' · 已知步行 ' + walking.meters + ' 米（不含景区内' +
        (walking.partial ? '，部分路段无法核实' : '') + '）';
    }
    if (scheduleInput.transport === 'public' || located.some((step: ScheduledStep): boolean =>
      step.routeMode === 'bus' || step.routeMode === 'metro')) dayView.transport += ' · 公交地铁末班待核实';
    if (advice.length > 0) dayView.advice = advice;
    if (day.startTime >= day.endTime) {
      dayView.transportOnly = true;
      dayView.transport = '纯交通日 · 无游览时段，请核对接驳是否来得及';
    }
    if (date === brief.startDate && brief.arrival !== undefined) {
      const first = located[0];
      dayView.arrivalNote = arrivalNote(brief.arrival, day, endpoints?.arrival, lodging?.start,
        scheduleInput.route, scheduleInput.transport, places.find((place: TravelPlace): boolean => place.key === first?.placeKey));
      const ready = arrivalReady(brief, endpoints, scheduleInput.route);
      if (ready >= NIGHT_ARRIVAL_MINUTES) {
        dayView.arrivalNote += (ready >= 1440 ? ' 预计次日 ' + minutesClock(ready % 1440) + ' 后完成接驳。' : '') +
          ' 请核对末班车和酒店夜间入住时间。';
      }
    }
    if (date === brief.endDate && brief.departure !== undefined) {
      const afternoonVisit = located.some((step: ScheduledStep): boolean => step.kind !== 'meal' && step.endTime > '12:00');
      dayView.departureNote = departureNote(brief.departure, day, endpoints?.departure, lodging?.end,
        scheduleInput.route, scheduleInput.transport, lastPlace, afternoonVisit,
        sorted.find(s => s.date === date && s.kind === 'meal' && s.title.includes('（抵达'))?.startTime);
    }
    days.push(dayView);
  }
  return { steps: steps, days: days };
}

/** 一周的叫法，下标是星期几（0 为周日）。 */
const WEEKDAY_NAMES: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
/** 餐厅在攻略里占用的时长（分钟），与用餐时间块一致。 */

function distanceFrom(anchor: TravelPlace, place: TravelPlace): number {
  return travelStraightMeters(anchor.latitude, anchor.longitude, place.latitude, place.longitude);
}

/**
 * 餐厅候选的排序：评分高的在前，评分相同取离用餐前所在地点更近的。
 * 评分不合格的餐厅不采用；附近完全没有评分合格的餐厅时，才考虑没有评分的。
 */
function rankRestaurants(results: TravelPlace[], anchor: TravelPlace, avoid: string[], exclude: Set<string>): TravelPlace[] {
  const usable = results.filter((place: TravelPlace): boolean => place.name.trim().length > 0 &&
    !isPlaceAvoided(place, avoid) && !exclude.has(poiIdentity(place)) && isVisitable(place) &&
    !/茶饮|奶茶|饮品|咖啡|甜品|冷饮|烘焙|茶馆|茶艺|糕点|茶颜悦色|喜茶|奈雪|瑞幸|星巴克|蜜雪冰城/.test(place.name + ' ' + (place.category ?? '')) &&
    Number.isFinite(place.latitude) && Number.isFinite(place.longitude));
  const rated = usable.filter((place: TravelPlace): boolean => (place.rating ?? 0) >= MIN_RESTAURANT_RATING);
  const pool = rated.length > 0 ? rated : usable.filter((place: TravelPlace): boolean => place.rating === undefined);
  return pool.sort((a: TravelPlace, b: TravelPlace): number => (b.rating ?? 0) - (a.rating ?? 0) ||
    distanceFrom(anchor, a) - distanceFrom(anchor, b) || a.name.localeCompare(b.name)).slice(0, RESTAURANT_CANDIDATE_COUNT);
}

/** 以用餐前所在的地点为中心找附近的餐厅；较近的范围内没有合适的，再把范围放宽一次。 */
async function searchRestaurantsNear(map: TravelMapPort, signal: TravelTaskSignal, anchor: TravelPlace, brief: PlanningBrief,
  exclude: Set<string>): Promise<TravelPlace[]> {
  const radii: number[] = [MEAL_SEARCH_RADIUS_METERS, MEAL_WIDE_SEARCH_RADIUS_METERS];
  for (let i = 0; i < radii.length; i++) {
    signal.throwIfCancelled();
    let results: TravelPlace[] = [];
    try {
      results = await map.searchRestaurants(anchor.latitude, anchor.longitude, radii[i]);
    } catch (error) {
      if (signal.cancelled) throw error as Error;
      return [];
    }
    const ranked = rankRestaurants(results, anchor, brief.avoid, exclude);
    if (ranked.length > 0) return ranked;
  }
  return [];
}

function restaurantOption(place: TravelPlace): TravelGuideRestaurantOption {
  const option: TravelGuideRestaurantOption = { name: place.name, rating: place.rating ?? 0, address: place.address };
  if (place.costCny !== undefined) option.costCny = place.costCny;
  return option;
}

/** 按评分挑选一家餐厅，尽量不与这一天已经选过的重复。 */
/** 把选中的餐厅挂到用餐这一步上，并作为攻略里的一个地点返回。 */
function attachRestaurant(meal: ScheduledStep, restaurant: TravelPlace, byGuide: boolean): TravelPlace {
  const basis = byGuide ? '按你的偏好挑选的附近餐厅' : '用餐地点附近评分较高的餐厅';
  const key = PLACE_KEY_PREFIX.meal + meal.id + ':' + poiIdentity(restaurant);
  meal.title = meal.title + ' · ' + restaurant.name;
  meal.placeKey = key;
  meal.basis = basis;
  meal.estimatedCny = restaurant.costCny ?? 0;
  meal.costState = restaurant.costCny !== undefined ? 'rough' : 'pending';
  return clonePlace(restaurant, key, 'optional', '', meal.dwellMinutes, basis);
}

/** 一顿饭的安排：对应的用餐步骤、用餐前所在的地点和附近找到的餐厅候选。 */
interface MealPlan {
  meal: ScheduledStep;
  anchor?: TravelPlace;
  next?: TravelPlace;
  candidates: TravelPlace[];
}

/**
 * 从餐前、餐后的路线锚点找餐厅，按两段通勤核验并控制绕路。
 * 攻略参考给出的偏好在通勤耗时接近时参与排序。
 */
async function arrangeMeals(steps: ScheduledStep[], places: TravelPlace[], brief: PlanningBrief, map: TravelMapPort,
  guide: TravelGuidePort | undefined, signal: TravelTaskSignal, notes: string[], scheduleInput: ScheduleInput,
  checkpoint: TravelCheckpoint): Promise<TravelPlace[]> {
  const restaurants: TravelPlace[] = [];
  const dates: string[] = [];
  for (let i = 0; i < steps.length; i++) {
    if (steps[i].kind === 'meal' && dates.indexOf(steps[i].date) < 0) dates.push(steps[i].date);
  }
  dates.sort();
  for (let d = 0; d < dates.length; d++) {
    const date = dates[d];
    const daySteps = steps.filter((step: ScheduledStep): boolean => step.date === date)
      .sort((a: ScheduledStep, b: ScheduledStep): number => a.startTime.localeCompare(b.startTime));
    const dayWindow = scheduleInput.days.find((day: TravelDayWindow): boolean => day.date === date);
    const plans: MealPlan[] = [];
    for (let m = 0; m < SCHEDULE_MEAL_TITLES.length; m++) {
      const mealTitle = SCHEDULE_MEAL_TITLES[m];
      const meal = daySteps.find((step: ScheduledStep): boolean => step.kind === 'meal' && !step.fixed && step.title === mealTitle);
      if (meal === undefined) continue;
      // 用餐前所在的最后一个地点：午餐取上午最后一个，晚餐取下午最后一个。
      let anchor: TravelPlace | undefined = undefined;
      for (let s = 0; s < daySteps.length; s++) {
        const step = daySteps[s];
        if (step.placeKey.length === 0 || step.kind === 'meal' || step.startTime >= meal.startTime) continue;
        const place = places.find((item: TravelPlace): boolean => item.key === step.placeKey);
        if (place !== undefined && Number.isFinite(place.latitude)) anchor = place;
      }
      const next = daySteps.find((step: ScheduledStep): boolean => step.kind !== 'meal' &&
        step.placeKey.length > 0 && step.startTime >= meal.endTime);
      const nextPlace = places.find((item: TravelPlace): boolean => item.key === next?.placeKey) ?? dayWindow?.endPlace;
      plans.push({ meal: meal, anchor: anchor ?? dayWindow?.startPlace ?? nextPlace, next: nextPlace, candidates: [] });
    }
    const chosenNames = new Set<string>();
    const chosenIdentities = new Set<string>();
    for (let p = 0; p < plans.length; p++) {
      const plan = plans[p];
      if (plan.anchor === undefined) continue;
      plan.candidates = await searchRestaurantsNear(map, signal, plan.anchor, brief, chosenIdentities);
      if (plan.next !== undefined && distanceFrom(plan.anchor, plan.next) > MEAL_SEARCH_RADIUS_METERS) {
        const nearNext = await searchRestaurantsNear(map, signal, plan.next, brief, chosenIdentities);
        for (const place of nearNext) {
          if (!plan.candidates.some((candidate: TravelPlace): boolean => poiIdentity(candidate) === poiIdentity(place))) {
            plan.candidates.push(place);
          }
        }
      }
      if (plan.candidates.length === 0) {
        notes.push(date + ' 的' + plan.meal.title + '附近没有查到评分合格的餐厅，保留用餐时间但不指定餐厅');
      }
    }
    if (!plans.some((plan: MealPlan): boolean => plan.candidates.length > 0)) continue;
    const picks: (TravelPlace | null)[] = plans.map((): null => null);
    if (guide !== undefined && guide.pickMeals !== undefined && plans.length > 0) {
      try {
        const pick = await guide.pickMeals({ city: plans[0].meal.city,
          weekday: WEEKDAY_NAMES[Math.max(0, weekdayOfDate(date))] ?? '', interests: brief.interests, avoid: brief.avoid,
          lunch: (plans.find((plan: MealPlan): boolean => plan.meal.title === SCHEDULE_MEAL_TITLES[0])?.candidates ?? []).map(restaurantOption),
          dinner: (plans.find((plan: MealPlan): boolean => plan.meal.title === SCHEDULE_MEAL_TITLES[1])?.candidates ?? []).map(restaurantOption) });
        signal.throwIfCancelled();
        for (let p = 0; p < plans.length; p++) {
          const name = plans[p].meal.title === SCHEDULE_MEAL_TITLES[0] ? pick.lunch : pick.dinner;
          if (name === undefined) continue;
          const match = plans[p].candidates.find((place: TravelPlace): boolean => place.name === name.trim());
          if (match !== undefined) picks[p] = match;
        }
      } catch (error) {
        if (signal.cancelled) throw error as Error;
        notes.push('餐厅推荐暂时不可用，按路线与餐厅评分安排用餐');
      }
    }
    for (let p = 0; p < plans.length; p++) {
      const meal = plans[p].meal;
      const located = daySteps.filter((step: ScheduledStep): boolean => step !== meal && step.placeKey.length > 0);
      const previousStep = located.filter((step: ScheduledStep): boolean => step.endTime <= meal.startTime).pop();
      const nextStep = located.find((step: ScheduledStep): boolean => step.startTime >= meal.endTime);
      const availablePlaces = places.concat(restaurants);
      const previousPlace = availablePlaces.find((place: TravelPlace): boolean => place.key === previousStep?.placeKey)
        ?? dayWindow?.startPlace;
      const nextPlace = availablePlaces.find((place: TravelPlace): boolean => place.key === nextStep?.placeKey)
        ?? dayWindow?.endPlace;
      const roughMinutes = (candidate: TravelPlace): number =>
        travelMinutes(scheduleInput.route, previousPlace, candidate, brief.transport).minutes +
        (nextPlace === undefined ? 0 : travelMinutes(scheduleInput.route, candidate, nextPlace, brief.transport).minutes);
      const candidates = plans[p].candidates.filter((place: TravelPlace): boolean => !chosenIdentities.has(poiIdentity(place)))
        .sort((a: TravelPlace, b: TravelPlace): number => roughMinutes(a) - roughMinutes(b))
        .slice(0, 3);
      const preferred = picks[p];
      if (preferred !== null && !chosenIdentities.has(poiIdentity(preferred)) && !candidates.includes(preferred)) {
        candidates.push(preferred);
      }
      let best: { trial: ScheduledStep; restaurant: TravelPlace; candidate: TravelPlace; score: number } | undefined;
      for (const candidate of candidates) {
        const trial = { ...meal };
        const byGuide = candidate === preferred && !chosenNames.has(candidate.name);
        const restaurant = attachRestaurant(trial, candidate, byGuide);
        await Promise.all([
          previousPlace === undefined ? Promise.resolve() : cacheEndpointRoute(previousPlace, restaurant, brief.transport, checkpoint, map, signal),
          nextPlace === undefined ? Promise.resolve() : cacheEndpointRoute(restaurant, nextPlace, brief.transport, checkpoint, map, signal)
        ]);
        const inbound = travelMinutes(scheduleInput.route, previousPlace, restaurant, brief.transport).minutes;
        const outbound = nextPlace === undefined ? 0 : travelMinutes(scheduleInput.route, restaurant, nextPlace, brief.transport).minutes;
        const start = Math.max(clockMinutes(meal.startTime), clockMinutes(previousStep?.endTime ?? dayWindow?.startTime ?? meal.startTime) + inbound);
        const end = Math.min(clockMinutes(meal.endTime), clockMinutes(nextStep?.startTime ?? dayWindow?.endTime ?? meal.endTime) - outbound);
        if (end - start < 30) continue;
        trial.startTime = minutesClock(start);
        trial.endTime = minutesClock(end);
        trial.dwellMinutes = end - start;
        restaurant.dwellMinutes = trial.dwellMinutes;
        const trialSteps = steps.map((step: ScheduledStep): ScheduledStep => step === meal ? trial : { ...step });
        const trialInput: ScheduleInput = { ...scheduleInput, places: scheduleInput.places.concat(restaurants, [restaurant]) };
        if (hasHardIssues(validateDayRoutes(trialSteps, trialInput, date)) ||
          hasHardIssues(checkSchedule({ steps: trialSteps, placedKeys: [], droppedKeys: [], issues: [] }, trialInput))) continue;
        const score = inbound + outbound - (byGuide ? 4 : 0) + (chosenNames.has(candidate.name) ? 8 : 0);
        if (best === undefined || score < best.score) best = { trial, restaurant, candidate, score };
      }
      if (best !== undefined) {
        Object.assign(meal, best.trial);
        restaurants.push(best.restaurant);
        chosenNames.add(best.candidate.name);
        chosenIdentities.add(poiIdentity(best.candidate));
      } else if (candidates.length > 0) {
        notes.push(date + ' 的' + meal.title + '保留用餐时间，附近餐厅与行程时间冲突');
      }
    }
  }
  return restaurants;
}

async function verifyScheduledRoutes(steps: ScheduledStep[], input: ScheduleInput, checkpoint: TravelCheckpoint,
  map: TravelMapPort, signal: TravelTaskSignal): Promise<void> {
  for (const day of input.days) {
    const ordered = steps.filter((step: ScheduledStep): boolean => step.date === day.date && step.placeKey.length > 0)
      .sort((a: ScheduledStep, b: ScheduledStep): number => a.startTime.localeCompare(b.startTime));
    let previous = day.startPlace;
    for (const step of ordered) {
      const place = input.places.find((candidate: TravelPlace): boolean => candidate.key === step.placeKey);
      if (place === undefined) continue;
      if (previous !== undefined) {
        await cacheEndpointRoute(previous, place, input.transport, checkpoint, map, signal);
      }
      previous = place;
    }
    if (ordered.length > 0 && previous !== undefined && day.endPlace !== undefined) {
      await cacheEndpointRoute(previous, day.endPlace, input.transport, checkpoint, map, signal);
    }
  }
}

function validateDayRoutes(steps: ScheduledStep[], input: ScheduleInput, onlyDate?: string): ScheduleIssue[] {
  const issues: ScheduleIssue[] = [];
  for (const day of input.days) {
    if (onlyDate !== undefined && day.date !== onlyDate) continue;
    const ordered = steps.filter((step: ScheduledStep): boolean => step.date === day.date && step.placeKey.length > 0)
      .sort((a: ScheduledStep, b: ScheduledStep): number => a.startTime.localeCompare(b.startTime));
    let previous = day.startPlace;
    let available = clockMinutes(day.startTime);
    for (const step of ordered) {
      const place = input.places.find((item: TravelPlace): boolean => item.key === step.placeKey);
      if (place === undefined) continue;
      const route = travelMinutes(input.route, previous, place, input.transport);
      const gap = freeRouteMinutes(steps, day.date, available, clockMinutes(step.startTime));
      if (previous !== undefined && gap < route.minutes) {
        issues.push({ severity: 'hard', code: 'route_buffer_missing', date: day.date,
          items: [previous.name, place.name], message: previous.name + ' 到 ' + place.name + ' 没有留足路上时间',
          neededInput: '减少或调整当天的安排' });
      } else if (previous !== undefined) {
        step.routeMinutes = route.minutes;
        step.routeMeters = route.meters;
        step.routeExact = route.exact;
        step.routeCostCny = route.costCny;
        step.routeMode = route.mode;
        step.routeFromName = previous.name;
        step.routeOptions = route.options;
      }
      previous = place;
      available = clockMinutes(step.endTime);
    }
    if (previous !== undefined && day.endPlace !== undefined && ordered.length > 0) {
      const route = travelMinutes(input.route, previous, day.endPlace, input.transport);
      if (route.minutes > freeRouteMinutes(steps, day.date, available, clockMinutes(day.endTime))) {
        issues.push({ severity: 'hard', code: 'return_route_missing', date: day.date,
          items: [previous.name, day.endPlace.name], message: '当天结束前无法从 ' + previous.name + ' 到 ' + day.endPlace.name,
          neededInput: '减少或调整当天的安排' });
      }
    }
  }
  return issues;
}

function freeRouteMinutes(steps: ScheduledStep[], date: string, start: number, end: number): number {
  let longest = 0;
  let cursor = start;
  for (const step of steps) {
    if (step.date !== date || step.placeKey || clockMinutes(step.endTime) <= start || clockMinutes(step.startTime) >= end) continue;
    longest = Math.max(longest, clockMinutes(step.startTime) - cursor);
    cursor = Math.max(cursor, clockMinutes(step.endTime));
  }
  return Math.max(longest, end - cursor);
}

export function scheduleIssuesToWaiting(issues: ScheduleIssue[]): TravelWaitingInput[] {
  return issues.filter((issue: ScheduleIssue): boolean => issue.severity === 'hard').map((issue: ScheduleIssue): TravelWaitingInput => ({
    field: issue.code, date: issue.date, items: issue.items,
    message: issue.message + (issue.neededInput === undefined ? '' : '，需要：' + issue.neededInput) }));
}

/**
 * 执行一次规划：参考攻略推荐、在高德上核实地点并查天气、估算路线、排程、检查。取消会直接抛出，由调用方归类。
 * 返回 waiting 表示需要用户补充；返回 failed 表示无法继续；只有 draft 可以保存为草稿。
 */
export async function runTravelPlanning(input: PlanRunInput, map: TravelMapPort, signal: TravelTaskSignal,
  progress: TravelProgressPort, guide?: TravelGuidePort): Promise<PlanRunOutcome> {
  const willDrive = input.brief.transport === 'mixed' &&
    (input.brief.arrival?.mode === 'drive' || input.brief.departure?.mode === 'drive');
  const brief: PlanningBrief = willDrive ? { ...input.brief, transport: 'drive' } : input.brief;
  const checkpoint = input.checkpoint;
  const notes: string[] = [];
  const fingerprint = briefFingerprint(brief);
  if (checkpoint.fingerprint !== fingerprint) {
    checkpoint.fingerprint = fingerprint;
    checkpoint.places = [];
    checkpoint.emptySearches = [];
    checkpoint.weather = [];
    checkpoint.routes = {};
  }
  if (checkpoint.routeFormat !== ROUTE_FORMAT) {
    checkpoint.routes = {};
    checkpoint.routeFormat = ROUTE_FORMAT;
  }
  await progress.phase('research');
  await progress.phase('places');
  let collected: CollectedPlaces;
  try {
    collected = await collectPlaces(brief, checkpoint, map, guide, signal, notes);
  } catch (error) {
    if (signal.cancelled) throw error as Error;
    return { kind: 'failed', error: '查询景点失败：' + (error as Error).message };
  }
  if (collected.waitingFor.length > 0) return { kind: 'waiting', waitingFor: collected.waitingFor, notes: notes };
  let weatherTimer = -1;
  const weatherCheckpoint: TravelCheckpoint = { ...checkpoint, weather: checkpoint.weather.slice() };
  try {
    await Promise.race([collectWeather(brief, weatherCheckpoint, map, signal), new Promise<void>((resolve: () => void) => {
      weatherTimer = setTimeout(resolve, WEATHER_WAIT_MS);
    })]);
  } finally {
    if (weatherTimer >= 0) clearTimeout(weatherTimer);
  }
  checkpoint.weather = weatherCheckpoint.weather.slice();
  signal.throwIfCancelled();
  const retained = input.retainedSteps ?? [];
  collected.places = collected.places.filter((place: TravelPlace): boolean =>
    !retained.some((step: TripStepInput): boolean => step.id === 'visit:' + place.key ||
      (place.priority === 'optional' && step.poiId === place.poiId)));
  await progress.phase('routes');
  await progress.phase('schedule');
  const endpoints = await resolveEndpoints(brief, checkpoint, map, signal, notes);
  const firstHotel = endpoints.lodging.get(brief.startDate)?.start;
  const lastHotel = endpoints.lodging.get(brief.endDate)?.end;
  if (endpoints.arrival !== undefined && firstHotel !== undefined) {
    await cacheEndpointRoute(endpoints.arrival, firstHotel, brief.transport, checkpoint, map, signal);
  }
  if (lastHotel !== undefined && endpoints.departure !== undefined) {
    await cacheEndpointRoute(lastHotel, endpoints.departure, brief.transport, checkpoint, map, signal);
  }
  let scheduleInput = buildScheduleInput(brief, collected.places, checkpoint, input.onlyDates, endpoints);
  let result = scheduleTrip(scheduleInput);
  let boundaryIssues: ScheduleIssue[] = [];
  // 重排可能选中一组之前没查过的相邻路段，逐轮更新估算后再核验。
  for (let round = 0; round < ROUTE_REPAIR_ATTEMPTS; round++) {
    await verifyScheduledRoutes(result.steps, scheduleInput, checkpoint, map, signal);
    boundaryIssues = validateDayRoutes(result.steps, scheduleInput);
    if (brief.dailyWalkLimitMeters !== undefined) {
      boundaryIssues.push(...checkSchedule(result, scheduleInput).filter((issue: ScheduleIssue): boolean =>
        issue.code === 'walk_limit_exceeded'));
    }
    if (!hasHardIssues(boundaryIssues) || round + 1 === ROUTE_REPAIR_ATTEMPTS) break;
    scheduleInput = { ...scheduleInput, route: routeLookup(checkpoint, true) };
    result = scheduleTrip(scheduleInput);
  }
  const excluded: Record<string, string[]> = {};
  for (const issue of boundaryIssues) {
    const affected = result.steps.filter((step: ScheduledStep): boolean => step.date === issue.date &&
      !step.required && issue.items.includes(step.title)).pop();
    if (affected === undefined) continue;
    const keys = excluded[issue.date] ?? [];
    if (!keys.includes(affected.placeKey)) keys.push(affected.placeKey);
    excluded[issue.date] = keys;
  }
  if (Object.keys(excluded).length > 0) {
    const trialInput: ScheduleInput = { ...scheduleInput, excludedOptionalKeysByDate: excluded };
    const trial = scheduleTrip(trialInput);
    await verifyScheduledRoutes(trial.steps, trialInput, checkpoint, map, signal);
    const trialIssues = validateDayRoutes(trial.steps, trialInput);
    if (trialIssues.length < boundaryIssues.length) {
      scheduleInput = trialInput;
      result = trial;
      boundaryIssues = trialIssues;
      notes.push('已按核验后的通勤时间调整部分活动');
    }
  }
  await progress.phase('check');
  const issues = checkSchedule(result, scheduleInput).concat(boundaryIssues);
  if (issues.some((issue: ScheduleIssue): boolean => issue.code === 'duplicate_visit')) {
    return { kind: 'failed', error: '行程校验发现重复访问，请重试规划' };
  }
  if (hasHardIssues(issues)) return { kind: 'waiting', waitingFor: scheduleIssuesToWaiting(issues), notes: notes };
  if (result.placedKeys.length === 0 && scheduleInput.days.some(day => day.startTime < day.endTime) &&
    !retained.some((step: TripStepInput): boolean =>
    step.kind === 'visit' || step.kind === 'reservation')) {
    return { kind: 'failed', error: '本次日期与开放时间内未排出可行的景点活动，请重试规划' };
  }
  for (const day of scheduleInput.days) {
    if (scheduleInput.transfers.some((transfer: TravelTransferBlock): boolean => transfer.date === day.date)) continue;
    const visits = result.steps.filter((step: ScheduledStep): boolean => step.date === day.date && step.placeKey.length > 0);
    if (visits.length === 0 && clockMinutes(day.endTime) - clockMinutes(day.startTime) >= 4 * 60) {
      notes.push(day.date + ' 暂未排入游览活动');
    } else if (visits.length > 0 && day.startTime <= '10:00' && day.endTime >= '17:30' &&
      visits.every((step: ScheduledStep): boolean => step.startTime >= '12:00')) {
      notes.push(day.date + ' 上午留作自由活动，已核验的景点安排在午后');
    }
  }
  await progress.phase('dining');
  const beforeDining = result.steps.map((step: ScheduledStep): ScheduledStep => ({ ...step }));
  let restaurants: TravelPlace[] = [];
  try {
    restaurants = await arrangeMeals(result.steps, collected.places, brief, map, guide, signal, notes, scheduleInput, checkpoint);
  } catch (error) {
    if (signal.cancelled) throw error as Error;
    notes.push('附近的餐厅暂时查不到，用餐时间保留但不指定餐厅');
  }
  let finalInput: ScheduleInput = { ...scheduleInput, places: scheduleInput.places.concat(restaurants) };
  await verifyScheduledRoutes(result.steps, finalInput, checkpoint, map, signal);
  const finalRoutes = validateDayRoutes(result.steps, finalInput);
  let finalIssues = checkSchedule(result, finalInput).concat(finalRoutes);
  if (hasHardIssues(finalIssues) && restaurants.length > 0) {
    result.steps = beforeDining;
    restaurants = [];
    finalInput = scheduleInput;
    finalIssues = checkSchedule(result, finalInput).concat(validateDayRoutes(result.steps, finalInput));
    notes.push('餐厅接驳复核后保留原游览路线，用餐地点待定');
  }
  if (hasHardIssues(finalIssues)) return { kind: 'waiting', waitingFor: scheduleIssuesToWaiting(finalIssues), notes: notes };
  const finalDay = finalInput.days.find(day => day.date === brief.endDate);
  if (finalDay?.endPlace) {
    const endPlace = finalDay.endPlace;
    const located = result.steps.filter(s => s.date === finalDay.date && s.placeKey)
      .sort((a, b) => a.endTime.localeCompare(b.endTime)).pop();
    const last = finalInput.places.find(p => p.key === located?.placeKey);
    if (located && last) {
      const access = travelMinutes(finalInput.route, last, endPlace, brief.transport).minutes;
      result.steps = result.steps.filter(s => {
        if (s.date !== finalDay.date || s.kind !== 'meal' || s.placeKey || s.startTime < located.endTime ||
          clockMinutes(s.endTime) + access <= clockMinutes(finalDay.endTime)) return true;
        if (clockMinutes(located.endTime) + access <= clockMinutes(s.startTime)) {
          s.title += '（抵达' + endPlace.name + '后）';
          return true;
        }
        notes.push('返程接驳时间紧，' + s.title + '需另行安排');
        return false;
      });
    }
  }
  const built = buildPlanSteps(result, brief, finalInput, collected.places.concat(restaurants), checkpoint, endpoints);
  if (result.droppedKeys.length > 0) notes.push('有 ' + result.droppedKeys.length.toString() + ' 个可选地点没有排进这次行程');
  return { kind: 'draft', steps: built.steps, days: built.days, notes: notes, issues: finalIssues };
}
