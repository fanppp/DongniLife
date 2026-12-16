// 旅游需求 Planning Brief（docs/superpowers/specs/2026-12-14-travel-planning-design.md §2 至 §4）。
// 纯函数：字段来源与约束级别、部分更新（设置/清除/省略）、期望版本冲突、缺项顺序与多城市停留分配。

import { TRIP_DATE_LENGTH, TRIP_DEFAULT_TIME_ZONE } from './TripPlan';

export type BriefStatus = 'collecting' | 'ready' | 'confirmed';
export type BriefFieldSource = 'user' | 'preference' | 'default';
export type BriefConstraint = 'hard' | 'soft';
export type BriefPace = 'relaxed' | 'balanced' | 'packed';
export type BriefTransport = 'walk' | 'public' | 'taxi' | 'mixed' | 'drive';
export type BriefMissingField = 'cities' | 'dates' | 'city_allocation' | 'journey_times' | 'arrival' | 'departure';

/** 城市段默认使用的时区偏移。 */
export const BRIEF_DEFAULT_TIME_ZONE: string = TRIP_DEFAULT_TIME_ZONE;
/** 用户未说明时的默认活动时间：上午 9 点出门，晚上 9 点前结束，给傍晚和夜间的安排留出时间。 */
export const BRIEF_DEFAULT_WINDOW_START: string = '09:00';
export const BRIEF_DEFAULT_WINDOW_END: string = '21:00';
export const BRIEF_DEFAULT_PACE: BriefPace = 'balanced';
export const BRIEF_DEFAULT_TRANSPORT: BriefTransport = 'mixed';
/** 一次规划的城市数、天数与列表项数量上限。 */
export const BRIEF_MAX_CITIES: number = 8;
export const BRIEF_MAX_DAYS: number = 30;
export const BRIEF_MAX_LIST: number = 20;
/** 列表项（兴趣、回避、地点名等）的最大字符数。 */
export const BRIEF_TEXT_LIMIT: number = 40;
/** 标题、同行人等说明性文本的最大字符数。 */
export const BRIEF_LONG_TEXT_LIMIT: number = 80;
/** 必去点停留时间的允许范围（分钟）。 */
export const BRIEF_MIN_DWELL_MINUTES: number = 15;
export const BRIEF_MAX_DWELL_MINUTES: number = 720;
/** 预算金额上限（元）。 */
export const BRIEF_MAX_BUDGET_CNY: number = 10000000;

export const BRIEF_PACES: BriefPace[] = ['relaxed', 'balanced', 'packed'];
export const BRIEF_TRANSPORTS: BriefTransport[] = ['walk', 'public', 'taxi', 'mixed', 'drive'];

export interface BriefCityInput {
  city: string;
  days?: number;
  startDate?: string;
  endDate?: string;
}

export interface BriefCitySegment {
  city: string;
  startDate: string;
  endDate: string;
  timeZone: string;
}

export interface BriefActivityWindow {
  startTime: string;
  endTime: string;
}

export interface BriefDayWindow {
  dayIndex: number;
  startTime: string;
  endTime: string;
}

import type { BookingState } from './TravelPlaceFacts';

export interface BriefFixedItem {
  bookingState?: BookingState;
  id: string;
  kind: string;
  name: string;
  city: string;
  dayIndex?: number;
  startTime?: string;
  durationMinutes?: number;
  /** 城市变化后尚未重新匹配的地点，不参与排程。 */
  unmatched?: boolean;
}

export interface BriefPlaceSuggestion {
  name: string;
  city: string;
  topic?: string;
  durationMinutes?: number;
  unmatched?: boolean;
}

export interface BriefJourneyTime {
  direct?: boolean;
  luggageMinutes?: number;
  bufferMinutes?: number;
  clock: string;
  station?: string;
  mode?: string;
}

export interface BriefHotel {
  city: string;
  name: string;
  address?: string;
  checkIn: string;
  checkOut: string;
}

export interface BriefTransfer {
  fromCity: string;
  toCity: string;
  dayIndex: number;
  startTime?: string;
  durationMinutes?: number;
  mode?: string;
}

export interface BriefFieldOrigin {
  source: BriefFieldSource;
  constraint: BriefConstraint;
}

export interface BriefPreferenceUse {
  memoryId: string;
  field: string;
  value: string;
  overridden: boolean;
}

export interface TravelPreference {
  memoryId: string;
  key: string;
  value: string;
  content: string;
  /** 记忆的当前版本；纠正这条偏好时携带期望版本，避免覆盖别人刚做的修改。 */
  revision: number;
}

export interface PlanningBrief {
  id: string;
  planId: string;
  version: number;
  title: string;
  status: BriefStatus;
  cities: BriefCitySegment[];
  /** 用户给出的城市与停留天数，日期变化时据此重新分配城市段。 */
  cityInputs: BriefCityInput[];
  startDate: string;
  endDate: string;
  companions: string;
  window: BriefActivityWindow;
  dayWindows: BriefDayWindow[];
  pace: BriefPace;
  transport: BriefTransport;
  budgetCny: number;
  dailyWalkLimitMeters?: number;
  restWindow?: BriefActivityWindow;
  decisions?: string[];
  pending?: string[];
  interests: string[];
  mustVisit: BriefFixedItem[];
  avoid: string[];
  suggestions: BriefPlaceSuggestion[];
  transfers: BriefTransfer[];
  arrival?: BriefJourneyTime;
  departure?: BriefJourneyTime;
  pendingJourneyMode?: string;
  hotels?: BriefHotel[];
  provenance: Record<string, BriefFieldOrigin>;
  preferencesUsed: BriefPreferenceUse[];
  createdAt: string;
  updatedAt: string;
}

/** 字段变更：省略表示保持不变，null 表示清除，其余表示设置。 */
export interface BriefChanges {
  title?: string | null;
  cities?: BriefCityInput[] | null;
  startDate?: string | null;
  endDate?: string | null;
  durationDays?: number | null;
  companions?: string | null;
  windowStart?: string | null;
  windowEnd?: string | null;
  dayWindows?: BriefDayWindow[] | null;
  pace?: string | null;
  transport?: string | null;
  budgetCny?: number | null;
  dailyWalkLimitMeters?: number | null;
  restWindow?: BriefActivityWindow | null;
  decisions?: string[] | null;
  pending?: string[] | null;
  interests?: string[] | null;
  mustVisit?: BriefFixedItem[] | null;
  removeMustVisit?: string[] | null;
  avoid?: string[] | null;
  suggestions?: BriefPlaceSuggestion[] | null;
  transfers?: BriefTransfer[] | null;
  arrival?: BriefJourneyTime | null;
  departure?: BriefJourneyTime | null;
  pendingJourneyMode?: string;
  hotels?: BriefHotel[] | null;
}

