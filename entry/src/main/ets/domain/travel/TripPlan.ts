// 攻略与步骤模型（docs/superpowers/specs/2026-12-14-travel-planning-design.md §3、§7）。
// 存量单城行程与已有攻略沿用原 ID；读取旧数据时允许缺少需求、来源与路线字段。

/** 一份攻略最多覆盖的城市数。 */
const TRIP_MAX_CITIES: number = 12;
/** 一份攻略最多包含的步骤数。 */
const TRIP_MAX_STEPS: number = 240;
/** 本地日期 YYYY-MM-DD 的字符数。 */
export const TRIP_DATE_LENGTH: number = 10;
/** 金额按分取整，避免浮点误差。 */
const CNY_CENTS_PER_YUAN: number = 100;
/** 推荐下一步时向前看的时长（毫秒）：未来 24 小时内开始的步骤。 */
const NEXT_STEP_HORIZON_MS: number = 24 * 60 * 60 * 1000;
/** 国内行程默认使用的时区偏移。 */
export const TRIP_DEFAULT_TIME_ZONE: string = '+08:00';

import type { BookingState } from './TravelPlaceFacts';

export type TripStepKind = 'transfer' | 'visit' | 'reservation' | 'meal' | 'rest' | 'stay' | 'alternative';
export type TripEstimateState = 'map' | 'rough' | 'pending';

export const TRIP_STEP_KINDS: TripStepKind[] = ['transfer', 'visit', 'reservation', 'meal', 'rest', 'stay', 'alternative'];

export interface TripCityStay {
  city: string;
  startDate: string;
  endDate: string;
}

/** 到达本步骤之前的路段估算：来自地图路线，或按保守时间粗估。 */
export interface TripRouteOption {
  instructions?: string[];
  mode: string;
  minutes: number;
  /** 地图给出的票价或打车费用（元）；没有时省略。 */
  costCny?: number;
}

export interface TripStepRoute extends TripRouteOption {
  meters: number;
  exact: boolean;
  fromName?: string;
  options?: TripRouteOption[];
}

export interface TripStepInput {
  bookingState?: BookingState;
  factSource?: string;
  id: string;
  kind: string;
  city: string;
  date: string;
  title: string;
  startsAt?: string;
  endsAt?: string;
  opensAt?: string;
  closesAt?: string;
  lastEntryAt?: string;
  reservationSource?: string;
  verifiedAt?: string;
  poiId?: string;
  latitude?: number;
  longitude?: number;
  sourceUrl?: string;
  address?: string;
  description?: string;
  durationMinutes?: number;
  estimatedCny?: number;
  route?: TripStepRoute;
  /** 依据：用户必去、兴趣主题或地图结果。 */
  basis?: string;
  topic?: string;
  indoor?: boolean;
  /** 时间与路线的估算状态。 */
  estimateState?: TripEstimateState;
  /** 费用的估算状态；缺少证据时为 pending，表示待核验。 */
  costState?: TripEstimateState;
  required?: boolean;
  /** 高德评分，0 到 5；没有评分时省略。 */
  rating?: number;
  /** 开放时间和闭馆日的说明；高德没有记录时提示出发前确认。 */
  openingNote?: string;
}

export interface TripStep extends TripStepInput {
  completed: boolean;
  skipped?: boolean;
  locked?: boolean;
}

export interface TripPlanDay {
  date: string;
  city: string;
  weather: string;
  transport: string;
  costCny: number;
  pendingCosts: number;
  /** 根据当天天气和温度给出的出行提示。 */
  advice?: string;
  arrivalNote?: string;
  departureNote?: string;
  transportOnly?: boolean;
}

export interface TripGuideDay {
  date: string;
  city: string;
  overview: string;
  transportation: string;
  weather: string;
}

export interface TripGuideSummary {
  days: TripGuideDay[];
  suggestions: string;
  budgetCny?: number;
}

