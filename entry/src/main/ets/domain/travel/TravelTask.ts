// 旅游规划任务的记录与状态机（docs/superpowers/specs/2026-12-14-travel-planning-design.md §3、§6）。
//   queued -> running -> succeeded | failed | cancelled
//                |
//                +-> waiting_input -> queued
//   queued | waiting_input -> cancelled；failed -> queued（创建新尝试，保留历史）

export type TravelTaskState = 'queued' | 'running' | 'waiting_input' | 'succeeded' | 'failed' | 'cancelled';
/**
 * research：参考攻略推荐地点；places：在高德上核实地点并查天气；routes：估算路线；schedule：排程；
 * check：检查；dining：安排每餐的餐厅；save：保存草稿。
 */
export type TravelTaskPhase = 'research' | 'places' | 'routes' | 'schedule' | 'check' | 'dining' | 'save';
export type TravelTaskEventType = 'queued' | 'attempt_started' | 'phase' | 'waiting_input' | 'succeeded' | 'failed' |
  'cancelled' | 'requeued';
/** plan：按需求生成攻略草稿；revision：在已有攻略上生成修订草稿。 */
export type TravelTaskMode = 'plan' | 'revision';

export const TRAVEL_TASK_PHASES: TravelTaskPhase[] = ['research', 'places', 'routes', 'schedule', 'check', 'dining', 'save'];

const PHASE_LABELS: Record<string, string> = { research: '参考攻略推荐', places: '检索景点', routes: '查询交通路线',
  schedule: '排程', check: '检查', dining: '安排用餐', save: '保存草稿' };

export function travelPhaseLabel(phase: string): string {
  return PHASE_LABELS[phase] ?? phase;
}

export function nextTravelPhase(phase: TravelTaskPhase): TravelTaskPhase | null {
  const index = TRAVEL_TASK_PHASES.indexOf(phase);
  return index < 0 || index >= TRAVEL_TASK_PHASES.length - 1 ? null : TRAVEL_TASK_PHASES[index + 1];
}

export interface TravelWaitingInput {
  field: string;
  message: string;
  date: string;
  items: string[];
}

export interface TravelTaskRecord {
  taskId: string;
  /** 账号归属分区键，由宿主会话提供。 */
  accountKey: string;
  sessionId: string;
  briefId: string;
  planId: string;
  /** 账号、需求 ID 与确认版本构成的提交键，重复点击返回同一任务。 */
  submissionKey: string;
  confirmedVersion: number;
  mode: TravelTaskMode;
  /** 修订所基于的攻略版本；生成新攻略时为 0。 */
  baseRevision: number;
  /** 修订时只重算的日期；为空表示整份攻略。 */
  onlyDates: string[];
  attempt: number;
  state: TravelTaskState;
  phase: TravelTaskPhase;
  /** 已应用的最大事件序号。 */
  seq: number;
  /** 提交时的需求输入指纹，用于判断可复用的候选、天气与路线。 */
  fingerprint: string;
  waitingFor: TravelWaitingInput[];
  error: string;
  dismissed?: boolean;
  resultRevision: number;
  createdAt: string;
  updatedAt: string;
}

export interface TravelTaskEvent {
  taskId: string;
  seq: number;
  type: TravelTaskEventType;
  at: string;
  attempt: number;
  phase?: TravelTaskPhase;
  detail?: string;
}

/** 输入指纹只包含会影响地图查询的字段：城市、日期和交通模式。 */
export function travelInputFingerprint(cities: string[], startDate: string, endDate: string, transport: string): string {
  return cities.join('>') + '|' + startDate + '|' + endDate + '|' + transport;
}

export function travelSubmissionKey(accountKey: string, briefId: string, briefVersion: number): string {
  return accountKey + '|' + briefId + '|' + briefVersion.toString();
}

export function createTravelTask(taskId: string, accountKey: string, sessionId: string, briefId: string, planId: string,
  briefVersion: number, fingerprint: string, now: string, mode: TravelTaskMode = 'plan', baseRevision: number = 0,
  onlyDates: string[] = []): TravelTaskRecord {
  return { taskId: taskId, accountKey: accountKey, sessionId: sessionId, briefId: briefId, planId: planId,
    submissionKey: travelSubmissionKey(accountKey, briefId, briefVersion), confirmedVersion: briefVersion,
    mode: mode, baseRevision: baseRevision, onlyDates: onlyDates.slice(), attempt: 1,
    state: 'queued', phase: TRAVEL_TASK_PHASES[0], seq: 0, fingerprint: fingerprint, waitingFor: [], error: '', resultRevision: 0,
    createdAt: now, updatedAt: now };
}

export function canCancelTravelTask(state: TravelTaskState): boolean {
  return state === 'queued' || state === 'waiting_input' || state === 'running';
}

export function canRetryTravelTask(state: TravelTaskState): boolean {
  return state === 'failed';
}

export function travelTaskActive(state: TravelTaskState): boolean {
  return state === 'queued' || state === 'running';
}

function cloneTask(record: TravelTaskRecord): TravelTaskRecord {
  return { taskId: record.taskId, accountKey: record.accountKey, sessionId: record.sessionId, briefId: record.briefId,
    planId: record.planId, submissionKey: record.submissionKey, confirmedVersion: record.confirmedVersion,
    mode: record.mode, baseRevision: record.baseRevision, onlyDates: record.onlyDates.slice(), attempt: record.attempt,
    state: record.state, phase: record.phase, seq: record.seq, fingerprint: record.fingerprint,
    waitingFor: record.waitingFor.map((item: TravelWaitingInput): TravelWaitingInput => ({ field: item.field, message: item.message,
      date: item.date, items: item.items.slice() })),
    error: record.error, resultRevision: record.resultRevision, createdAt: record.createdAt, updatedAt: record.updatedAt };
}