/** 更新结果用文字标记区分是否写入，不依赖布尔字面量收窄类型。 */
export type BriefUpdateResult = { status: 'updated'; brief: PlanningBrief } |
  { status: 'rejected'; reason: 'version_conflict' | 'invalid'; brief: PlanningBrief; field: string; message: string };

export class BriefChangeError extends Error {
  readonly field: string;
  constructor(field: string, message: string) {
    super(message);
    this.name = 'BriefChangeError';
    this.field = field;
  }
}

const DAY_MS: number = 24 * 60 * 60 * 1000;
const DATE_PATTERN: RegExp = /^\d{4}-\d{2}-\d{2}$/;
const CLOCK_PATTERN: RegExp = /^([01]\d|2[0-3]):[0-5]\d$/;

export function isBriefDate(date: string): boolean {
  if (!DATE_PATTERN.test(date)) return false;
  const parsed = new Date(date + 'T00:00:00Z');
  return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, TRIP_DATE_LENGTH) === date;
}

export function isBriefClock(clock: string): boolean {
  return CLOCK_PATTERN.test(clock);
}

export function addBriefDays(date: string, days: number): string {
  return new Date(Date.parse(date + 'T00:00:00Z') + days * DAY_MS).toISOString().slice(0, TRIP_DATE_LENGTH);
}

export function briefDayCount(startDate: string, endDate: string): number {
  return Math.round((Date.parse(endDate + 'T00:00:00Z') - Date.parse(startDate + 'T00:00:00Z')) / DAY_MS) + 1;
}

/** 从 from 到 to 经过的天数，to 更早时为负数。 */
export function briefDaysBetween(from: string, to: string): number {
  return Math.round((Date.parse(to + 'T00:00:00Z') - Date.parse(from + 'T00:00:00Z')) / DAY_MS);
}

function cleanList(values: string[] | undefined, field: string): string[] {
  const result: string[] = [];
  if (values === undefined) return result;
  if (values.length > BRIEF_MAX_LIST) throw new BriefChangeError(field, '最多填写 ' + BRIEF_MAX_LIST.toString() + ' 项');
  for (let i = 0; i < values.length; i++) {
    const value = typeof values[i] === 'string' ? values[i].trim() : '';
    if (value.length === 0) continue;
    if (value.length > BRIEF_TEXT_LIMIT) throw new BriefChangeError(field, '每项不超过 ' + BRIEF_TEXT_LIMIT.toString() + ' 个字');
    if (result.indexOf(value) < 0) result.push(value);
  }
  return result;
}

function cleanText(value: string | undefined, field: string): string {
  const text = typeof value === 'string' ? value.trim() : '';
  if (text.length > BRIEF_LONG_TEXT_LIMIT) throw new BriefChangeError(field, '内容过长');
  return text;
}

function optionalClock(value: string | undefined, field: string): string | undefined {
  if (value === undefined) return undefined;
  if (!isBriefClock(value)) throw new BriefChangeError(field, '时间格式应为 HH:mm');
  return value;
}

function optionalDay(value: number | undefined, days: number, field: string): number | undefined {
  if (value === undefined) return undefined;
  if (!Number.isInteger(value) || value < 1 || value > days) {
    throw new BriefChangeError(field, '天数序号应在 1 到 ' + days.toString() + ' 之间');
  }
  return value;
}

function origin(source: BriefFieldSource, constraint: BriefConstraint): BriefFieldOrigin {
  return { source: source, constraint: constraint };
}

export function createBrief(id: string, planId: string, now: string): PlanningBrief {
  const provenance: Record<string, BriefFieldOrigin> = {};
  provenance['window'] = origin('default', 'hard');
  provenance['pace'] = origin('default', 'soft');
  provenance['transport'] = origin('default', 'soft');
  const brief: PlanningBrief = { id: id, planId: planId, version: 0, title: '', status: 'collecting', cities: [], cityInputs: [],
    startDate: '', endDate: '', companions: '', window: { startTime: BRIEF_DEFAULT_WINDOW_START, endTime: BRIEF_DEFAULT_WINDOW_END },
    dayWindows: [], pace: BRIEF_DEFAULT_PACE, transport: BRIEF_DEFAULT_TRANSPORT, budgetCny: 0, interests: [], mustVisit: [],
    avoid: [], suggestions: [], transfers: [], provenance: provenance, preferencesUsed: [],
    createdAt: now, updatedAt: now };
  return brief;
}

