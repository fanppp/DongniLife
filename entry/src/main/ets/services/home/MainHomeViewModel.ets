import { HomeDataProjection, HomeDataQueryPort } from '../../ports/data/HomeDataQueryPort';
import { HomeProfileViewModel, IndexedEvent, QueryOptions } from '../../datamanager/DataManagerTypes';
import { HOME_TASK_SOURCE_EVENT_LIMIT } from '../../domain/home/HomeTaskSuggestion';
import { HOME_COMFORT_CHAT_WINDOW_DAYS, HomeComfortReadError, homeComfortInputIdentity } from '../../usecases/home/HomeEmotionalSupport';
import { formatLocalDateKey, offsetLocalDate } from '../../utils/DateUtils';
import { AppLogger } from '../../utils/AppLogger';
import { HomeAiPort } from '../../ports/model/HomeAiPort';
import { HomeDomainViewModel } from '../../datamanager/DataManagerTypes';
import { HomeTaskSuggestion, HomeTaskSuggestionEvidence } from '../../domain/home/HomeTaskSuggestion';
import { HomeComfortChatMessage, HomeComfortConcern, HomeComfortEvidence } from '../../usecases/home/HomeEmotionalSupport';
import { HomeComfortChatResult } from '../../usecases/home/HomeComfortChatUseCase';
import { HomeComfortConversationPort } from '../../ports/home/HomeComfortConversationPort';
import { AvatarHomeViewModel, AvatarVersionViewModel } from '../../domain/avatar/AvatarTypes';
import { WallClockPort } from '../../ports/platform/WallClockPort';
import { HomeDateRefreshPort } from '../../ports/home/HomeDateRefreshPort';
import { AI_LOGIN_REQUIRED_MESSAGE, AiAccessPort } from '../../ports/platform/AiAccessPort';
export interface HomeComfortCacheSnapshot {
  schema: string;
  day: string;
  input: string;
  concerns: HomeComfortConcern[];
}
export interface HomeComfortCachePort {
  load(day: string): HomeComfortCacheSnapshot | null;
  save(day: string, input: string, concerns: HomeComfortConcern[]): void;
}
export interface HomeComfortRefreshResult {
  concerns: HomeComfortConcern[];
  clearConversation: boolean;
  source: 'cache' | 'empty' | 'generated';
  eventCount: number;
}
export interface HomeComfortRefreshState {
  loading: boolean;
  error: string;
}

export interface HomeAiSnapshot {
  suggestions: HomeTaskSuggestion[];
  suggestionsLoading: boolean;
  suggestionError: string;
  concerns: HomeComfortConcern[];
  concernsLoading: boolean;
  concernError: string;
}
export interface HomeSuggestionCommandCallbacks {
  snapshot: (snapshot: HomeAiSnapshot) => void;
  completed: (items: HomeTaskSuggestion[]) => void;
  failed: (error: Error) => void;
}
export interface HomeComfortCommandCallbacks {
  snapshot: (snapshot: HomeAiSnapshot) => void;
  completed: (result: HomeComfortRefreshResult) => void;
  failed: (error: Error) => void;
}

export interface HomeDateRefreshResult {
  status: 'unchanged' | 'unavailable' | 'refreshed';
  dateKey: string;
  profile: HomeProfileViewModel | null;
}

export type MainHomeProjection = HomeDataProjection;

function copySuggestion(item: HomeTaskSuggestion): HomeTaskSuggestion {
  return { id: item.id, title: item.title, task: item.task, reason: item.reason, category: item.category,
    qwenSupported: item.qwenSupported, qwenTask: item.qwenTask, qwenReason: item.qwenReason,
    evidence: (item.evidence || []).map((e: HomeTaskSuggestionEvidence): HomeTaskSuggestionEvidence =>
      ({ ref: e.ref, kind: e.kind, title: e.title, summary: e.summary, meta: e.meta })) };
}

function copyConcern(item: HomeComfortConcern): HomeComfortConcern {
  return { id: item.id, subject: item.subject, subjectName: item.subjectName, title: item.title,
    summary: item.summary, opening: item.opening, category: item.category,
    evidence: (item.evidence || []).map((e: HomeComfortEvidence): HomeComfortEvidence =>
      ({ ref: e.ref, kind: e.kind, title: e.title, summary: e.summary, meta: e.meta })) };
}

