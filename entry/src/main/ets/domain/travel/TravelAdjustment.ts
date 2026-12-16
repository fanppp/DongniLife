import type { TripPlan, TripStep, TripPlanDay } from './TripPlan';
import { cloneTripPlan, tripKnownCostCny, tripPendingCostCount, isValidTripDate } from './TripPlan';
import type { TravelMapPort } from './TravelPlanningPipeline';
import type { TravelPlace } from './TripScheduler';
import { travelMinutes } from './TripScheduler';

export interface TravelAdjustment {
  action: 'reduce' | 'delay' | 'undo';
  date?: string;
  time?: string;
  location?: string;
  reason?: string;
  stepId?: string;
}

const MINUTE = 60000;
const CHINA = 480 * MINUTE;

function local(at: number): string {
  return new Date(at + CHINA).toISOString().slice(0, 19) + '+08:00';
}

function start(step: TripStep): number {
  return Date.parse(step.startsAt ?? step.date + 'T00:00:00+08:00');
}

function end(step: TripStep): number {
  return step.endsAt ? Date.parse(step.endsAt) : start(step) + (step.durationMinutes ?? 0) * MINUTE;
}

function fixed(step: TripStep): boolean {
  return step.completed || step.skipped === true || step.locked === true || step.kind === 'reservation' ||
    step.bookingState === 'confirmed' || step.kind === 'transfer' || step.kind === 'stay';
}

function clock(step: TripStep): string {
  return step.startsAt?.slice(11, 16) ?? '时间待定';
}

function place(step: TripStep): TravelPlace | undefined {
  if (step.latitude === undefined || step.longitude === undefined) return undefined;
  return { key: step.poiId ?? step.id, city: step.city, name: step.title, poiId: step.poiId ?? '',
    latitude: step.latitude, longitude: step.longitude, priority: 'optional', address: step.address ?? '',
    topic: '', basis: '', dwellMinutes: step.durationMinutes ?? 0 };
}

function undo(active: TripPlan, now: number, notes: string[]): TripPlan {
  if (!active.previousPlan) throw new Error('没有可以撤回的上一版');
  const draft = cloneTripPlan(active.previousPlan);
  draft.title = active.title;
  const keep = active.steps.filter((step: TripStep): boolean => fixed(step) || start(step) < now);
  draft.steps = draft.steps.filter((step: TripStep): boolean => start(step) >= now &&
    !keep.some((item: TripStep): boolean => item.id === step.id));
  for (const step of draft.steps) {
    const before = active.steps.find((item: TripStep): boolean => item.id === step.id);
    if (before?.startsAt !== step.startsAt) notes.push(step.date + ' ' + step.title + ' ' +
      (before ? clock(before) : '未安排') + ' → ' + clock(step) + '（撤回调整）');
  }
  for (const step of active.steps) {
    if (!keep.includes(step) && !draft.steps.some((item: TripStep): boolean => item.id === step.id)) {
      notes.push(step.date + ' ' + step.title + ' ' + clock(step) + ' → 取消（撤回调整）');
    }
  }
  if (!notes.length) throw new Error('没有仍可恢复的安排，已过期或已执行的活动不会重排');
  draft.steps = draft.steps.concat(keep).sort((a: TripStep, b: TripStep): number => start(a) - start(b));
  return draft;
}

export function protectTripProgress(active: TripPlan, draft: TripPlan): void {
  for (const step of active.steps) {
    if (!step.completed && !step.skipped && !step.locked && step.kind !== 'reservation' && step.bookingState !== 'confirmed') continue;
    const index = draft.steps.findIndex((item: TripStep): boolean => item.id === step.id);
    const next = draft.steps[index];
    if (!next || next.title !== step.title || next.city !== step.city || next.date !== step.date ||
      next.startsAt !== step.startsAt || next.endsAt !== step.endsAt) {
      throw new Error('调整涉及已执行或锁定的' + step.title + '，请改选其他日期或活动');
    }
    draft.steps[index] = step;
  }
}

export function reviewAdjustment(plan: TripPlan): void {
  let until = 0;
  const ids = new Set<string>();
  for (const step of plan.steps) {
    if (ids.has(step.id)) throw new Error('重复安排了' + step.title + '，请删减或改期');
    ids.add(step.id);
    if (step.completed || step.skipped || !step.startsAt || step.kind === 'alternative') continue;
    if (step.lastEntryAt && start(step) > Date.parse(step.lastEntryAt)) {
      throw new Error(step.title + '已超过最晚入园时间，请改期或减少上一站停留时间');
    }
    if (start(step) < until || (step.opensAt && start(step) < Date.parse(step.opensAt)) ||
      (step.closesAt && end(step) > Date.parse(step.closesAt))) {
      throw new Error(step.title + '时间冲突，请减少前一站或改期，已预约安排将保留');
    }
    until = end(step);
  }
}