export function cloneBrief(brief: PlanningBrief): PlanningBrief {
  const cities: BriefCitySegment[] = brief.cities.map((segment: BriefCitySegment): BriefCitySegment => ({
    city: segment.city, startDate: segment.startDate, endDate: segment.endDate, timeZone: segment.timeZone }));
  const dayWindows: BriefDayWindow[] = brief.dayWindows.map((window: BriefDayWindow): BriefDayWindow => ({
    dayIndex: window.dayIndex, startTime: window.startTime, endTime: window.endTime }));
  const mustVisit: BriefFixedItem[] = brief.mustVisit.map((item: BriefFixedItem): BriefFixedItem => {
    const copy: BriefFixedItem = { id: item.id, kind: item.kind, name: item.name, city: item.city };
    if (item.dayIndex !== undefined) copy.dayIndex = item.dayIndex;
    if (item.startTime !== undefined) copy.startTime = item.startTime;
    if (item.bookingState !== undefined) copy.bookingState = item.bookingState;
    if (item.durationMinutes !== undefined) copy.durationMinutes = item.durationMinutes;
    if (item.unmatched === true) copy.unmatched = true;
    return copy;
  });
  const suggestions: BriefPlaceSuggestion[] = brief.suggestions.map((item: BriefPlaceSuggestion): BriefPlaceSuggestion => {
    const copy: BriefPlaceSuggestion = { name: item.name, city: item.city };
    if (item.topic !== undefined) copy.topic = item.topic;
    if (item.durationMinutes !== undefined) copy.durationMinutes = item.durationMinutes;
    if (item.unmatched === true) copy.unmatched = true;
    return copy;
  });
  const transfers: BriefTransfer[] = brief.transfers.map((item: BriefTransfer): BriefTransfer => {
    const copy: BriefTransfer = { fromCity: item.fromCity, toCity: item.toCity, dayIndex: item.dayIndex };
    if (item.startTime !== undefined) copy.startTime = item.startTime;
    if (item.durationMinutes !== undefined) copy.durationMinutes = item.durationMinutes;
    if (item.mode !== undefined) copy.mode = item.mode;
    return copy;
  });
  const provenance: Record<string, BriefFieldOrigin> = {};
  const keys = Object.keys(brief.provenance);
  for (let i = 0; i < keys.length; i++) {
    provenance[keys[i]] = origin(brief.provenance[keys[i]].source, brief.provenance[keys[i]].constraint);
  }
  const preferencesUsed: BriefPreferenceUse[] = brief.preferencesUsed.map((item: BriefPreferenceUse): BriefPreferenceUse => ({
    memoryId: item.memoryId, field: item.field, value: item.value, overridden: item.overridden }));
  const cityInputs: BriefCityInput[] = brief.cityInputs.map((input: BriefCityInput): BriefCityInput => {
    const copy: BriefCityInput = { city: input.city };
    if (input.days !== undefined) copy.days = input.days;
    if (input.startDate !== undefined) copy.startDate = input.startDate;
    if (input.endDate !== undefined) copy.endDate = input.endDate;
    return copy;
  });
  return { id: brief.id, planId: brief.planId, version: brief.version, title: brief.title, status: brief.status,
    cities: cities, cityInputs: cityInputs, startDate: brief.startDate, endDate: brief.endDate, companions: brief.companions,
    window: { startTime: brief.window.startTime, endTime: brief.window.endTime }, dayWindows: dayWindows,
    decisions: brief.decisions?.slice(), pending: brief.pending?.slice(),
    pace: brief.pace, transport: brief.transport, budgetCny: brief.budgetCny, interests: brief.interests.slice(),
    dailyWalkLimitMeters: brief.dailyWalkLimitMeters, restWindow: brief.restWindow ? { ...brief.restWindow } : undefined,
    mustVisit: mustVisit, avoid: brief.avoid.slice(), suggestions: suggestions, transfers: transfers,
    arrival: brief.arrival === undefined ? undefined : { ...brief.arrival },
    departure: brief.departure === undefined ? undefined : { ...brief.departure },
    pendingJourneyMode: brief.pendingJourneyMode,
    hotels: brief.hotels?.map((hotel: BriefHotel): BriefHotel => ({ ...hotel })),
    provenance: provenance, preferencesUsed: preferencesUsed, createdAt: brief.createdAt, updatedAt: brief.updatedAt };
}

interface CityAllocation {
  segments: BriefCitySegment[];
  allocated: boolean;
}

/** 合并相邻的重复城市，返回名称与各自天数。 */
function mergeCityInputs(inputs: BriefCityInput[]): BriefCityInput[] {
  const merged: BriefCityInput[] = [];
  for (let i = 0; i < inputs.length; i++) {
    const input = inputs[i];
    const last = merged.length > 0 ? merged[merged.length - 1] : undefined;
    if (last !== undefined && last.city === input.city) {
      if (last.days !== undefined && input.days !== undefined) last.days = last.days + input.days;
      continue;
    }
    const copy: BriefCityInput = { city: input.city };
    if (input.days !== undefined) copy.days = input.days;
    if (input.startDate !== undefined) copy.startDate = input.startDate;
    if (input.endDate !== undefined) copy.endDate = input.endDate;
    merged.push(copy);
  }
  return merged;
}

function allocateCities(inputs: BriefCityInput[], startDate: string, endDate: string): CityAllocation {
  const names = mergeCityInputs(inputs);
  if (names.length === 0) return { segments: [], allocated: false };
  if (startDate === '' || endDate === '') {
    return { segments: names.map((input: BriefCityInput): BriefCitySegment => ({
      city: input.city, startDate: '', endDate: '', timeZone: BRIEF_DEFAULT_TIME_ZONE })), allocated: false };
  }
  const total = briefDayCount(startDate, endDate);
  const build = (index: number, start: string, end: string): BriefCitySegment => ({
    city: names[index].city, startDate: start, endDate: end, timeZone: BRIEF_DEFAULT_TIME_ZONE });
  if (names.length === 1) return { segments: [build(0, startDate, endDate)], allocated: true };
  if (names.every((input: BriefCityInput): boolean => input.startDate !== undefined && input.endDate !== undefined)) {
    for (let i = 0; i < names.length; i++) {
      const expectedStart = i === 0 ? startDate : addBriefDays(names[i - 1].endDate ?? '', 1);
      if (!isBriefDate(names[i].startDate ?? '') || !isBriefDate(names[i].endDate ?? '') ||
        (names[i].endDate ?? '') < (names[i].startDate ?? '') || names[i].startDate !== expectedStart) {
        throw new BriefChangeError('cities', '各城市的日期需要从出发日开始首尾相接');
      }
    }
    if ((names[names.length - 1].endDate ?? '') !== endDate) {
      throw new BriefChangeError('cities', '最后一个城市需要待到返程日 ' + endDate);
    }
    return { segments: names.map((input: BriefCityInput): BriefCitySegment => ({
      city: input.city, startDate: input.startDate ?? '', endDate: input.endDate ?? '', timeZone: BRIEF_DEFAULT_TIME_ZONE })),
      allocated: true };
  }
  if (names.some((input: BriefCityInput): boolean => input.days !== undefined)) {
    if (!names.every((input: BriefCityInput): boolean => input.days !== undefined)) {
      throw new BriefChangeError('city_allocation', '请为每个城市都写明天数，或者都不写');
    }
    let sum = 0;
    for (let i = 0; i < names.length; i++) {
      const days = names[i].days ?? 0;
      if (!Number.isInteger(days) || days < 1) throw new BriefChangeError('city_allocation', '每个城市至少停留 1 天');
      sum += days;
    }
    if (sum !== total) {
      throw new BriefChangeError('city_allocation', '各城市天数合计应为 ' + total.toString() + ' 天，现在是 ' + sum.toString() + ' 天');
    }
    const segments: BriefCitySegment[] = [];
    let cursor = startDate;
    for (let i = 0; i < names.length; i++) {
      const end = addBriefDays(cursor, (names[i].days ?? 1) - 1);
      segments.push(build(i, cursor, end));
      cursor = addBriefDays(end, 1);
    }
    return { segments: segments, allocated: true };
  }
  return { segments: names.map((input: BriefCityInput): BriefCitySegment => ({
    city: input.city, startDate: '', endDate: '', timeZone: BRIEF_DEFAULT_TIME_ZONE })), allocated: false };
}

