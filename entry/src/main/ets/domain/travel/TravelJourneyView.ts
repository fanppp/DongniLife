// 首页旅程区与攻略页的只读视图（docs/superpowers/specs/2026-12-14-travel-planning-design.md §7）。
// 把需求、任务、攻略和修订草稿整理成页面直接展示的结构；这里只有纯函数，不依赖平台。

import type { PlanningBrief, BriefCitySegment } from './PlanningBrief';
import { briefDayCount } from './PlanningBrief';
import { travelTrip, tripNotes } from './TravelTrip';
import type { TripPlan, TripPlanDay, TripRouteOption, TripStep, TripStepInput, TripStepRoute } from './TripPlan';
import { isEmptyPlannerDraft } from './TripPlan';
import type { TravelTaskRecord } from './TravelTask';
import { travelTaskActive, travelTaskProgressLabel } from './TravelTask';
import { travelBriefSummaryLines, travelBriefTitle, travelDateLabel, travelPlanCostLine, travelStepClockRange } from './TravelText';

/** 旅程在首页呈现的状态。 */
export type TravelJourneyState = 'collecting' | 'queued' | 'running' | 'waiting_input' | 'failed' | 'draft' | 'confirmed' | 'cancelled';

export interface TravelJourneyStepView {
  skipped?: boolean;
  id: string;
  date: string;
  clock: string;
  title: string;
  kind: string;
  required: boolean;
  completed: boolean;
  endsAt?: string;
}

/** 首页“我的旅程”里的一条旅程：需求、规划进度和攻略步骤合在一起展示。 */
export interface TravelJourneyView {
  /** 需求编号；没有关联需求的存量攻略使用“plan:”加攻略编号。 */
  id: string;
  briefId: string;
  notes?: string;
  planId: string;
  planRevision?: number;
  activeVisits?: TravelJourneyStepView[];
  taskId: string;
  title: string;
  cities: string[];
  dateText: string;
  state: TravelJourneyState;
  /** 进度、等待补充或失败原因的说明。 */
  detail: string;
  /** 全量步骤，按日期和时间排序。 */
  steps: TravelJourneyStepView[];
  updatedAt: string;
}

export interface TravelPlanStepPageView {
  canFlag?: boolean;
  skipped?: boolean;
  locked?: boolean;
  id: string;
  title: string;
  kind: string;
  clock: string;
  required: boolean;
  completed: boolean;
  routeHeading?: string;
  routeChoices?: string[];
  /** 地址、停留时间、费用、依据和预约线索。 */
  lines: string[];
  /** 有具体地图地点时，可以在高德查看。 */
  canOpenMap: boolean;
  mapKeyword: string;
  mapCity: string;
}

export interface TravelPlanDayPageView {
  date: string;
  label: string;
  city: string;
  weather: string;
  transport: string;
  costText: string;
  arrivalNote?: string;
  departureNote?: string;
  /** 根据当天天气给出的出行提示。 */
  advice: string;
  steps: TravelPlanStepPageView[];
}

/** 攻略页的完整内容：当前生效的版本，或等待确认的修订草稿。 */
export interface TravelPlanPageView {
  canUndo?: boolean;
  revisionNotes?: string[];
  planId: string;
  title: string;
  revision: number;
  status: string;
  statusLabel: string;
  canConfirm?: boolean;
  dateText: string;
  cities: string[];
  costText: string;
  notes: string[];
  days: TravelPlanDayPageView[];
  /** 存在等待确认的修订，页面展示的是修订草稿。 */
  pendingRevision: boolean;
}

const JOURNEY_STATE_LABELS: Record<string, string> = {
  collecting: '待完善', queued: '排队中', running: '规划中', waiting_input: '待补充', failed: '规划失败',
  draft: '待确认', confirmed: '已生效', cancelled: '已取消'
};
const PLAN_STATUS_LABELS: Record<string, string> = { draft: '草稿待确认', confirmed: '已生效', cancelled: '已取消' };
/** 路线说明里使用的交通方式简称。 */
const ROUTE_MODE_LABELS: Record<string, string> = { walk: '步行', public: '公交', metro: '含地铁', bus: '公交',
  taxi: '打车', mixed: '交通待核验', drive: '自驾' };
