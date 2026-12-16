import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { personalIntelligenceSession } from '../../intelligence/IntelligenceSession';
import { recordOwnerKey } from '../../domain/records/RecordOwnerKey';
import { intelligenceHash } from '../../intelligence/HarmonyIntelligenceKeys';
import type { PlanningBrief } from '../../domain/travel/PlanningBrief';
import type { TripPlan } from '../../domain/travel/TripPlan';
import type { TravelWeatherState } from '../../domain/travel/TravelWeatherReview';
import type { TravelAttemptState, TravelPlanDraft, TravelSessionBinding, TravelStorePort } from '../../domain/travel/TravelPlanningService';
import type { TravelTaskEvent, TravelTaskRecord } from '../../domain/travel/TravelTask';
import { TRAVEL_PLAN_CHANGE_KEY } from '../../ports/travel/TravelPlanPort';

// 旅游规划数据的账号分区存储（设计 §3、§6）。每个账号一个目录，账号切换后互不可见；
// 读取旧数据时允许缺少需求、来源与路线字段。

/** 数据根目录下的子目录名。 */
const TRAVEL_DATA_DIR: string = 'travel-plans';
const TRAVEL_TASK_EVENTS_DIR: string = 'task-events';
const TRAVEL_ATTEMPTS_DIR: string = 'attempts';
/** 分区内的文件名。 */
const TRAVEL_BRIEFS_FILE: string = 'briefs.json';
const TRAVEL_PLANS_FILE: string = 'plans.json';
const TRAVEL_PLAN_DRAFTS_FILE: string = 'plan-drafts.json';
const TRAVEL_TASKS_FILE: string = 'tasks.json';
const TRAVEL_SESSIONS_FILE: string = 'sessions.json';

/** 在列表里按身份替换或追加一条记录。 */
function upsert<T>(list: T[], item: T, sameItem: (left: T, right: T) => boolean): T[] {
  let kept: T[] = list.filter((existing: T): boolean => !sameItem(existing, item));
  kept.push(item);
  return kept;
}

export class TravelPlanStoreAdapter implements TravelStorePort {
  private readonly storage: DataManagerStorage = new DataManagerStorage();
  private readonly filesDir: string;

  constructor(filesDir: string) {
    this.filesDir = filesDir;
  }

  /** 账号由宿主会话提供；未取得已验证身份时无法读写任何账号数据。 */
  private path(name: string): string {
    const identity = personalIntelligenceSession.require();
    const accountKey = intelligenceHash(recordOwnerKey(identity));
    return this.storage.join(this.filesDir, TRAVEL_DATA_DIR, accountKey, name);
  }

  private read<T>(name: string, fallback: T): T {
    return this.storage.readJson<T>(this.path(name), fallback);
  }

  private write(name: string, payload: Object): void {
    this.storage.writeJsonAtomic(this.path(name), payload);
    AppStorage.setOrCreate<number>(TRAVEL_PLAN_CHANGE_KEY, (AppStorage.get<number>(TRAVEL_PLAN_CHANGE_KEY) ?? 0) + 1);
  }

  loadBriefs(): PlanningBrief[] { return this.read<PlanningBrief[]>(TRAVEL_BRIEFS_FILE, []); }

  saveBrief(brief: PlanningBrief): void {
    this.write(TRAVEL_BRIEFS_FILE, upsert<PlanningBrief>(this.loadBriefs(), brief,
      (left: PlanningBrief, right: PlanningBrief): boolean => left.id === right.id) as Object);
  }

  loadPlans(): TripPlan[] { return this.read<TripPlan[]>(TRAVEL_PLANS_FILE, []); }

  loadWeatherReview(): TravelWeatherState {
    return this.read<TravelWeatherState>('weather-review.json', { forecasts: [], alerted: [] });
  }

  saveWeatherReview(state: TravelWeatherState): void {
    this.write('weather-review.json', state);
  }

  savePlan(plan: TripPlan): void {
    this.write(TRAVEL_PLANS_FILE, upsert<TripPlan>(this.loadPlans(), plan,
      (left: TripPlan, right: TripPlan): boolean => left.id === right.id) as Object);
  }

  loadPlanDrafts(): TravelPlanDraft[] { return this.read<TravelPlanDraft[]>(TRAVEL_PLAN_DRAFTS_FILE, []); }

  savePlanDraft(draft: TravelPlanDraft): void {
    this.write(TRAVEL_PLAN_DRAFTS_FILE, upsert<TravelPlanDraft>(this.loadPlanDrafts(), draft,
      (left: TravelPlanDraft, right: TravelPlanDraft): boolean => left.planId === right.planId) as Object);
  }

  removePlanDraft(planId: string): void {
    const remaining = this.loadPlanDrafts().filter((draft: TravelPlanDraft): boolean => draft.planId !== planId);
    this.write(TRAVEL_PLAN_DRAFTS_FILE, remaining as Object);
  }

  loadTasks(): TravelTaskRecord[] { return this.read<TravelTaskRecord[]>(TRAVEL_TASKS_FILE, []); }

  saveTask(record: TravelTaskRecord): void {
    this.write(TRAVEL_TASKS_FILE, upsert<TravelTaskRecord>(this.loadTasks(), record,
      (left: TravelTaskRecord, right: TravelTaskRecord): boolean => left.taskId === right.taskId) as Object);
  }

  appendTaskEvent(event: TravelTaskEvent): void {
    const events = this.loadTaskEvents(event.taskId, 0);
    events.push(event);
    this.storage.writeJsonAtomic(this.path(this.storage.join(TRAVEL_TASK_EVENTS_DIR, event.taskId + '.json')), events as Object);
  }

  loadTaskEvents(taskId: string, afterSequence: number): TravelTaskEvent[] {
    const events = this.storage.readJson<TravelTaskEvent[]>(this.path(this.storage.join(TRAVEL_TASK_EVENTS_DIR, taskId + '.json')), []);
    return events.filter((event: TravelTaskEvent): boolean => event.seq > afterSequence);
  }

  loadAttemptState(taskId: string): TravelAttemptState | null {
    return this.storage.readJson<TravelAttemptState | null>(this.path(this.storage.join(TRAVEL_ATTEMPTS_DIR, taskId + '.json')), null);
  }

  saveAttemptState(taskId: string, state: TravelAttemptState): void {
    this.storage.writeJsonAtomic(this.path(this.storage.join(TRAVEL_ATTEMPTS_DIR, taskId + '.json')), state as Object);
  }

  /** 会话绑定按会话逐条保存：一个会话只保留最近展示的需求。 */
  loadSessionBinding(sessionId: string): TravelSessionBinding | null {
    return this.listSessionBindings().find((binding: TravelSessionBinding): boolean => binding.sessionId === sessionId) ?? null;
  }

  saveSessionBinding(binding: TravelSessionBinding): void {
    this.write(TRAVEL_SESSIONS_FILE, upsert<TravelSessionBinding>(this.listSessionBindings(), binding,
      (left: TravelSessionBinding, right: TravelSessionBinding): boolean => left.sessionId === right.sessionId) as Object);
  }

  removeBriefBindings(briefId: string): void {
    this.write(TRAVEL_SESSIONS_FILE, this.listSessionBindings().filter((binding: TravelSessionBinding): boolean =>
      binding.briefId !== briefId));
  }

  listSessionBindings(): TravelSessionBinding[] { return this.read<TravelSessionBinding[]>(TRAVEL_SESSIONS_FILE, []); }
}