export interface TripPlan {
  /** 仅保留上一版，随账号下的行程一起存取和删除。 */
  previousPlan?: TripPlan;
  revisionNotes?: string[];
  id: string;
  title: string;
  revision: number;
  status: string;
  stays: TripCityStay[];
  steps: TripStep[];
  guide?: TripGuideSummary;
  /** 关联的需求及其确认版本；旧数据可能没有。 */
  briefId?: string;
  briefVersion?: number;
  /** 逐日列表：天气、交通、步骤和费用。 */
  days?: TripPlanDay[];
  /** 待确认修订的版本号；预览期间当前生效版本继续可见。 */
  pendingRevision?: number;
  /** 生成这份草稿的提交键（账号、需求 ID 与确认版本），恢复时用来核对结果。 */
  resultKey?: string;
  source?: string;
  notes?: string[];
}

/** 旧版本留下的空攻略草稿需要重新规划。 */
export function isEmptyPlannerDraft(plan: TripPlan): boolean {
  return plan.source === 'planner' && plan.status === 'draft' &&
    !(plan.days?.length && plan.days.every(day => day.transportOnly)) &&
    !plan.steps.some((step: TripStep): boolean => step.kind === 'visit' || step.kind === 'reservation');
}

/** 跨城步骤的时间与方式；用户未指定时保留待确认步骤。 */
export interface TripTransferDetail {
  fromCity: string;
  toCity: string;
  date: string;
  startsAt?: string;
  durationMinutes?: number;
  mode?: string;
}

export function isValidTripDate(date: string): boolean {
  const instant = Date.parse(date + 'T00:00:00Z');
  return /^\d{4}-\d{2}-\d{2}$/.test(date) && Number.isFinite(instant) &&
    new Date(instant).toISOString().slice(0, TRIP_DATE_LENGTH) === date;
}

function validStepTime(at: string, date: string): boolean {
  return at.slice(0, TRIP_DATE_LENGTH) === date && /T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:\d{2})$/.test(at) &&
    Number.isFinite(Date.parse(at));
}

export function tripTransferKey(fromCity: string, toCity: string, date: string): string {
  return 'transfer:' + fromCity + ':' + toCity + ':' + date;
}

/** 复制一份攻略；步骤逐个复制，避免修改新副本时影响原版本。 */
export function cloneTripPlan(plan: TripPlan): TripPlan {
  const copy: TripPlan = { id: plan.id, title: plan.title, revision: plan.revision, status: plan.status,
    stays: plan.stays.map((stay: TripCityStay): TripCityStay => ({ city: stay.city, startDate: stay.startDate, endDate: stay.endDate })),
    steps: plan.steps.map((step: TripStep): TripStep => ({ id: step.id, kind: step.kind, city: step.city, date: step.date,
      title: step.title, startsAt: step.startsAt, endsAt: step.endsAt, opensAt: step.opensAt, closesAt: step.closesAt,
      lastEntryAt: step.lastEntryAt,
      reservationSource: step.reservationSource, verifiedAt: step.verifiedAt, poiId: step.poiId, latitude: step.latitude,
      bookingState: step.bookingState, factSource: step.factSource,
      longitude: step.longitude, sourceUrl: step.sourceUrl, address: step.address, description: step.description,
      durationMinutes: step.durationMinutes, estimatedCny: step.estimatedCny, route: step.route, basis: step.basis,
      topic: step.topic, indoor: step.indoor, estimateState: step.estimateState, costState: step.costState, required: step.required,
      skipped: step.skipped, locked: step.locked,
      rating: step.rating, openingNote: step.openingNote, completed: step.completed })) };
  if (plan.previousPlan !== undefined) copy.previousPlan = plan.previousPlan;
  if (plan.revisionNotes !== undefined) copy.revisionNotes = plan.revisionNotes.slice();
  if (plan.guide !== undefined) copy.guide = plan.guide;
  if (plan.briefId !== undefined) copy.briefId = plan.briefId;
  if (plan.briefVersion !== undefined) copy.briefVersion = plan.briefVersion;
  if (plan.days !== undefined) copy.days = JSON.parse(JSON.stringify(plan.days)) as TripPlanDay[];
  if (plan.pendingRevision !== undefined) copy.pendingRevision = plan.pendingRevision;
  if (plan.resultKey !== undefined) copy.resultKey = plan.resultKey;
  if (plan.source !== undefined) copy.source = plan.source;
  if (plan.notes !== undefined) copy.notes = plan.notes.slice();
  return copy;
}