const ROUTE_MODE_FALLBACK: string = '交通待核验';
const METERS_PER_KILOMETER: number = 1000;
const KILOMETER_DECIMALS: number = 1;
/** 跨城交通排在每天的最前面。 */
const TRANSFER_KIND: string = 'transfer';
const RESERVATION_KIND: string = 'reservation';
/** 已取消的攻略不在首页旅程区展示。 */
const CANCELLED_STATUS: string = 'cancelled';
/** 没有关联需求的存量攻略使用的旅程编号前缀和默认标题。 */
const LEGACY_JOURNEY_ID_PREFIX: string = 'plan:';
const LEGACY_JOURNEY_TITLE: string = '旅行攻略';

function dateRangeText(startDate: string, endDate: string): string {
  if (startDate.length === 0 || endDate.length === 0) return '日期待定';
  return travelDateLabel(startDate) + ' 出发，' + travelDateLabel(endDate) + ' 返程，共 ' +
    briefDayCount(startDate, endDate).toString() + ' 天';
}

function journeySteps(plan: TripPlan | null): TravelJourneyStepView[] {
  const steps: TravelJourneyStepView[] = [];
  if (plan === null) return steps;
  for (let i = 0; i < plan.steps.length; i++) {
    const step: TripStep = plan.steps[i];
    steps.push({ id: step.id, date: step.date, clock: travelStepClockRange(step), title: step.title, kind: step.kind,
      required: step.required === true, completed: step.completed, skipped: step.skipped, endsAt: step.endsAt });
  }
  return steps;
}

/** 路上的方式、耗时、距离和费用；估算方式写明是地图结果还是粗估。 */
function routeText(route: TripStepRoute): string {
  const kilometers = (route.meters / METERS_PER_KILOMETER).toFixed(KILOMETER_DECIMALS);
  const parts: string[] = [ROUTE_MODE_LABELS[route.mode] ?? ROUTE_MODE_FALLBACK, '约 ' + route.minutes.toString() + ' 分钟',
    kilometers + ' 公里', route.exact ? '地图估算' : '按直线距离粗估'];
  if (route.costCny !== undefined) parts.push('约 ' + route.costCny.toString() + ' 元');
  return '路线：' + parts.join('，');
}

function costText(step: TripStepInput): string {
  if (step.kind === 'meal' && step.poiId !== undefined && step.costState === 'pending') return '人均消费待核实';
  if (step.estimatedCny === undefined) return '费用待核验';
  return step.costState === 'pending' ? '费用约 ' + step.estimatedCny.toString() + ' 元（待核验）' :
    '费用约 ' + step.estimatedCny.toString() + ' 元';
}

function hasMapPlace(step: TripStepInput): boolean {
  return (step.poiId ?? '').length > 0 || (step.address ?? '').length > 0;
}

function stepLines(step: TripStepInput): string[] {
  const lines: string[] = [];
  if (step.kind === TRANSFER_KIND) {
    lines.push(step.startsAt === undefined ? '跨城交通，车次和时间待确认' :
      '跨城交通，' + travelStepClockRange(step) + ' 出发');
    if (step.description !== undefined && step.description.length > 0) lines.push('方式：' + step.description);
  }
  if (step.address !== undefined && step.address.length > 0) lines.push(step.address);
  if (step.bookingState === 'confirmed') lines.push('用户已确认预约');
  else if (step.bookingState === 'required') lines.push('需预约，请提前核实余票');
  else if (step.bookingState === 'unavailable') lines.push('预约不可用');
  else if (step.kind === RESERVATION_KIND) lines.push('预约线索，请以官方渠道的预约规则为准');
  else if (step.bookingState === 'unknown') lines.push('预约要求待核实');
  if (step.factSource) lines.push(step.factSource);
  if (step.bookingState !== undefined && !step.openingNote) lines.push('开放时间待核实');
  if (step.kind !== TRANSFER_KIND) {
    if (step.durationMinutes !== undefined) lines.push('建议停留 ' + step.durationMinutes.toString() + ' 分钟');
    lines.push(costText(step));
    // 高德给出的评分和开放时间，方便用户判断值不值得去、会不会白跑一趟。
    if (step.rating !== undefined) lines.push('高德评分 ' + step.rating.toFixed(1));
    if (step.openingNote !== undefined) lines.push(step.openingNote);
  }
  if (step.basis !== undefined && step.basis.length > 0) lines.push('依据：' + step.basis);
  return lines;
}

