import type { PlanningBrief } from './PlanningBrief';

// 同一账号下的档案直接随需求存储，避免任务恢复时重复创建。
export interface TravelTrip {
  tripId: string;
  planId: string;
  companions: string;
  decisions: string[];
  pending: string[];
}

export function travelTrip(brief: PlanningBrief): TravelTrip {
  return { tripId: brief.id, planId: brief.planId, companions: brief.companions,
    decisions: brief.decisions?.slice() ?? [], pending: brief.pending?.slice() ?? [] };
}

export function tripNotes(trip: TravelTrip): string[] {
  const lines: string[] = [];
  if (trip.companions) lines.push('同行：' + trip.companions);
  if (trip.decisions.length) lines.push('已定：' + trip.decisions.join('、'));
  if (trip.pending.length) lines.push('待办：' + trip.pending.join('、'));
  return lines;
}