function validateCityInputs(inputs: BriefCityInput[]): BriefCityInput[] {
  if (inputs.length < 1 || inputs.length > BRIEF_MAX_CITIES) {
    throw new BriefChangeError('cities', '城市数量应为 1 到 ' + BRIEF_MAX_CITIES.toString() + ' 个');
  }
  const result: BriefCityInput[] = [];
  for (let i = 0; i < inputs.length; i++) {
    const input = inputs[i];
    const city = cleanText(input.city, 'cities');
    if (city.length === 0) throw new BriefChangeError('cities', '城市名不能为空');
    const copy: BriefCityInput = { city: city };
    if (input.days !== undefined) {
      if (!Number.isInteger(input.days) || input.days < 1 || input.days > BRIEF_MAX_DAYS) {
        throw new BriefChangeError('city_allocation', '每个城市的天数应为 1 到 ' + BRIEF_MAX_DAYS.toString());
      }
      copy.days = input.days;
    }
    if (input.startDate !== undefined && input.endDate !== undefined) {
      if (!isBriefDate(input.startDate) || !isBriefDate(input.endDate) || input.endDate < input.startDate) {
        throw new BriefChangeError('cities', '城市日期不正确');
      }
      copy.startDate = input.startDate;
      copy.endDate = input.endDate;
    }
    result.push(copy);
  }
  return result;
}

/** 需求总天数；日期未齐时为 0。 */
export function briefTotalDays(brief: PlanningBrief): number {
  return brief.startDate !== '' && brief.endDate !== '' ? briefDayCount(brief.startDate, brief.endDate) : 0;
}

/** 日期对应的天数序号；不在行程内返回 0。 */
export function briefDayIndexOf(brief: PlanningBrief, date: string): number {
  if (briefTotalDays(brief) === 0 || date < brief.startDate || date > brief.endDate) return 0;
  return briefDayCount(brief.startDate, date);
}

export function briefDateOfDay(brief: PlanningBrief, dayIndex: number): string {
  return briefTotalDays(brief) === 0 || dayIndex < 1 || dayIndex > briefTotalDays(brief) ? '' :
    addBriefDays(brief.startDate, dayIndex - 1);
}

function rematchPlaces(brief: PlanningBrief): void {
  const cities = brief.cities.map((segment: BriefCitySegment): string => segment.city);
  for (let i = 0; i < brief.mustVisit.length; i++) {
    const item = brief.mustVisit[i];
    item.unmatched = item.city === '' || cities.indexOf(item.city) < 0;
  }
  for (let i = 0; i < brief.suggestions.length; i++) {
    const item = brief.suggestions[i];
    item.unmatched = item.city === '' || cities.indexOf(item.city) < 0;
  }
}

function pruneTransfers(brief: PlanningBrief): void {
  const kept: BriefTransfer[] = [];
  for (let i = 0; i < brief.transfers.length; i++) {
    const transfer = brief.transfers[i];
    for (let j = 1; j < brief.cities.length; j++) {
      if (brief.cities[j - 1].city === transfer.fromCity && brief.cities[j].city === transfer.toCity) kept.push(transfer);
    }
  }
  brief.transfers = kept;
}

function recompute(brief: PlanningBrief, now: string): void {
  const days = briefTotalDays(brief);
  brief.dayWindows = brief.dayWindows.filter((window: BriefDayWindow): boolean => days === 0 || window.dayIndex <= days);
  const windows: BriefDayWindow[] = [];
  for (let i = 0; i < brief.dayWindows.length; i++) {
    if (!windows.some((window: BriefDayWindow): boolean => window.dayIndex === brief.dayWindows[i].dayIndex)) {
      windows.push(brief.dayWindows[i]);
    }
  }
  windows.sort((a: BriefDayWindow, b: BriefDayWindow): number => a.dayIndex - b.dayIndex);
  brief.dayWindows = windows;
  brief.mustVisit = brief.mustVisit.filter((item: BriefFixedItem): boolean => days === 0 || item.dayIndex === undefined ||
    item.dayIndex <= days);
  rematchPlaces(brief);
  pruneTransfers(brief);
  brief.status = nextMissingField(brief) === null ? 'ready' : 'collecting';
  brief.updatedAt = now;
}

/** 缺项顺序：目的地、起止日期、多城市停留分配。一次只提问下一项。 */
export function nextMissingField(brief: PlanningBrief): BriefMissingField | null {
  if (brief.cities.length === 0) return 'cities';
  if (brief.startDate === '' || brief.endDate === '') return 'dates';
  if (brief.cities.some((segment: BriefCitySegment): boolean => segment.startDate === '' || segment.endDate === '')) {
    return 'city_allocation';
  }
  const hasArrival = hasJourneyTime(brief.arrival);
  const hasDeparture = hasJourneyTime(brief.departure);
  if (!hasArrival && !hasDeparture) return 'journey_times';
  if (!hasArrival) return 'arrival';
  if (!hasDeparture) return 'departure';
  return null;
}

function hasJourneyTime(journey: BriefJourneyTime | undefined): boolean {
  return journey !== undefined && isBriefClock(journey.clock) &&
    (journey.mode === 'flight' || journey.mode === 'train' || journey.mode === 'drive');
}