function stepPageView(step: TripStep): TravelPlanStepPageView {
  const openable = hasMapPlace(step);
  const route = step.route;
  const options = route?.options ?? [];
  const routeChoices = options.map((option: TripRouteOption, index: number): string =>
    (index === 0 ? '推荐 · ' : '') + (ROUTE_MODE_LABELS[option.mode] ?? ROUTE_MODE_FALLBACK) + ' · ' +
    option.minutes.toString() + ' 分钟 · ' +
    (option.costCny === undefined ? '费用待核验' : option.costCny.toString() + ' 元') +
    ((option.instructions?.length ?? 0) > 0 ? '\n' + option.instructions?.join('\n') : ''));
  return { id: step.id, title: step.title, kind: step.kind, clock: travelStepClockRange(step), required: step.required === true,
    canFlag: step.kind === 'visit' && !step.completed && step.bookingState !== 'confirmed',
    skipped: step.skipped, locked: step.locked,
    completed: step.completed, lines: stepLines(step), canOpenMap: openable, mapKeyword: openable ? step.title : '',
    mapCity: step.city, routeHeading: route?.fromName ? '从 ' + route.fromName + ' 出发' : undefined,
    routeChoices: route !== undefined && options.length === 0 ? [routeText(route)] : routeChoices };
}

export function upcomingJourneyVisit(journey: TravelJourneyView, today: string, now: number): TravelJourneyStepView | undefined {
  return journey.activeVisits?.filter((step: TravelJourneyStepView): boolean => !step.completed && !step.skipped && step.date === today &&
    (step.endsAt === undefined || Date.parse(step.endsAt) > now))
    .sort((a: TravelJourneyStepView, b: TravelJourneyStepView): number => a.clock.localeCompare(b.clock))[0];
}

function dayCostText(day: TripPlanDay | undefined): string {
  if (day === undefined || (day.costCny === 0 && day.pendingCosts === 0)) return '';
  let text = '已知费用 ' + day.costCny.toString() + ' 元';
  if (day.pendingCosts > 0) text += '，另有 ' + day.pendingCosts.toString() + ' 项待核验';
  return text;
}

function dayPageViews(plan: TripPlan): TravelPlanDayPageView[] {
  const dates: string[] = [];
  for (let i = 0; i < plan.steps.length; i++) {
    if (dates.indexOf(plan.steps[i].date) < 0) dates.push(plan.steps[i].date);
  }
  if (plan.days !== undefined) {
    for (let i = 0; i < plan.days.length; i++) {
      if (dates.indexOf(plan.days[i].date) < 0) dates.push(plan.days[i].date);
    }
  }
  dates.sort();
  const days: TravelPlanDayPageView[] = [];
  for (let i = 0; i < dates.length; i++) {
    const date = dates[i];
    const day = plan.days === undefined ? undefined : plan.days.find((item: TripPlanDay): boolean => item.date === date);
    const steps = plan.steps.filter((step: TripStep): boolean => step.date === date)
      .sort((a: TripStep, b: TripStep): number => Number(b.kind === TRANSFER_KIND) - Number(a.kind === TRANSFER_KIND) ||
        (a.startsAt ?? '').localeCompare(b.startsAt ?? ''));
    const mapped: TravelPlanStepPageView[] = [];
    for (let s = 0; s < steps.length; s++) mapped.push(stepPageView(steps[s]));
    days.push({ date: date, label: travelDateLabel(date), city: day?.city ?? steps[0]?.city ?? '',
      weather: day?.weather && day.weather !== '暂无当日预报' ? day.weather : '天气待更新',
      transport: day?.transport ?? '', costText: dayCostText(day),
      advice: day?.advice?.startsWith('暂无当日预报') === true ? '' : day?.advice ?? '', steps: mapped,
      arrivalNote: day?.arrivalNote, departureNote: day?.departureNote });
  }
  return days;
}

