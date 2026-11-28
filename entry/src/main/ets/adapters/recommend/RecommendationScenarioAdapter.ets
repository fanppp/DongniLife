import { common } from '@kit.AbilityKit';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { QueryOptions } from '../../datamanager/DataManagerTypes';
import { summarizeText } from '../../datamanager/DataManagerUtils';
import { AgentMemoryEntry } from '../../services/agent/AgentMemory';
import { HomeDataQueryPort } from '../../ports/data/HomeDataQueryPort';
import { RecEventSummary, RecScenarioDeps, RecSignal } from '../../recommend/RecTypes';
import { mapEatEventToSummary } from '../../recommend/meal/MealScenario';
import { TRIP_SCENARIO_ID } from '../../recommend/trip/TripScenario';
import { NutritionSummary } from '../../domain/health/NutritionSummary';
import { NutritionSummaryService } from '../../services/health/NutritionSummaryService';
import { RecSignals, REC_SIGNALS_FILE_EXPRESS, REC_SIGNALS_FILE_TRIP } from '../../recommend/RecSignals';
import { formatLocalDateKey, offsetLocalDate } from '../../utils/DateUtils';
import { RecLocationService } from '../../utils/RecLocationService';
import { USER_PROFILE_FIELDS, UserProfileFieldDef, UserProfileStore, UserProfileValue,
  UserProfileValues } from '../../utils/UserProfileStore';
import { AppLogger } from '../../utils/AppLogger';
import { RecommendationScenarioPort } from '../../ports/recommend/RecommendationScenarioPort';

export class RecommendationScenarioAdapter implements RecommendationScenarioPort {
  private readonly filesDir: string;
  private readonly storage: DataManagerStorage;
  private readonly dataQuery: HomeDataQueryPort;
  private readonly context: () => common.Context;
  private readonly healthMemory: () => AgentMemoryEntry[];
  private readonly legacyReadable: () => boolean;
  private readonly expressDirectory: () => string;
  constructor(filesDir: string, storage: DataManagerStorage, dataQuery: HomeDataQueryPort,
    context: () => common.Context, healthMemory: () => AgentMemoryEntry[],
    legacyReadable: () => boolean = (): boolean => true, expressDirectory?: () => string) {
    this.filesDir = filesDir;
    this.storage = storage;
    this.dataQuery = dataQuery;
    this.context = context;
    this.healthMemory = healthMemory;
    this.legacyReadable = legacyReadable;
    this.expressDirectory = expressDirectory ?? ((): string => filesDir);
  }

  private profileLines(): string[] {
    if (!this.legacyReadable()) return [];
    let lines: string[] = [];
    try {
      let values: UserProfileValues = UserProfileStore.load(this.context());
      let whitelist: string[] = ['hobbies', 'personality', 'oneLineIntro'];
      for (let i = 0; i < USER_PROFILE_FIELDS.length; i++) {
        let field: UserProfileFieldDef = USER_PROFILE_FIELDS[i];
        if (whitelist.indexOf(field.key) < 0) continue;
        let value: UserProfileValue | undefined = values[field.key];
        if (value !== undefined && value.text.trim().length > 0) lines.push(field.label + '：' + value.text.trim());
      }
    } catch (error) { AppLogger.warnCause('RecService', 'load profile lines failed', error as Error); }
    return lines;
  }

  private eatEvents(days: number, limit: number): RecEventSummary[] {
    if (!this.legacyReadable()) return [];
    let today = new Date();
    let options: QueryOptions = { keywords: [], domains: ['eat'], entities: [], date: '', month: '',
      startDate: formatLocalDateKey(offsetLocalDate(today, -days)), endDate: formatLocalDateKey(today),
      workflowSceneIds: [], limit: limit };
    try {
      let events = this.dataQuery.queryEvents(options);
      if (events === null) return [];
      let summaries: RecEventSummary[] = [];
      for (let i = 0; i < events.length; i++) {
        let event = events[i];
        let text = event.normalized_fact.length > 0 ? event.normalized_fact : event.summary;
        summaries.push(mapEatEventToSummary(event.event_id, event.event_date,
          summarizeText(text, 80), event.domains.slice(), event.keywords.slice(0, 6)));
      }
      return summaries;
    } catch (error) {
      AppLogger.warnCause('RecService', 'query eat events failed', error as Error);
      return [];
    }
  }

  forScenario(scenarioId: string): RecScenarioDeps {
    return { filesDir: this.filesDir, readHealthMemory: (): AgentMemoryEntry[] => this.healthMemory(),
      queryEatEvents: (days: number, limit: number): RecEventSummary[] => this.eatEvents(days, limit),
      readSignals: (): RecSignal[] => {
        if (scenarioId === TRIP_SCENARIO_ID && !this.legacyReadable()) return [];
        let fileName = scenarioId === TRIP_SCENARIO_ID ? REC_SIGNALS_FILE_TRIP : REC_SIGNALS_FILE_EXPRESS;
        return new RecSignals(scenarioId === TRIP_SCENARIO_ID ? this.filesDir : this.expressDirectory(), this.storage, fileName).load(Date.now());
      },
      profileLines: (): string[] => this.profileLines(), locationLabel: (): string => RecLocationService.cachedLabel(),
      // 营养总结：记录完成后 hook 写好的，这里只读文件（不调模型，刷新零成本）。
      readNutritionSummary: (): NutritionSummary | null => new NutritionSummaryService(this.filesDir, this.storage).loadLatest(),
      now: (): Date => new Date() };
  }
}