/** 把本地日期与 HH:mm 组合成带时区偏移的时间，例如 2027-04-04T10:00:00+08:00。 */
export function tripLocalTime(date: string, clock: string, timeZone: string): string {
  const offset = /^[+-]\d{2}:\d{2}$/.test(timeZone) ? timeZone : TRIP_DEFAULT_TIME_ZONE;
  return date + 'T' + clock + ':00' + offset;
}

export function prepareTripPlan(id: string, title: string, stays: TripCityStay[], inputs: TripStepInput[],
  previous?: TripPlan, transfers: TripTransferDetail[] = []): TripPlan {
  if (!id.trim() || !title.trim() || stays.length < 1 || stays.length > TRIP_MAX_CITIES || inputs.length > TRIP_MAX_STEPS) {
    throw new Error('请检查攻略标题、城市数量和行程步骤');
  }
  const steps: TripStep[] = [];
  const keys = new Set<string>();
  stays.forEach((stay: TripCityStay, index: number): void => {
    if (typeof stay.city !== 'string' || !stay.city.trim() || !isValidTripDate(stay.startDate) ||
      !isValidTripDate(stay.endDate) || stay.endDate < stay.startDate ||
      (index > 0 && stay.startDate < stays[index - 1].endDate)) throw new Error('城市日期顺序不正确');
    if (index === 0 || stay.city === stays[index - 1].city) return;
    const prior = stays[index - 1];
    const key = tripTransferKey(prior.city, stay.city, stay.startDate);
    keys.add(key);
    const old = previous?.steps.find((step: TripStep): boolean => step.id === key);
    const detail = transfers.find((item: TripTransferDetail): boolean =>
      item.fromCity === prior.city && item.toCity === stay.city && item.date === stay.startDate);
    const transfer: TripStep = { id: key, kind: 'transfer', city: stay.city, date: stay.startDate,
      title: prior.city + ' → ' + stay.city + (!detail?.startsAt || !detail.durationMinutes ? '（待确认车次或耗时）' : ''),
      completed: old?.completed ?? false, required: true, estimateState: 'pending' };
    if (detail !== undefined && detail.startsAt !== undefined && validStepTime(detail.startsAt, stay.startDate)) {
      transfer.startsAt = detail.startsAt;
      if (detail.durationMinutes !== undefined) transfer.estimateState = 'map';
    }
    if (detail !== undefined && detail.durationMinutes !== undefined) transfer.durationMinutes = detail.durationMinutes;
    if (detail !== undefined && detail.mode !== undefined) transfer.description = detail.mode;
    steps.push(transfer);
  });
  inputs.forEach((input: TripStepInput): void => {
    if (typeof input.id !== 'string' || !input.id.trim() || keys.has(input.id) ||
      typeof input.title !== 'string' || !input.title.trim() ||
      (input.startsAt !== undefined && (typeof input.startsAt !== 'string' || !validStepTime(input.startsAt, input.date))) ||
      (input.endsAt !== undefined && (typeof input.endsAt !== 'string' || !validStepTime(input.endsAt, input.date))) ||
      !TRIP_STEP_KINDS.includes(input.kind as TripStepKind) ||
      !stays.some((stay: TripCityStay): boolean => stay.city === input.city &&
        isValidTripDate(input.date) && stay.startDate <= input.date && input.date <= stay.endDate)) {
      throw new Error('步骤重复或与城市日期不匹配');
    }
    keys.add(input.id);
    const old = previous?.steps.find((step: TripStep): boolean => step.id === input.id);
    const unchanged = old !== undefined && old.kind === input.kind && old.title === input.title &&
      old.city === input.city && old.date === input.date && old.startsAt === input.startsAt && old.endsAt === input.endsAt &&
      old.poiId === input.poiId && old.latitude === input.latitude && old.longitude === input.longitude &&
      old.opensAt === input.opensAt && old.closesAt === input.closesAt &&
      old.reservationSource === input.reservationSource;
    const step: TripStep = { id: input.id, kind: input.kind, city: input.city, date: input.date, title: input.title,
      startsAt: input.startsAt, endsAt: input.endsAt, opensAt: input.opensAt, closesAt: input.closesAt,
      lastEntryAt: input.lastEntryAt,
      reservationSource: input.reservationSource, verifiedAt: input.verifiedAt,
      bookingState: input.bookingState, factSource: input.factSource,
      poiId: input.poiId, latitude: input.latitude, longitude: input.longitude, sourceUrl: input.sourceUrl,
      address: input.address, description: input.description, durationMinutes: input.durationMinutes,
      estimatedCny: input.estimatedCny, route: input.route, basis: input.basis, topic: input.topic, indoor: input.indoor,
      estimateState: input.estimateState, costState: input.costState, required: input.required,
      rating: input.rating, openingNote: input.openingNote,
      completed: unchanged && (old?.completed ?? false) };
    steps.push(step);
  });
  steps.sort((a: TripStep, b: TripStep): number => a.date.localeCompare(b.date) ||
    Number(b.kind === 'transfer') - Number(a.kind === 'transfer') ||
    (a.startsAt ?? '').localeCompare(b.startsAt ?? ''));
  return { id, title, status: 'draft', revision: (previous?.revision ?? 0) + 1, stays, steps };
}