/** 攻略页视图：有待确认的修订时展示修订草稿，否则展示当前版本。 */
export function travelPlanPageView(plan: TripPlan, pendingDraft: TripPlan | null): TravelPlanPageView {
  const shown = pendingDraft ?? plan;
  const cities: string[] = [];
  for (let i = 0; i < shown.stays.length; i++) {
    if (cities.indexOf(shown.stays[i].city) < 0) cities.push(shown.stays[i].city);
  }
  const first = shown.stays[0];
  const last = shown.stays[shown.stays.length - 1];
  return { planId: shown.id, title: shown.title, revision: shown.revision, status: shown.status,
    statusLabel: isEmptyPlannerDraft(shown) ? '需要重新规划' : PLAN_STATUS_LABELS[shown.status] ?? shown.status,
    canConfirm: !isEmptyPlannerDraft(shown),
    dateText: first === undefined ? '日期待定' : travelDateLabel(first.startDate) + ' 至 ' + travelDateLabel(last.endDate),
    cities: cities, costText: travelPlanCostLine(shown), notes: shown.notes ?? [], days: dayPageViews(shown),
    canUndo: shown.status === 'confirmed' && shown.previousPlan !== undefined, revisionNotes: shown.revisionNotes,
    pendingRevision: pendingDraft !== null };
}

/** 规划进行中、等待补充或失败时以任务为准；否则看攻略和修订草稿是否已生成、是否生效。 */
function journeyStateOf(task: TravelTaskRecord | null, plan: TripPlan | null, draft: TripPlan | null): TravelJourneyState {
  if (task !== null && travelTaskActive(task.state)) {
    if (task.state === 'queued') return 'queued';
    return 'running';
  }
  if (task !== null && task.state === 'waiting_input') return 'waiting_input';
  if (task !== null && task.state === 'failed') return 'failed';
  if (draft !== null || (plan !== null && plan.status === 'draft')) return 'draft';
  if (plan !== null && plan.status === 'confirmed') return 'confirmed';
  return 'collecting';
}

/** 没有规划任务的存量攻略：草稿待确认，其余按已生效展示。 */
function legacyJourneyStateOf(plan: TripPlan): TravelJourneyState {
  if (plan.status === 'draft') return 'draft';
  return 'confirmed';
}

function journeyDetailOf(brief: PlanningBrief, task: TravelTaskRecord | null, plan: TripPlan | null,
  draft: TripPlan | null): string {
  if (task !== null && travelTaskActive(task.state)) return travelTaskProgressLabel(task);
  if (task !== null && task.state === 'waiting_input') {
    return task.waitingFor.map((item): string => item.message).join('；');
  }
  if (task !== null && task.state === 'failed') return task.error;
  if (draft !== null) return '修订草稿待确认，原版本仍在使用';
  if (plan !== null && plan.status === 'draft') return '攻略草稿待确认';
  if (plan !== null && plan.status === 'confirmed') return '攻略已生效';
  if (brief.status === 'ready') return '需求已齐全，确认后开始规划';
  return travelBriefSummaryLines(brief)[0] ?? '';
}

/**
 * 把当前账号的需求、任务、攻略和修订草稿合并成首页的旅程列表，最近更新的排在前面。
 * 已取消的攻略不展示；规划被取消后，旅程回到可以继续补充的状态。
 */