/**
 * 按序号归并事件：先取持久事件，再并入实时事件，重复序号只保留先到的一条。
 */
export function mergeTravelTaskEvents(persisted: TravelTaskEvent[], live: TravelTaskEvent[],
  afterSequence: number): TravelTaskEvent[] {
  const seen = new Set<number>();
  const merged: TravelTaskEvent[] = [];
  const accept = (events: TravelTaskEvent[]): void => {
    for (let i = 0; i < events.length; i++) {
      const event = events[i];
      if (event.seq <= afterSequence || seen.has(event.seq)) continue;
      seen.add(event.seq);
      merged.push(event);
    }
  };
  accept(persisted);
  accept(live);
  return merged.sort((a: TravelTaskEvent, b: TravelTaskEvent): number => a.seq - b.seq);
}

interface WaitingInputProbe { field?: string; message?: string; date?: string; items?: string[]; }

/** 等待补充的内容随事件保存，回放事件时可以还原。 */
export function travelWaitingInputJson(items: TravelWaitingInput[]): string {
  return JSON.stringify(items.map((item: TravelWaitingInput): WaitingInputProbe => ({ field: item.field, message: item.message,
    date: item.date, items: item.items })));
}

/** 等待内容的指纹：用来发现规划在补充或修改之后仍停在同一处。 */
export function travelWaitingSignature(items: TravelWaitingInput[]): string {
  return items.map((item: TravelWaitingInput): string => item.field + '|' + item.message).sort().join('\n');
}

export function parseTravelWaitingInput(text: string | undefined): TravelWaitingInput[] {
  const result: TravelWaitingInput[] = [];
  if (text === undefined || text.length === 0) return result;
  try {
    const parsed = JSON.parse(text) as WaitingInputProbe[];
    if (!Array.isArray(parsed)) return result;
    for (let i = 0; i < parsed.length; i++) {
      const item = parsed[i];
      if (item === null || typeof item !== 'object' || typeof item.field !== 'string' || typeof item.message !== 'string') continue;
      result.push({ field: item.field, message: item.message, date: typeof item.date === 'string' ? item.date : '',
        items: Array.isArray(item.items) ? item.items.filter((value: string): boolean => typeof value === 'string') : [] });
    }
  } catch (error) {
    return result;
  }
  return result;
}

/**
 * 事件归约：只应用序号大于已应用序号的事件，并且不接受违反状态机的迁移。
 * 取消之后的成功、成功之后的取消都会被忽略，先到的终态保持不变。
 */
export function applyTravelTaskEvent(record: TravelTaskRecord, event: TravelTaskEvent): TravelTaskRecord {
  if (event.taskId !== record.taskId || event.seq <= record.seq) return record;
  // 运行中的任务只会在恢复时被重新排队：进程中断后由上次的有效检查点继续。
  const allowed = record.state === 'queued' && (event.type === 'queued' || event.type === 'attempt_started' || event.type === 'cancelled') ||
    record.state === 'running' && (event.type === 'phase' || event.type === 'waiting_input' || event.type === 'succeeded' ||
      event.type === 'failed' || event.type === 'cancelled' || event.type === 'requeued') ||
    record.state === 'waiting_input' && (event.type === 'requeued' || event.type === 'cancelled') ||
    // 失败后重新排队会创建新的尝试，之前的尝试记录保留在事件里。
    record.state === 'failed' && event.type === 'queued';
  if (!allowed) return record;
  const next = cloneTask(record);
  next.seq = event.seq;
  next.updatedAt = event.at;
  if (event.type === 'queued') {
    next.state = 'queued';
    next.phase = TRAVEL_TASK_PHASES[0];
    next.attempt = event.attempt;
    next.error = '';
    next.waitingFor = [];
  } else if (event.type === 'attempt_started') {
    next.state = 'running';
    next.phase = TRAVEL_TASK_PHASES[0];
    next.attempt = event.attempt;
  } else if (event.type === 'phase') {
    if (event.phase !== undefined) next.phase = event.phase;
  } else if (event.type === 'waiting_input') {
    next.state = 'waiting_input';
    next.waitingFor = parseTravelWaitingInput(event.detail);
  } else if (event.type === 'requeued') {
    next.state = 'queued';
    next.attempt = event.attempt;
    next.waitingFor = [];
  } else if (event.type === 'succeeded') {
    next.state = 'succeeded';
    next.error = '';
    if (event.detail !== undefined && event.detail.length > 0) next.resultRevision = Number(event.detail);
  } else if (event.type === 'failed') {
    next.state = 'failed';
    next.error = event.detail ?? '';
  } else if (event.type === 'cancelled') {
    next.state = 'cancelled';
    next.waitingFor = [];
  }
  return next;
}

export function applyTravelTaskEvents(record: TravelTaskRecord, events: TravelTaskEvent[]): TravelTaskRecord {
  let current = record;
  for (let i = 0; i < events.length; i++) current = applyTravelTaskEvent(current, events[i]);
  return current;
}

export function travelTaskProgressLabel(record: TravelTaskRecord): string {
  if (record.state === 'queued') return '准备规划行程';
  if (record.state === 'running') return '正在' + travelPhaseLabel(record.phase);
  if (record.state === 'waiting_input') return '等待补充信息';
  if (record.state === 'succeeded') return '攻略草稿已生成';
  if (record.state === 'failed') return '规划失败' + (record.error.length > 0 ? '：' + record.error : '');
  return '已取消';
}