/** 已知费用小计：地点费用加上路上的票价或打车费用；待核验的费用不计入。 */
export function tripKnownCostCny(steps: TripStepInput[]): number {
  let total = 0;
  for (let i = 0; i < steps.length; i++) {
    const step = steps[i];
    if (step.costState !== 'pending' && step.estimatedCny !== undefined && Number.isFinite(step.estimatedCny)) {
      total += step.estimatedCny;
    }
    if (step.route !== undefined && step.route.costCny !== undefined) total += step.route.costCny;
  }
  return Math.round(total * CNY_CENTS_PER_YUAN) / CNY_CENTS_PER_YUAN;
}

export function tripPendingCostCount(steps: TripStepInput[]): number {
  return steps.filter((step: TripStepInput): boolean =>
    step.kind !== 'transfer' && (step.costState === 'pending' || step.estimatedCny === undefined)).length;
}

export function updateTripStep(plan: TripPlan, revision: number, stepId: string, completed: boolean): TripPlan {
  if (plan.revision !== revision || plan.status !== 'confirmed') throw new Error('行程已更新，请重试');
  const step = plan.steps.find((item: TripStep): boolean => item.id === stepId);
  if (step === undefined) throw new Error('行程步骤已移除');
  step.completed = completed;
  if (completed) step.skipped = false;
  plan.revision++;
  return plan;
}

export function nextTripSteps(plan: TripPlan, now: string): TripStep[] {
  if (plan.status !== 'confirmed') return [];
  const current = Date.parse(now);
  const horizon = current + NEXT_STEP_HORIZON_MS;
  return plan.steps.filter((step: TripStep): boolean => {
    if (step.completed || step.skipped) return false;
    if (step.kind === 'reservation') {
      const checked = Date.parse(step.verifiedAt ?? '');
      const opens = Date.parse(step.opensAt ?? '');
      const closes = Date.parse(step.closesAt ?? '');
      return /^https:\/\//.test(step.reservationSource ?? '') && checked <= current && opens <= horizon &&
        (Number.isFinite(closes) ? closes > current : opens >= current);
    }
    const starts = Date.parse(step.startsAt ?? '');
    return starts >= current && starts <= horizon;
  }).sort((a: TripStep, b: TripStep): number =>
    Number(b.kind === 'reservation') - Number(a.kind === 'reservation') ||
    Number(b.kind === 'transfer') - Number(a.kind === 'transfer') ||
    Date.parse(a.opensAt ?? a.startsAt ?? '') - Date.parse(b.opensAt ?? b.startsAt ?? ''));
}