export function travelJourneyViews(briefs: PlanningBrief[], tasks: TravelTaskRecord[], plans: TripPlan[],
  draftOf: (planId: string) => TripPlan | null, includeCancelled = false): TravelJourneyView[] {
  const journeys: TravelJourneyView[] = [];
  const coveredPlanIds: string[] = [];
  for (let i = 0; i < briefs.length; i++) {
    const brief = briefs[i];
    // 已取消的攻略不再展示，需求本身保留，用户可以继续补充后重新规划。
    const plan = plans.find((item: TripPlan): boolean => item.briefId === brief.id || item.id === brief.planId) ?? null;
    if (plan?.status === 'deleted' || (plan?.status === CANCELLED_STATUS && !includeCancelled)) continue;
    if (plan !== null) coveredPlanIds.push(plan.id);
    const draft = plan === null || plan.status === CANCELLED_STATUS ? null : draftOf(plan.id);
    const task = tasks.filter((item: TravelTaskRecord): boolean => item.briefId === brief.id)
      .sort((a: TravelTaskRecord, b: TravelTaskRecord): number => b.updatedAt.localeCompare(a.updatedAt))[0] ?? null;
    if (plan === null && task?.dismissed === true && task.confirmedVersion === brief.version) continue;
    const updatedAt = task !== null && task.updatedAt.localeCompare(brief.updatedAt) > 0 ? task.updatedAt : brief.updatedAt;
    const trip = travelTrip(brief);
    journeys.push({ id: trip.tripId, notes: tripNotes(trip).join('\n'), briefId: brief.id, planId: plan?.id ?? brief.planId, taskId: task?.taskId ?? '',
      planRevision: (draft ?? plan)?.revision,
      activeVisits: plan?.status === 'confirmed' ? journeySteps(plan).filter((step: TravelJourneyStepView): boolean => step.kind === 'visit') : [],
      title: (draft ?? plan)?.title || travelBriefTitle(brief), cities: brief.cities.map((segment: BriefCitySegment): string => segment.city),
      dateText: dateRangeText(brief.startDate, brief.endDate),
      state: plan?.status === CANCELLED_STATUS ? 'cancelled' : journeyStateOf(task, plan, draft),
      detail: journeyDetailOf(brief, task, plan, draft), steps: journeySteps(draft ?? plan), updatedAt: updatedAt });
  }
  // 没有关联需求的存量攻略：直接按攻略状态展示。
  for (let i = 0; i < plans.length; i++) {
    const plan = plans[i];
    if (plan.briefId !== undefined || coveredPlanIds.indexOf(plan.id) >= 0 ||
      (plan.status === CANCELLED_STATUS && !includeCancelled) || plan.status === 'deleted') continue;
    const first = plan.stays[0];
    const last = plan.stays[plan.stays.length - 1];
    journeys.push({ id: LEGACY_JOURNEY_ID_PREFIX + plan.id, briefId: '', planId: plan.id, taskId: '',
      title: plan.title.length > 0 ? plan.title : LEGACY_JOURNEY_TITLE,
      cities: plan.stays.map((stay): string => stay.city),
      dateText: dateRangeText(first?.startDate ?? '', last?.endDate ?? ''),
      planRevision: plan.revision, state: plan.status === CANCELLED_STATUS ? 'cancelled' : legacyJourneyStateOf(plan),
      activeVisits: plan.status === 'confirmed' ? journeySteps(plan).filter((step: TravelJourneyStepView): boolean => step.kind === 'visit') : [],
      detail: PLAN_STATUS_LABELS[plan.status] ?? plan.status,
      steps: journeySteps(plan), updatedAt: '' });
  }
  journeys.sort((a: TravelJourneyView, b: TravelJourneyView): number => b.updatedAt.localeCompare(a.updatedAt));
  return journeys;
}

export function travelJourneyStateLabel(state: TravelJourneyState): string {
  return JOURNEY_STATE_LABELS[state] ?? state;
}