function applyDates(next: PlanningBrief, changes: BriefChanges): void {
  // 用户给出的是“玩几天”时，先记下天数，等出发日确定后再推算返程日。
  let durationDays: number | undefined = undefined;
  if (changes.durationDays !== undefined && changes.durationDays !== null) {
    if (!Number.isInteger(changes.durationDays) || changes.durationDays < 1 || changes.durationDays > BRIEF_MAX_DAYS) {
      throw new BriefChangeError('dates', '行程天数应为 1 到 ' + BRIEF_MAX_DAYS.toString() + ' 天');
    }
    durationDays = changes.durationDays;
  }
  if (changes.startDate !== undefined) {
    if (changes.startDate === null) {
      next.startDate = '';
      next.provenance['startDate'] = origin('default', 'hard');
    } else {
      if (!isBriefDate(changes.startDate)) throw new BriefChangeError('startDate', '日期格式应为 YYYY-MM-DD 且是有效日期');
      if (next.startDate !== '' && next.endDate !== '' && durationDays === undefined) {
        // 出发日平移而天数未变：结束日跟着平移。
        const tripLength = briefDayCount(next.startDate, next.endDate);
        next.endDate = addBriefDays(changes.startDate, tripLength - 1);
      }
      next.startDate = changes.startDate;
      next.provenance['startDate'] = origin('user', 'hard');
    }
  }
  if (durationDays !== undefined) {
    if (next.startDate === '') throw new BriefChangeError('dates', '请先说明出发日期，才能按天数推算返程日');
    next.endDate = addBriefDays(next.startDate, durationDays - 1);
    next.provenance['endDate'] = origin('user', 'hard');
  }
  if (changes.endDate !== undefined) {
    if (changes.endDate === null) {
      next.endDate = '';
      next.provenance['endDate'] = origin('default', 'hard');
    } else {
      if (!isBriefDate(changes.endDate)) throw new BriefChangeError('endDate', '日期格式应为 YYYY-MM-DD 且是有效日期');
      if (next.startDate !== '' && changes.endDate < next.startDate) throw new BriefChangeError('endDate', '返程日不能早于出发日');
      next.endDate = changes.endDate;
      next.provenance['endDate'] = origin('user', 'hard');
    }
  }
  if (next.startDate !== '' && next.endDate !== '' && briefDayCount(next.startDate, next.endDate) > BRIEF_MAX_DAYS) {
    throw new BriefChangeError('dates', '单次规划最多 ' + BRIEF_MAX_DAYS.toString() + ' 天');
  }
}

/** 日期变化后重新分配城市段：天数不变时整体平移；天数变化时按原停留天数重算，算不出来就回到待补充。 */
function reallocateCities(next: PlanningBrief, previousStart: string, previousEnd: string): void {
  if (next.startDate === '' || next.endDate === '') {
    next.cities = next.cities.map((segment: BriefCitySegment): BriefCitySegment => ({
      city: segment.city, startDate: '', endDate: '', timeZone: segment.timeZone }));
    return;
  }
  const wasComplete = previousStart !== '' && previousEnd !== '';
  const sameLength = wasComplete && briefDayCount(previousStart, previousEnd) === briefDayCount(next.startDate, next.endDate);
  if (sameLength && next.cities.length > 0 && next.cities.every((segment: BriefCitySegment): boolean => segment.startDate !== '')) {
    const delta = briefDaysBetween(previousStart, next.startDate);
    next.cities = next.cities.map((segment: BriefCitySegment): BriefCitySegment => ({
      city: segment.city, startDate: addBriefDays(segment.startDate, delta), endDate: addBriefDays(segment.endDate, delta),
      timeZone: segment.timeZone }));
    return;
  }
  try {
    next.cities = allocateCities(next.cityInputs, next.startDate, next.endDate).segments;
  } catch (error) {
    if (!(error instanceof BriefChangeError)) throw error as Error;
    // 按天数分配对不上时直接提示；写明了具体日期的城市段在日期变化后需要重新确认。
    if (error.field === 'city_allocation') throw error;
    next.cities = next.cityInputs.map((input: BriefCityInput): BriefCitySegment => ({
      city: input.city, startDate: '', endDate: '', timeZone: BRIEF_DEFAULT_TIME_ZONE }));
  }
}

function applyCities(next: PlanningBrief, changes: BriefChanges): void {
  if (changes.cities === undefined) return;
  if (changes.cities === null) {
    next.cities = [];
    next.provenance['cities'] = origin('default', 'hard');
    return;
  }
  const inputs = validateCityInputs(changes.cities);
  const allocation = allocateCities(inputs, next.startDate, next.endDate);
  next.cityInputs = inputs;
  next.cities = allocation.segments;
  next.provenance['cities'] = origin('user', 'hard');
}

function applyWindow(next: PlanningBrief, changes: BriefChanges): void {
  const window: BriefActivityWindow = { startTime: next.window.startTime, endTime: next.window.endTime };
  if (changes.windowStart !== undefined || changes.windowEnd !== undefined) {
    if (changes.windowStart === null) window.startTime = BRIEF_DEFAULT_WINDOW_START;
    else if (changes.windowStart !== undefined) window.startTime = optionalClock(changes.windowStart, 'windowStart') ?? window.startTime;
    if (changes.windowEnd === null) window.endTime = BRIEF_DEFAULT_WINDOW_END;
    else if (changes.windowEnd !== undefined) window.endTime = optionalClock(changes.windowEnd, 'windowEnd') ?? window.endTime;
    next.window = window;
    next.provenance['window'] = origin('user', 'hard');
  }
  if (next.window.endTime <= next.window.startTime) throw new BriefChangeError('windowEnd', '结束时间需要晚于开始时间');
  if (changes.dayWindows === undefined) return;
  if (changes.dayWindows === null) {
    next.dayWindows = [];
    return;
  }
  const days = briefTotalDays(next);
  const incoming: BriefDayWindow[] = [];
  for (let i = 0; i < changes.dayWindows.length; i++) {
    const item = changes.dayWindows[i];
    const dayIndex = optionalDay(item.dayIndex, days, 'dayWindows');
    if (dayIndex === undefined) throw new BriefChangeError('dayWindows', '请写明天数序号');
    const startTime = optionalClock(item.startTime, 'dayWindows');
    const endTime = optionalClock(item.endTime, 'dayWindows');
    const existing = incoming.find((window: BriefDayWindow): boolean => window.dayIndex === dayIndex);
    const base: BriefDayWindow = existing ?? { dayIndex: dayIndex, startTime: window.startTime, endTime: window.endTime };
    if (startTime !== undefined) base.startTime = startTime;
    if (endTime !== undefined) base.endTime = endTime;
    if (base.endTime <= base.startTime) throw new BriefChangeError('dayWindows', '第 ' + dayIndex.toString() + ' 天的结束时间需要晚于开始时间');
    if (existing === undefined) incoming.push(base);
  }
  for (let i = 0; i < incoming.length; i++) {
    const current = next.dayWindows.find((window: BriefDayWindow): boolean => window.dayIndex === incoming[i].dayIndex);
    if (current === undefined) next.dayWindows.push(incoming[i]);
    else {
      current.startTime = incoming[i].startTime;
      current.endTime = incoming[i].endTime;
    }
  }
}