export class MainHomeViewModel {
  private aiGeneration: number = 0;
  private disposed: boolean = false;
  private invalidating: boolean = false;
  private comfortRefreshState: HomeComfortRefreshState = { loading: false, error: '' };
  private comfortStateListener: ((state: HomeComfortRefreshState) => void) | null = null;
  private suggestionRefreshState: HomeComfortRefreshState = { loading: false, error: '' };
  private suggestionStateListener: ((state: HomeComfortRefreshState) => void) | null = null;
  private suggestionItems: HomeTaskSuggestion[] = [];
  private comfortItems: HomeComfortConcern[] = [];
  private suggestionBatch: number = 0;
  private comfortBatch: number = 0;
  private profileDateKey: string = '';
  private profile: HomeProfileViewModel | null = null;
  private projection: MainHomeProjection | null = null;
  private readonly dataQuery: HomeDataQueryPort;
  private readonly ai: HomeAiPort | null;
  private readonly createComfortCache: ((filesDir: string) => HomeComfortCachePort) | null;
  private readonly conversation: HomeComfortConversationPort | null;
  private readonly clock: WallClockPort | null;
  private readonly dateRefresh: HomeDateRefreshPort | null;
  private readonly access: AiAccessPort | null;
  aiSnapshot(): HomeAiSnapshot {
    return { suggestions: this.suggestionItems.map(copySuggestion), suggestionsLoading: this.suggestionRefreshState.loading,
      suggestionError: this.suggestionRefreshState.error, concerns: this.comfortItems.map(copyConcern),
      concernsLoading: this.comfortRefreshState.loading, concernError: this.comfortRefreshState.error };
  }
  constructor(dataQuery: HomeDataQueryPort, ai: HomeAiPort | null = null,
    createComfortCache: ((filesDir: string) => HomeComfortCachePort) | null = null,
    conversation: HomeComfortConversationPort | null = null, clock: WallClockPort | null = null,
    dateRefresh: HomeDateRefreshPort | null = null, access: AiAccessPort | null = null) {
    this.dataQuery = dataQuery;
    this.ai = ai;
    this.createComfortCache = createComfortCache;
    this.conversation = conversation;
    this.clock = clock;
    this.dateRefresh = dateRefresh;
    this.access = access;
  }
  startDateRefresh(callback: () => void): void {
    if (this.disposed || this.dateRefresh === null) return;
    this.dateRefresh.start((): void => { if (!this.disposed) callback(); });
  }
  stopDateRefresh(): void { if (this.dateRefresh !== null) this.dateRefresh.stop(); }
  private currentTime(): number {
    if (this.clock === null) throw new Error('Home clock is not configured');
    return this.clock.nowMs();
  }
  private runCurrentSuggestionRefresh(domains: HomeDomainViewModel[], onResult: (items: HomeTaskSuggestion[]) => void,
    onState: (state: HomeComfortRefreshState) => void): Promise<HomeTaskSuggestion[] | null> {
    let now = this.currentTime();
    return this.runSuggestionRefresh(domains, formatLocalDateKey(new Date(now)),
      (): string => this.nextSuggestionBatchId(now), onResult, onState);
  }
  async executeSuggestionRefresh(domains: HomeDomainViewModel[], callbacks: HomeSuggestionCommandCallbacks,
    showPrompt: boolean): Promise<void> {
    let generation = this.currentAiGeneration();
    if (!this.acceptsAiResult(generation) || this.access === null || !this.access.ensure(showPrompt) ||
      !this.acceptsAiResult(generation)) return;
    let result: HomeTaskSuggestion[] | null;
    try {
      result = await this.runCurrentSuggestionRefresh(domains,
        (_items: HomeTaskSuggestion[]): void => callbacks.snapshot(this.aiSnapshot()),
        (_state: HomeComfortRefreshState): void => callbacks.snapshot(this.aiSnapshot()));
    } catch (error) {
      if (this.acceptsAiResult(generation)) callbacks.failed(error as Error);
      return;
    }
    if (result !== null && this.acceptsAiResult(generation)) callbacks.completed(result);
  }
  async executeComfortRefresh(filesDir: string, force: boolean, callbacks: HomeComfortCommandCallbacks,
    showPrompt: boolean): Promise<void> {
    let generation = this.currentAiGeneration();
    if (!this.acceptsAiResult(generation) || this.access === null || !this.access.ensure(showPrompt) ||
      !this.acceptsAiResult(generation)) return;
    let result: HomeComfortRefreshResult | null;
    try {
      result = await this.runCurrentComfortRefresh(filesDir, force,
        (_items: HomeComfortConcern[]): void => callbacks.snapshot(this.aiSnapshot()),
        (_result: HomeComfortRefreshResult): void => callbacks.snapshot(this.aiSnapshot()),
        (_state: HomeComfortRefreshState): void => callbacks.snapshot(this.aiSnapshot()));
    } catch (error) {
      if (this.acceptsAiResult(generation)) callbacks.failed(error as Error);
      return;
    }
    if (result !== null && this.acceptsAiResult(generation)) callbacks.completed(result);
  }
  private runCurrentComfortRefresh(filesDir: string, force: boolean, onCached: (items: HomeComfortConcern[]) => void,
    onResult: (result: HomeComfortRefreshResult) => void,
    onState: (state: HomeComfortRefreshState) => void): Promise<HomeComfortRefreshResult | null> {
    let now = this.currentTime();
    let today = new Date(now);
    return this.runComfortRefresh(filesDir, today, formatLocalDateKey(today), force,
      (): string => this.nextComfortBatchId(now), onCached, onResult, onState);
  }
  replyToCurrentConcern(concern: HomeComfortConcern, history: HomeComfortChatMessage[]): Promise<HomeComfortChatResult> {
    let generation = this.currentAiGeneration();
    if (!this.acceptsAiResult(generation)) return Promise.reject(new Error('请求已取消'));
    if (this.access === null || !this.access.ensure(true)) return Promise.reject(new Error(AI_LOGIN_REQUIRED_MESSAGE));
    if (!this.acceptsAiResult(generation)) return Promise.reject(new Error('请求已取消'));
    let today = new Date(this.currentTime());
    return this.replyToConcern(concern, history, today, formatLocalDateKey(today));
  }
  private comfortCache(filesDir: string): HomeComfortCachePort {
    if (this.createComfortCache === null) throw new Error('Home comfort cache is not configured');
    return this.createComfortCache(filesDir);
  }
  loadComfortCache(filesDir: string, day: string): HomeComfortCacheSnapshot | null {
    return this.comfortCache(filesDir).load(day);
  }
  saveComfortCache(filesDir: string, day: string, input: string, concerns: HomeComfortConcern[]): void {
    this.comfortCache(filesDir).save(day, input, concerns);
  }
  private async refreshComfortConcerns(filesDir: string, today: Date, dateKey: string, force: boolean,
    nextBatchId: () => string, onCached: (concerns: HomeComfortConcern[]) => void): Promise<HomeComfortRefreshResult | null> {
    let generation = this.currentAiGeneration();
    if (!this.acceptsAiResult(generation)) return null;
    let cache = this.comfortCache(filesDir);
    let cached = cache.load(dateKey);
    if (cached !== null) onCached(cached.concerns);
    if (!this.acceptsAiResult(generation)) return null;
    let events = this.recentComfortEvents(today);
    if (!this.acceptsAiResult(generation)) return null;
    let input = homeComfortInputIdentity(events, dateKey);
    if (!force && cached !== null && cached.input === input) {
      return { concerns: cached.concerns, clearConversation: false, source: 'cache', eventCount: events.length };
    }
    if (events.length === 0) {
      cache.save(dateKey, input, []);
      return { concerns: [], clearConversation: true, source: 'empty', eventCount: 0 };
    }
    let concerns = await this.concerns(events, dateKey, nextBatchId);
    if (!this.acceptsAiResult(generation)) return null;
    cache.save(dateKey, input, concerns);
    return { concerns: concerns, clearConversation: true, source: 'generated', eventCount: events.length };
  }
  private publishComfortState(): void {
    if (this.comfortStateListener !== null) {
      try { this.comfortStateListener({ loading: this.comfortRefreshState.loading, error: this.comfortRefreshState.error }); }
      catch (_error) {}
    }
  }
  private async runComfortRefresh(filesDir: string, today: Date, dateKey: string, force: boolean,
    nextBatchId: () => string, onCached: (concerns: HomeComfortConcern[]) => void,
    onResult: (result: HomeComfortRefreshResult) => void,
    onState: (state: HomeComfortRefreshState) => void): Promise<HomeComfortRefreshResult | null> {
    if (this.disposed || this.invalidating || this.comfortRefreshState.loading) return null;
    let generation = this.currentAiGeneration();
    this.comfortStateListener = onState;
    this.comfortRefreshState = { loading: true, error: '' };
    this.publishComfortState();
    if (!this.acceptsAiResult(generation)) return null;
    try {
      let result = await this.refreshComfortConcerns(filesDir, today, dateKey, force, nextBatchId,
        (cached: HomeComfortConcern[]): void => {
          if (this.comfortItems.length === 0) {
            this.comfortItems = cached.map(copyConcern);
            try { onCached(this.comfortItems.map(copyConcern)); } catch (_error) {}
          }
        });
      if (result === null || !this.acceptsAiResult(generation)) return null;
      if (result.clearConversation && this.conversation !== null) this.conversation.clear();
      if (!this.acceptsAiResult(generation)) return null;
      this.comfortItems = result.concerns.map(copyConcern);
      let projection: HomeComfortRefreshResult = { concerns: this.comfortItems.map(copyConcern),
        clearConversation: result.clearConversation, source: result.source, eventCount: result.eventCount };
      try { onResult({ concerns: this.comfortItems.map(copyConcern), clearConversation: projection.clearConversation,
        source: projection.source, eventCount: projection.eventCount }); } catch (_error) {}
      return projection;
    } catch (error) {
      if (!this.acceptsAiResult(generation)) return null;
      let message = (error as Error).message;
      this.comfortRefreshState.error = message.length > 0 ? message : '烦恼推测生成失败，请稍后重试';
      throw error as Error;
    } finally {
      if (this.acceptsAiResult(generation)) {
        this.comfortRefreshState.loading = false;
        let listener = this.comfortStateListener;
        this.comfortStateListener = null;
        if (listener !== null) {
          try { listener({ loading: false, error: this.comfortRefreshState.error }); } catch (_error) {}
        }
      }
    }
  }
  private requireAi(): HomeAiPort {
    if (this.ai === null) throw new Error('Home AI is not configured');
    return this.ai;
  }
  private currentAiGeneration(): number { return this.aiGeneration; }
  private nextSuggestionBatchId(now: number): string { return now.toString() + '-' + (++this.suggestionBatch).toString(); }
  private nextComfortBatchId(now: number): string { return now.toString() + '-' + (++this.comfortBatch).toString(); }
  private acceptsAiResult(generation: number): boolean {
    return !this.disposed && !this.invalidating && generation === this.aiGeneration;
  }
  invalidateAi(): void {
    if (this.invalidating) return;
    this.invalidating = true;
    this.aiGeneration++;
    this.comfortRefreshState.loading = false;
    this.suggestionRefreshState.loading = false;
    let listener = this.comfortStateListener;
    let suggestionListener = this.suggestionStateListener;
    let comfortError = this.comfortRefreshState.error;
    let suggestionError = this.suggestionRefreshState.error;
    this.comfortStateListener = null;
    this.suggestionStateListener = null;
    let cancellationError: Error | null = null;
    try { if (this.ai !== null) this.ai.cancelAll(); } catch (error) { cancellationError = error as Error; }
    try { if (this.conversation !== null) this.conversation.cancelPending(); } catch (error) {
      if (cancellationError === null) cancellationError = error as Error;
    }
    this.invalidating = false;
    if (listener !== null) {
      try { listener({ loading: false, error: comfortError }); } catch (_error) {}
    }
    if (suggestionListener !== null) {
      try { suggestionListener({ loading: false, error: suggestionError }); } catch (_error) {}
    }
    if (cancellationError !== null) throw cancellationError;
  }
  dispose(): void {
    this.disposed = true;
    try { this.stopDateRefresh(); } finally { this.invalidateAi(); }
  }
  settleCleanup(): Promise<boolean> { return this.ai === null ? Promise.resolve(true) : this.ai.settleCleanup(); }
  private ensureAiReady(): void { this.requireAi().ensureReady(); }
  private suggest(events: IndexedEvent[], domains: HomeDomainViewModel[], previous: HomeTaskSuggestion[],
    dateKey: string, nextBatchId: () => string): Promise<HomeTaskSuggestion[]> {
    return this.requireAi().suggest(events, domains, previous, dateKey, nextBatchId);
  }
  private async runSuggestionRefresh(domains: HomeDomainViewModel[], dateKey: string, nextBatchId: () => string,
    onResult: (suggestions: HomeTaskSuggestion[]) => void,
    onState: (state: HomeComfortRefreshState) => void): Promise<HomeTaskSuggestion[] | null> {
    if (this.disposed || this.invalidating || this.suggestionRefreshState.loading) return null;
    let generation = this.currentAiGeneration();
    this.suggestionStateListener = onState;
    this.suggestionRefreshState = { loading: true, error: '' };
    try { onState({ loading: true, error: '' }); } catch (_error) {}
    if (!this.acceptsAiResult(generation)) return null;
    try {
      this.ensureAiReady();
      if (!this.acceptsAiResult(generation)) return null;
      let events = this.recentSuggestionEvents();
      if (!this.acceptsAiResult(generation)) return null;
      let suggestions = await this.suggest(events, domains, this.suggestionItems.map(copySuggestion), dateKey, nextBatchId);
      if (!this.acceptsAiResult(generation)) return null;
      this.suggestionItems = suggestions.map(copySuggestion);
      let result = this.suggestionItems.map(copySuggestion);
      try { onResult(this.suggestionItems.map(copySuggestion)); } catch (_error) {}
      return result;
    } catch (error) {
      if (!this.acceptsAiResult(generation)) return null;
      let message = (error as Error).message;
      this.suggestionRefreshState.error = message.length > 0 ? message : '推荐生成失败，请稍后重试';
      throw error as Error;
    } finally {
      if (this.acceptsAiResult(generation)) {
        this.suggestionRefreshState.loading = false;
        let listener = this.suggestionStateListener;
        this.suggestionStateListener = null;
        if (listener !== null) {
          try { listener({ loading: false, error: this.suggestionRefreshState.error }); } catch (_error) {}
        }
      }
    }
  }
  private concerns(events: IndexedEvent[], dateKey: string, nextBatchId: () => string): Promise<HomeComfortConcern[]> {
    return this.requireAi().concerns(events, dateKey, nextBatchId);
  }
  private reply(concern: HomeComfortConcern, history: HomeComfortChatMessage[], events: IndexedEvent[],
    dateKey: string): Promise<HomeComfortChatResult> {
    return this.requireAi().reply(concern, history, events, dateKey);
  }
  private async replyToConcern(concern: HomeComfortConcern, history: HomeComfortChatMessage[], today: Date,
    dateKey: string): Promise<HomeComfortChatResult> {
    let generation = this.currentAiGeneration();
    if (!this.acceptsAiResult(generation)) throw new Error('请求已取消');
    this.ensureAiReady();
    if (!this.acceptsAiResult(generation)) throw new Error('请求已取消');
    let events = this.recentComfortEvents(today);
    if (!this.acceptsAiResult(generation)) throw new Error('请求已取消');
    let result = await this.reply(concern, history, events, dateKey);
    if (!this.acceptsAiResult(generation)) throw new Error('请求已取消');
    return result;
  }
  seedHomeProjection(initial: MainHomeProjection): void {
    if (this.projection !== null) return;
    this.projection = JSON.parse(JSON.stringify(initial)) as MainHomeProjection;
    this.profile = this.projection.home;
  }
  homeProjection(): MainHomeProjection | null {
    let value = this.projection;
    return value === null ? null : JSON.parse(JSON.stringify(value)) as MainHomeProjection;
  }
  setAvatarVersions(versions: AvatarVersionViewModel[]): MainHomeProjection | null {
    if (this.projection !== null) this.projection.avatarVersions = JSON.parse(JSON.stringify(versions)) as AvatarVersionViewModel[];
    return this.homeProjection();
  }
  private setProfile(profile: HomeProfileViewModel): void {
    this.profile = JSON.parse(JSON.stringify(profile)) as HomeProfileViewModel;
    if (this.projection !== null) this.projection.home = this.profile;
  }
  load(): MainHomeProjection | null {
    let projection = this.dataQuery.loadHomeProjection();
    if (projection !== null) {
      this.projection = JSON.parse(JSON.stringify(projection)) as MainHomeProjection;
      this.profile = this.projection.home;
      if (this.clock !== null) this.profileDateKey = formatLocalDateKey(new Date(this.currentTime()));
    }
    return projection === null ? null : this.homeProjection();
  }
  refreshProfileForDate(calendarEnabled: () => boolean): HomeDateRefreshResult {
    let dateKey = formatLocalDateKey(new Date(this.currentTime()));
    if (this.profileDateKey === dateKey && !calendarEnabled()) {
      return { status: 'unchanged', dateKey: dateKey, profile: null };
    }
    let profile = this.loadProfile();
    if (profile === null) return { status: 'unavailable', dateKey: dateKey, profile: null };
    this.profileDateKey = dateKey;
    return { status: 'refreshed', dateKey: dateKey, profile: profile };
  }
  loadProfile(): HomeProfileViewModel | null {
    let profile = this.dataQuery.loadHomeProfile();
    if (profile !== null) this.setProfile(profile);
    return profile;
  }
  setRecommendationCompleted(id: string, completed: boolean): HomeProfileViewModel | null {
    let profile = this.dataQuery.setRecommendationCompleted(id, completed);
    if (profile !== null) this.setProfile(profile);
    return profile;
  }
  applyAvatar(avatar: AvatarHomeViewModel, fallback: HomeProfileViewModel): HomeProfileViewModel {
    let profile = this.profile === null ? fallback : this.profile;
    let updated: HomeProfileViewModel = {
      avatarUri: avatar.avatarUri, avatarForegroundUri: avatar.avatarForegroundUri,
      avatarMessageForegroundUri: avatar.avatarMessageForegroundUri,
      avatarReferencePhotoUri: avatar.avatarReferencePhotoUri, avatarStatus: avatar.avatarStatus,
      avatarUpdatedLabel: avatar.avatarUpdatedLabel, avatarActionLabel: avatar.avatarActionLabel,
      avatarVersionId: avatar.avatarVersionId, updatedLabel: profile.updatedLabel,
      completeness: profile.completeness, totalEvents: profile.totalEvents, calendarEnabled: profile.calendarEnabled,
      calendarError: profile.calendarError, mailReminder: profile.mailReminder, mailPreview: profile.mailPreview,
      domains: profile.domains, recommendations: profile.recommendations, empty: profile.empty
    };
    this.setProfile(updated);
    return updated;
  }

