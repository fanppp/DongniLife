// 旅游规划里展示给用户的固定文案：枚举值的中文说明、缺项提问和逐日摘要。
// 只依赖领域类型，供规划管线与应用服务共用，避免各处重复书写展示文字。

import type { PlanningBrief, BriefMissingField, BriefCitySegment, BriefDayWindow, BriefHotel } from './PlanningBrief';
import { briefTotalDays } from './PlanningBrief';
import type { TripPlan, TripStepInput } from './TripPlan';
import { tripKnownCostCny, tripPendingCostCount } from './TripPlan';
import type { TravelTaskPhase } from './TravelTask';
import { TRAVEL_TASK_PHASES, travelPhaseLabel } from './TravelTask';

/** 交通方式、节奏与偏好字段的中文名称。 */
export const TRAVEL_TRANSPORT_LABELS: Record<string, string> = { walk: '市内步行', public: '市内公交地铁', taxi: '市内打车',
  mixed: '市内交通按路段推荐', drive: '市内自驾' };
const JOURNEY_MODE_LABELS: Record<string, string> = { flight: '飞机', train: '火车', drive: '自驾' };
export const TRAVEL_PACE_LABELS: Record<string, string> = { relaxed: '宽松', balanced: '适中', packed: '紧凑' };
export const TRAVEL_PREFERENCE_FIELD_LABELS: Record<string, string> = { windowStart: '出发时间', windowEnd: '返回时间',
  pace: '行程节奏', transport: '交通方式' };

/** 缺项时只提问下一项。 */
export const TRAVEL_MISSING_QUESTIONS: Record<string, string> = {
  cities: '想去哪些城市？',
  dates: '哪天出发、玩几天？',
  city_allocation: '每个城市各待几天？',
  journey_times: '首日几点抵达、末日几点返程？请分别说明飞机、火车或自驾。',
  arrival: '首日是坐飞机、火车还是自驾，几点抵达？',
  departure: '末日是坐飞机、火车还是自驾，几点返程出发？'
};

/** 带时区的 ISO 时间里 HH:mm 的位置，例如 2027-04-04T09:00:00+08:00。 */
const CLOCK_TEXT_START: number = 11;
const CLOCK_TEXT_END: number = 16;
/** 本地日期 YYYY-MM-DD 里月份与日期的位置。 */
const DATE_MONTH_START: number = 5;
const DATE_MONTH_END: number = 7;
const DATE_DAY_START: number = 8;
const DATE_DAY_END: number = 10;

export function travelDateLabel(date: string): string {
  if (date.length < DATE_DAY_END) return date;
  return Number(date.substring(DATE_MONTH_START, DATE_MONTH_END)).toString() + ' 月 ' +
    Number(date.substring(DATE_DAY_START, DATE_DAY_END)).toString() + ' 日';
}

export function travelClockText(isoTime: string): string {
  return isoTime.slice(CLOCK_TEXT_START, CLOCK_TEXT_END);
}

export function travelStepClockRange(step: TripStepInput): string {
  if (step.startsAt === undefined) return '时间待定';
  const start = travelClockText(step.startsAt);
  return step.endsAt === undefined ? start : start + '-' + travelClockText(step.endsAt);
}

export function travelMissingQuestion(field: BriefMissingField): string {
  return TRAVEL_MISSING_QUESTIONS[field] ?? '还需要补充一项信息';
}

/** 需求的默认标题：城市加天数；用户或模型给出标题时以给出的为准。 */
export function travelBriefTitle(brief: PlanningBrief): string {
  if (brief.title.trim().length > 0) return brief.title.trim();
  const cities = brief.cities.map((segment: BriefCitySegment): string => segment.city).join('、');
  const days = briefTotalDays(brief);
  return days > 0 ? cities + ' ' + days.toString() + ' 日游' : cities;
}

/** 确认卡上的需求摘要：每行一项，缺项不列出。 */
import { travelTrip, tripNotes } from './TravelTrip';