/** 比较地点名称时忽略空格和常见的标点，避免同一个地点因写法略有差别被重复添加。 */
export function normalizePlaceName(name: string): string {
  return name.replace(/[\s·•,，。.。()（）]/g, '');
}

function applyMustVisit(next: PlanningBrief, changes: BriefChanges): void {
  if (changes.removeMustVisit !== undefined && changes.removeMustVisit !== null) {
    const removed = cleanList(changes.removeMustVisit, 'removeMustVisit');
    next.mustVisit = next.mustVisit.filter((item: BriefFixedItem): boolean => removed.indexOf(item.id) < 0);
  }
  if (changes.mustVisit === undefined) return;
  if (changes.mustVisit === null) {
    next.mustVisit = [];
    return;
  }
  const days = briefTotalDays(next);
  const cities = next.cities.map((segment: BriefCitySegment): string => segment.city);
  for (let i = 0; i < changes.mustVisit.length; i++) {
    const item = changes.mustVisit[i];
    const name = cleanText(item.name, 'mustVisit');
    if (name.length === 0) throw new BriefChangeError('mustVisit', '地点名称不能为空');
    const city = cleanText(item.city, 'mustVisit');
    if (city.length > 0 && cities.length > 0 && cities.indexOf(city) < 0) {
      throw new BriefChangeError('mustVisit', name + ' 所在的城市「' + city + '」不在本次行程里');
    }
    const dayIndex = optionalDay(item.dayIndex, days, 'mustVisit');
    const startTime = optionalClock(item.startTime, 'mustVisit');
    const durationMinutes = item.durationMinutes;
    if (durationMinutes !== undefined && (!Number.isInteger(durationMinutes) || durationMinutes < BRIEF_MIN_DWELL_MINUTES ||
      durationMinutes > BRIEF_MAX_DWELL_MINUTES)) {
      throw new BriefChangeError('mustVisit', name + ' 的停留时间应在 ' + BRIEF_MIN_DWELL_MINUTES.toString() + ' 到 ' +
        BRIEF_MAX_DWELL_MINUTES.toString() + ' 分钟之间');
    }
    // 没有给出编号时按顺序生成一个不重复的编号。
    let id = typeof item.id === 'string' && item.id.trim().length > 0 ? item.id.trim() : '';
    if (id.length === 0) {
      let serial = next.mustVisit.length + 1;
      while (next.mustVisit.some((current: BriefFixedItem): boolean => current.id === 'must-' + serial.toString())) serial++;
      id = 'must-' + serial.toString();
    }
    const existing = next.mustVisit.find((current: BriefFixedItem): boolean => current.id === id);
    // 没有给编号、而同一个城市里已经有同名的必去点：按修改这一条处理，不再追加一条重复的。
    const sameName = existing === undefined ?
      next.mustVisit.find((current: BriefFixedItem): boolean => current.city === city &&
        normalizePlaceName(current.name) === normalizePlaceName(name) &&
        (dayIndex === undefined || current.dayIndex === undefined || current.dayIndex === dayIndex) &&
        (startTime === undefined || current.startTime === undefined || current.startTime === startTime)) : undefined;
    // 同一编号（或同一城市的同名地点）的必去点按本次给出的字段整体替换；没有给出的日期、时间和停留时长不再沿用旧值。
    const replaced = existing ?? sameName;
    const target: BriefFixedItem = replaced ?? { id: id, kind: 'visit', name: name, city: city };
    const updated: BriefFixedItem = { id: target.id, kind: item.kind === 'reservation' || item.kind === 'event' ? item.kind : 'visit',
      name: name, city: city };
    updated.dayIndex = dayIndex ?? sameName?.dayIndex;
    updated.startTime = startTime ?? sameName?.startTime;
    updated.durationMinutes = durationMinutes ?? sameName?.durationMinutes;
    if (item.bookingState !== undefined && !['unknown', 'confirmed', 'required', 'unavailable'].includes(item.bookingState)) {
      throw new BriefChangeError('mustVisit', '请说明预约状态');
    }
    updated.bookingState = item.bookingState ?? (target.name === name && target.city === city ? target.bookingState : undefined);
    if (replaced === undefined) next.mustVisit.push(updated);
    else next.mustVisit[next.mustVisit.indexOf(replaced)] = updated;
  }
  if (next.mustVisit.length > BRIEF_MAX_LIST) throw new BriefChangeError('mustVisit', '必去地点最多 ' + BRIEF_MAX_LIST.toString() + ' 个');
  next.provenance['mustVisit'] = origin('user', 'hard');
}

function applySuggestions(next: PlanningBrief, changes: BriefChanges): void {
  if (changes.suggestions === undefined) return;
  if (changes.suggestions === null) {
    next.suggestions = [];
    return;
  }
  if (changes.suggestions.length > BRIEF_MAX_LIST) throw new BriefChangeError('suggestions', '建议地点最多 ' + BRIEF_MAX_LIST.toString() + ' 个');
  const suggestions: BriefPlaceSuggestion[] = [];
  for (let i = 0; i < changes.suggestions.length; i++) {
    const item = changes.suggestions[i];
    const name = cleanText(item.name, 'suggestions');
    if (name.length === 0) continue;
    const copy: BriefPlaceSuggestion = { name: name, city: cleanText(item.city, 'suggestions') };
    const topic = cleanText(item.topic, 'suggestions');
    if (topic.length > 0) copy.topic = topic;
    if (item.durationMinutes !== undefined && Number.isInteger(item.durationMinutes) && item.durationMinutes >= BRIEF_MIN_DWELL_MINUTES) {
      copy.durationMinutes = item.durationMinutes;
    }
    suggestions.push(copy);
  }
  next.suggestions = suggestions;
  next.provenance['suggestions'] = origin('user', 'soft');
}