export async function adjustTrip(active: TripPlan, request: TravelAdjustment, now: string,
  map: TravelMapPort): Promise<TripPlan> {
  const today = local(Date.parse(now));
  const date = request.date ?? today.slice(0, 10);
  const time = request.time ?? today.slice(11, 16);
  if (!isValidTripDate(date) || !/^([01]\d|2[0-3]):[0-5]\d$/.test(time)) throw new Error('请提供有效的日期和时间');
  const at = Date.parse(date + 'T' + time + ':00+08:00');
  const notes: string[] = [];
  const draft = request.action === 'undo' ? undo(active, Date.parse(now), notes) : cloneTripPlan(active);
  if (request.action !== 'undo') {
    const day = draft.days?.find((item: TripPlanDay): boolean => item.date === date);
    const remaining = draft.steps.filter((step: TripStep): boolean => step.date === date && !step.skipped &&
      !step.completed && step.kind !== 'alternative' && (end(step) > at || start(step) >= at || request.action === 'delay'));
    const urgent = day?.departureNote || remaining.some((step: TripStep): boolean => step.kind === 'transfer');
    if (urgent && !request.location?.trim()) throw new Error('要核对能否赶上返程或换乘，你现在在哪里？');
    let reconnect = -1;
    if (request.action === 'reduce') {
      const index = remaining.findIndex((step: TripStep): boolean => !fixed(step) && !step.required &&
        step.kind === 'visit' && start(step) >= at && (request.stepId ? step.id === request.stepId : clock(step) >= '12:00'));
      if (index < 0) throw new Error('没有可删减的活动，请保留预约或指定另一站');
      const removed = remaining.splice(index, 1)[0];
      draft.steps = draft.steps.filter((step: TripStep): boolean => step.id !== removed.id);
      notes.push(date + ' ' + removed.title + ' ' + clock(removed) + ' → 取消（' + (request.reason || '减少行程') + '）');
      reconnect = index;
    } else if (request.action !== 'delay') throw new Error('请选择减量、迟到调整或撤回');
    let cursor = at;
    for (let i = 0; i < remaining.length; i++) {
      const step = remaining[i];
      let minutes = i > 0 ? step.route?.minutes ?? 0 : 0;
      if (i === reconnect || (i === 0 && request.location)) {
        const from = i > 0 ? place(remaining[i - 1]) : request.location ?
          (await map.searchPlaces(step.city, request.location))[0] : undefined;
        const to = place(step);
        const planned = step.route?.mode ?? 'mixed';
        const mode = ['metro', 'bus', 'transit'].includes(planned) ? 'public' : planned;
        const estimate = from && to ? await map.route(from, to, mode) : null;
        const route = from && to && estimate ? travelMinutes(() => estimate, from, to, mode) : null;
        if (!route && urgent) throw new Error('无法核对接驳时间，请提供更准确的位置或直接前往车站');
        minutes = route?.minutes ?? 0;
        notes.push('新增路程至' + step.title + (route ? '约 ' + minutes + ' 分钟' : '待核实'));
        if (!fixed(step)) {
          step.route = route && from ? { mode: route.mode ?? mode, fromName: from.name, meters: route.meters,
            minutes, exact: route.exact, costCny: route.costCny, options: route.options } : undefined;
          step.estimateState = route ? route.exact ? 'map' : 'rough' : 'pending';
        }
      }
      cursor += minutes * MINUTE;
      if (cursor > start(step) && step.startsAt && (request.action === 'delay' || i >= reconnect)) {
        const finish = cursor + end(step) - start(step);
        if (fixed(step) || local(finish).slice(0, 10) !== date || day?.departureNote) {
          throw new Error('可能赶不上' + step.title + '或返程，请删减前一站或直接前往预约地点');
        }
        notes.push(step.title + ' ' + clock(step) + ' → ' + local(cursor).slice(11, 16) + '（' + (request.reason || '迟到') + '）');
        step.startsAt = local(cursor);
        step.endsAt = local(finish);
      }
      cursor = Math.max(cursor, end(step));
    }
    if (!notes.length) throw new Error('后续时间无需调整');
  }
  reviewAdjustment(draft);
  for (const day of draft.days ?? []) {
    if (request.action !== 'undo' && day.date !== date) continue;
    const items = draft.steps.filter((step: TripStep): boolean => step.date === day.date && !step.skipped);
    day.costCny = tripKnownCostCny(items);
    day.pendingCosts = tripPendingCostCount(items);
  }
  draft.revisionNotes = notes;
  draft.status = 'draft';
  draft.revision = active.revision + 1;
  draft.previousPlan = undefined;
  draft.resultKey = undefined;
  return draft;
}