  recentSuggestionEvents(): IndexedEvent[] {
    let options: QueryOptions = { keywords: [], domains: [], entities: [], date: '', month: '', startDate: '',
      endDate: '', workflowSceneIds: [], limit: HOME_TASK_SOURCE_EVENT_LIMIT };
    try { return this.dataQuery.queryEvents(options) ?? []; }
    catch (error) {
      AppLogger.warnCause('HomeSuggestion', 'load recent indexed events failed', error as Error);
      return [];
    }
  }

  recentComfortEvents(today: Date): IndexedEvent[] {
    let options: QueryOptions = { keywords: [], domains: [], entities: [], date: '', month: '',
      startDate: formatLocalDateKey(offsetLocalDate(today, 1 - HOME_COMFORT_CHAT_WINDOW_DAYS)),
      endDate: formatLocalDateKey(today), includeTodoDeadlineInTimeRange: false, workflowSceneIds: [3], limit: 0 };
    try {
      let events = this.dataQuery.queryEvents(options);
      if (events === null) throw new HomeComfortReadError();
      return events;
    } catch (error) {
      if (!(error instanceof HomeComfortReadError)) AppLogger.warnCause('HomeComfort', 'load recent chat events failed', error as Error);
      throw new HomeComfortReadError();
    }
  }
}