function applyTransfers(next: PlanningBrief, changes: BriefChanges): void {
  if (changes.transfers === undefined) return;
  if (changes.transfers === null) {
    next.transfers = [];
    return;
  }
  const days = briefTotalDays(next);
  const transfers: BriefTransfer[] = [];
  for (let i = 0; i < changes.transfers.length; i++) {
    const item = changes.transfers[i];
    const fromCity = cleanText(item.fromCity, 'transfers');
    const toCity = cleanText(item.toCity, 'transfers');
    const dayIndex = optionalDay(item.dayIndex, days, 'transfers');
    if (fromCity.length === 0 || toCity.length === 0 || dayIndex === undefined) {
      throw new BriefChangeError('transfers', '跨城交通需要写明出发城市、到达城市和第几天');
    }
    const copy: BriefTransfer = { fromCity: fromCity, toCity: toCity, dayIndex: dayIndex };
    const startTime = optionalClock(item.startTime, 'transfers');
    if (startTime !== undefined) copy.startTime = startTime;
    if (item.durationMinutes !== undefined && Number.isInteger(item.durationMinutes) && item.durationMinutes > 0) {
      copy.durationMinutes = item.durationMinutes;
    }
    const mode = cleanText(item.mode, 'transfers');
    if (mode.length > 0) copy.mode = mode;
    transfers.push(copy);
  }
  next.transfers = transfers;
  next.provenance['transfers'] = origin('user', 'hard');
}

/**
 * 把一组相关修改一起校验后写入一个版本：任何一项不合法都不写入，避免只应用其中一半。
 * 期望版本与当前版本不一致时返回冲突和最新需求。
 */
function cleanJourneyTime(value: BriefJourneyTime | null, field: string): BriefJourneyTime | undefined {
  if (value === null) return undefined;
  if (!isBriefClock(value.clock)) throw new BriefChangeError(field, '请提供 HH:mm 格式的当地时刻');
  for (const duration of [value.luggageMinutes, value.bufferMinutes]) {
    if (duration !== undefined && (!Number.isInteger(duration) || duration < 0 || duration >= 1440)) {
      throw new BriefChangeError(field, '请用一天内的整分钟说明行李或候乘耗时');
    }
  }
  if ((value.direct !== undefined && typeof value.direct !== 'boolean') || (value.direct && value.luggageMinutes)) {
    throw new BriefChangeError(field, '请确认是否需要经酒店寄取行李');
  }
  return { clock: value.clock, station: cleanText(value.station, field), mode: cleanText(value.mode, field),
    direct: value.direct, luggageMinutes: value.luggageMinutes, bufferMinutes: value.bufferMinutes };
}

export function applyBriefChanges(brief: PlanningBrief, expectedVersion: number, changes: BriefChanges,
  now: string): BriefUpdateResult {
  if (expectedVersion !== brief.version) {
    return { status: 'rejected', reason: 'version_conflict', brief: brief, field: 'version',
      message: '需求已更新到版本 ' + brief.version.toString() + '，请按最新内容确认' };
  }
  const next = cloneBrief(brief);
  const previousStart = brief.startDate;
  const previousEnd = brief.endDate;
  try {
    if (changes.companions !== undefined) {
      next.companions = changes.companions === null ? '' : cleanText(changes.companions, 'companions');
      next.provenance['companions'] = origin(changes.companions === null ? 'default' : 'user', 'hard');
    }
    applyDates(next, changes);
    applyCities(next, changes);
    // 城市本次没有变化时，日期变化才需要按原停留天数重新分配城市段。
    if (changes.cities === undefined && next.cityInputs.length > 0 &&
      (next.startDate !== previousStart || next.endDate !== previousEnd)) {
      reallocateCities(next, previousStart, previousEnd);
    }
    applyWindow(next, changes);
    applyMustVisit(next, changes);
    applySuggestions(next, changes);
    applyTransfers(next, changes);
    if (changes.pendingJourneyMode !== undefined) next.pendingJourneyMode = changes.pendingJourneyMode;
    if (changes.arrival !== undefined) {
      next.arrival = cleanJourneyTime(changes.arrival, 'arrival');
      if (next.arrival !== undefined && !next.arrival.mode) next.arrival.mode = next.pendingJourneyMode;
    }
    if (changes.departure !== undefined) {
      next.departure = cleanJourneyTime(changes.departure, 'departure');
      if (next.departure !== undefined && !next.departure.mode) next.departure.mode = next.pendingJourneyMode;
    }
    if (hasJourneyTime(next.arrival) && hasJourneyTime(next.departure)) next.pendingJourneyMode = undefined;
    if (next.arrival !== undefined && next.departure !== undefined && next.startDate !== '' &&
      next.startDate === next.endDate && next.arrival.clock >= next.departure.clock) {
      throw new BriefChangeError('departure', '当天返程时间需晚于抵达时间');
    }
    if (changes.hotels !== undefined) {
      next.hotels = (changes.hotels ?? []).map((hotel: BriefHotel): BriefHotel => {
        const city = cleanText(hotel.city, 'hotels');
        const name = cleanText(hotel.name, 'hotels');
        const address = cleanText(hotel.address, 'hotels');
        const checkIn = cleanText(hotel.checkIn, 'hotels');
        const checkOut = cleanText(hotel.checkOut, 'hotels');
        if ((!name && !address) || (checkIn && !isBriefDate(checkIn)) || (checkOut && !isBriefDate(checkOut)) ||
          (checkIn && checkOut && checkIn >= checkOut)) {
          throw new BriefChangeError('hotels', '请提供住宿名称或地址，并检查已填写的入住退房日期');
        }
        return { city, name: name || address, address, checkIn, checkOut };
      });
    }
    if (changes.title !== undefined) next.title = changes.title === null ? '' : cleanText(changes.title, 'title');
    if (changes.decisions !== undefined) next.decisions = cleanList(changes.decisions ?? [], 'decisions');
    if (changes.pending !== undefined) next.pending = cleanList(changes.pending ?? [], 'pending');
    if (changes.interests !== undefined) {
      next.interests = cleanList(changes.interests === null ? [] : changes.interests, 'interests');
      next.provenance['interests'] = origin(changes.interests === null ? 'default' : 'user', 'soft');
    }
    if (changes.avoid !== undefined) {
      next.avoid = cleanList(changes.avoid === null ? [] : changes.avoid, 'avoid');
      next.provenance['avoid'] = origin(changes.avoid === null ? 'default' : 'user', 'hard');
    }
    if (changes.pace !== undefined) {
      if (changes.pace === null) {
        next.pace = BRIEF_DEFAULT_PACE;
        next.provenance['pace'] = origin('default', 'soft');
      } else {
        if (BRIEF_PACES.indexOf(changes.pace as BriefPace) < 0) throw new BriefChangeError('pace', '节奏只能是 relaxed、balanced 或 packed');
        next.pace = changes.pace as BriefPace;
        next.provenance['pace'] = origin('user', 'soft');
      }
    }
    if (changes.transport !== undefined) {
      if (changes.transport === null) {
        next.transport = BRIEF_DEFAULT_TRANSPORT;
        next.provenance['transport'] = origin('default', 'soft');
      } else {
        if (BRIEF_TRANSPORTS.indexOf(changes.transport as BriefTransport) < 0) {
          throw new BriefChangeError('transport', '交通方式只能是 walk、public、taxi 或 mixed');
        }
        next.transport = changes.transport as BriefTransport;
        next.provenance['transport'] = origin('user', 'soft');
      }
    }
    if (changes.dailyWalkLimitMeters !== undefined) {
      const limit = changes.dailyWalkLimitMeters;
      if (limit !== null && (!Number.isInteger(limit) || limit < 0)) {
        throw new BriefChangeError('dailyWalkLimitMeters', '每日步行上限请填写非负整数米数');
      }
      next.dailyWalkLimitMeters = limit ?? undefined;
      next.provenance['dailyWalkLimitMeters'] = origin(limit === null ? 'default' : 'user', 'hard');
    }
    if (changes.restWindow !== undefined) {
      const rest = changes.restWindow;
      if (rest !== null && (!isBriefClock(rest.startTime) || !isBriefClock(rest.endTime) || rest.startTime >= rest.endTime)) {
        throw new BriefChangeError('restWindow', '请说明每天休息的起止时间，结束需晚于开始');
      }
      next.restWindow = rest === null ? undefined : { ...rest };
      next.provenance['restWindow'] = origin(rest === null ? 'default' : 'user', 'hard');
    }
    if (changes.budgetCny !== undefined) {
      if (changes.budgetCny === null) {
        next.budgetCny = 0;
        next.provenance['budgetCny'] = origin('default', 'hard');
      } else {
        if (typeof changes.budgetCny !== 'number' || !Number.isFinite(changes.budgetCny) || changes.budgetCny <= 0 ||
          changes.budgetCny > BRIEF_MAX_BUDGET_CNY) throw new BriefChangeError('budgetCny', '预算需要是大于 0 的金额（元）');
        next.budgetCny = Math.round(changes.budgetCny);
        next.provenance['budgetCny'] = origin('user', 'hard');
      }
    }
    recompute(next, now);
    next.version = brief.version + 1;
  } catch (error) {
    if (error instanceof BriefChangeError) {
      return { status: 'rejected', reason: 'invalid', brief: brief, field: error.field, message: error.message };
    }
    throw error as Error;
  }
  return { status: 'updated', brief: next };
}