export function travelBriefSummaryLines(brief: PlanningBrief): string[] {
  const lines: string[] = [];
  const cities = brief.cities.map((segment: BriefCitySegment): string => segment.city).join('、');
  if (cities.length > 0) lines.push('目的地：' + cities);
  if (brief.startDate !== '' && brief.endDate !== '') {
    lines.push('日期：' + travelDateLabel(brief.startDate) + ' 出发，' + travelDateLabel(brief.endDate) + ' 返程，共 ' +
      briefTotalDays(brief).toString() + ' 天');
  }
  const allocation = brief.cities.filter((segment: BriefCitySegment): boolean => segment.startDate !== '')
    .map((segment: BriefCitySegment): string => segment.city + ' ' + travelDateLabel(segment.startDate) + ' 至 ' + travelDateLabel(segment.endDate));
  if (allocation.length > 1) lines.push('停留：' + allocation.join('；'));
  if (brief.arrival !== undefined) lines.push('首日抵达：' + (JOURNEY_MODE_LABELS[brief.arrival.mode ?? ''] ?? '') +
    ' ' + brief.arrival.clock + (brief.arrival.station ? ' ' + brief.arrival.station : ''));
  if (brief.departure !== undefined) lines.push('末日返程：' + (JOURNEY_MODE_LABELS[brief.departure.mode ?? ''] ?? '') +
    ' ' + brief.departure.clock + (brief.departure.station ? ' ' + brief.departure.station : ''));
  const hotels = (brief.hotels ?? []).map((hotel: BriefHotel): string => hotel.name);
  if (hotels.length > 0) lines.push('住宿：' + hotels.join('、'));
  const windowOverrides = brief.dayWindows.map((window: BriefDayWindow): string =>
    '第 ' + window.dayIndex.toString() + ' 天 ' + window.startTime + '-' + window.endTime);
  lines.push('出行时间：' + (windowOverrides.length > 0 ? windowOverrides.join('，') : '每天 ' + brief.window.startTime + '-' + brief.window.endTime));
  lines.push('节奏：' + (TRAVEL_PACE_LABELS[brief.pace] ?? brief.pace) + '；交通：' + (TRAVEL_TRANSPORT_LABELS[brief.transport] ?? brief.transport));
  if (brief.budgetCny > 0) lines.push('预算：' + brief.budgetCny.toString() + ' 元');
  const mustVisit = brief.mustVisit.filter((item): boolean => item.unmatched !== true).map((item): string => item.name);
  if (mustVisit.length > 0) lines.push('必去：' + mustVisit.join('、'));
  if (brief.interests.length > 0) lines.push('兴趣：' + brief.interests.join('、'));
  if (brief.avoid.length > 0) lines.push('回避：' + brief.avoid.join('、'));
  lines.push(...tripNotes(travelTrip(brief)));
  return lines;
}

/** 确认卡上说明本次采用的长期偏好，以及被当次要求覆盖的项。 */
export function travelPreferenceLines(brief: PlanningBrief): string[] {
  const lines: string[] = [];
  for (let i = 0; i < brief.preferencesUsed.length; i++) {
    const used = brief.preferencesUsed[i];
    const label = TRAVEL_PREFERENCE_FIELD_LABELS[used.field] ?? used.field;
    if (used.overridden) lines.push('平时偏好' + label + ' ' + used.value + '，这次按你的要求安排');
    else lines.push('按你的旅行偏好安排' + label + ' ' + used.value);
  }
  return lines;
}

/** 攻略逐日摘要：每天一段，列出跨城、游览、用餐与费用。 */
export function travelPlanLines(plan: TripPlan): string[] {
  const lines: string[] = [];
  const dates: string[] = [];
  for (let i = 0; i < plan.steps.length; i++) {
    if (dates.indexOf(plan.steps[i].date) < 0) dates.push(plan.steps[i].date);
  }
  const days = plan.days ?? [];
  for (let i = 0; i < days.length; i++) {
    if (dates.indexOf(days[i].date) < 0) dates.push(days[i].date);
  }
  dates.sort();
  for (let d = 0; d < dates.length; d++) {
    const date = dates[d];
    const day = days.find((item): boolean => item.date === date);
    const header = travelDateLabel(date) + ' ' + (day?.city ?? '');
    const details = [day?.weather && day.weather !== '暂无当日预报' ? day.weather : '天气待更新', day?.transport ?? '']
      .filter((detail: string): boolean => detail.length > 0 && detail !== '暂无当日预报');
    lines.push([header].concat(details).join('，'));
    if (day?.arrivalNote) lines.push('  抵达 · ' + day.arrivalNote);
    // 出行提示紧跟在当天的天气后面，Agent 转述攻略时会一并带给用户。
    if (day !== undefined && (day.advice ?? '').length > 0 && !(day.advice ?? '').startsWith('暂无当日预报')) {
      lines.push('  提示：' + (day.advice ?? ''));
    }
    const daySteps = plan.steps.filter((step: TripStepInput): boolean => step.date === date);
    for (let s = 0; s < daySteps.length; s++) {
      const step = daySteps[s];
      if (step.kind === 'transfer') lines.push('  跨城：' + step.title);
      else lines.push('  ' + travelStepClockRange(step) + ' ' + step.title + (step.required === true ? '（必去）' : ''));
    }
    if (day?.departureNote) lines.push('  返程 · ' + day.departureNote);
    if (day !== undefined && day.pendingCosts > 0) {
      lines.push('  已知费用 ' + day.costCny.toString() + ' 元，另有 ' + day.pendingCosts.toString() + ' 项待核验');
    }
  }
  return lines;
}

export function travelPlanCostLine(plan: TripPlan): string {
  const pending = tripPendingCostCount(plan.steps);
  const known = tripKnownCostCny(plan.steps);
  return pending > 0 ? '已知费用 ' + known.toString() + ' 元，另有 ' + pending.toString() + ' 项待核验' :
    '预计费用 ' + known.toString() + ' 元';
}

const PHASE_DONE_MARK: string = '✓';
const PHASE_CURRENT_MARK: string = '…';
const PHASE_PENDING_MARK: string = '○';

/** 任务进度：列出全部阶段，标出已完成、进行中和未开始的阶段。 */
export function travelPhaseProgress(current: TravelTaskPhase): string {
  const currentIndex = TRAVEL_TASK_PHASES.indexOf(current);
  return TRAVEL_TASK_PHASES.map((phase: TravelTaskPhase): string => travelPhaseLabel(phase) +
    (phase === current ? PHASE_CURRENT_MARK : TRAVEL_TASK_PHASES.indexOf(phase) < currentIndex ? PHASE_DONE_MARK : PHASE_PENDING_MARK))
    .join('  ');
}