const PREFERENCE_FIELDS: string[][] = [['activity_start', 'windowStart'], ['activity_end', 'windowEnd'],
  ['pace', 'pace'], ['transport', 'transport'], ['interests', 'interests'], ['avoid', 'avoid']];

function preferenceField(key: string): string {
  for (let i = 0; i < PREFERENCE_FIELDS.length; i++) {
    if (PREFERENCE_FIELDS[i][0] === key) return PREFERENCE_FIELDS[i][1];
  }
  return '';
}

function briefFieldValue(brief: PlanningBrief, field: string): string {
  if (field === 'windowStart') return brief.window.startTime;
  if (field === 'windowEnd') return brief.window.endTime;
  if (field === 'pace') return brief.pace;
  if (field === 'interests') return brief.interests.join('、');
  if (field === 'avoid') return brief.avoid.join('、');
  return brief.transport;
}

function setBriefFieldValue(brief: PlanningBrief, field: string, value: string): boolean {
  if (field === 'windowStart' && isBriefClock(value) && value < brief.window.endTime) {
    brief.window.startTime = value;
    return true;
  }
  if (field === 'windowEnd' && isBriefClock(value) && value > brief.window.startTime) {
    brief.window.endTime = value;
    return true;
  }
  if (field === 'pace' && BRIEF_PACES.indexOf(value as BriefPace) >= 0 && brief.pace !== value) {
    brief.pace = value as BriefPace;
    return true;
  }
  if (field === 'interests' || field === 'avoid') {
    const values = value.split(/[、，,]/).map((item: string): string => item.trim().slice(0, BRIEF_TEXT_LIMIT))
      .filter((item: string): boolean => item.length > 0).slice(0, BRIEF_MAX_LIST);
    if (briefFieldValue(brief, field) === values.join('、')) return false;
    if (field === 'interests') brief.interests = values;
    else brief.avoid = values;
    return true;
  }
  if (field === 'transport' && BRIEF_TRANSPORTS.indexOf(value as BriefTransport) >= 0 && brief.transport !== value) {
    brief.transport = value as BriefTransport;
    return true;
  }
  return false;
}

function preferenceOriginKey(field: string): string {
  return field === 'windowStart' || field === 'windowEnd' ? 'window' : field;
}

/**
 * 用用户确认的长期偏好补齐尚未由用户填写的字段；用户本次明确要求优先。
 * 记录本次采用的偏好及是否被当次覆盖，供确认卡展示。
 */
export function applyBriefPreferences(brief: PlanningBrief, preferences: TravelPreference[], now: string): PlanningBrief {
  const next = cloneBrief(brief);
  const used: BriefPreferenceUse[] = [];
  let changed = false;
  for (let i = 0; i < preferences.length; i++) {
    const preference = preferences[i];
    const field = preferenceField(preference.key);
    if (field === '' || preference.value === undefined) continue;
    const originKey = preferenceOriginKey(field);
    const current = next.provenance[originKey];
    const userValue = current !== undefined && current.source === 'user';
    if (userValue) {
      // 用户本次给出的值与偏好不同才算覆盖；相同时沿用偏好依据。
      used.push({ memoryId: preference.memoryId, field: field, value: preference.value,
        overridden: briefFieldValue(next, field) !== preference.value });
      continue;
    }
    if (setBriefFieldValue(next, field, preference.value)) changed = true;
    // 字段当前值来自这条偏好（本次填入或此前已采用）时都记为已采用，没有被当次覆盖。
    if (briefFieldValue(next, field) === preference.value) {
      next.provenance[originKey] = origin('preference', originKey === 'window' || originKey === 'avoid' ? 'hard' : 'soft');
      used.push({ memoryId: preference.memoryId, field: field, value: preference.value, overridden: false });
    }
  }
  next.preferencesUsed = used;
  next.updatedAt = now;
  if (changed) next.version = brief.version + 1;
  return next;
}
