import { RecService } from '../../recommend/RecService';
import { RecTrigger } from '../../recommend/RecTypes';
import { RecPoolItem } from '../../recommend/RecTypes';

export interface RecommendationCoordinatorCallbacks {
  setRefreshing(value: boolean): void;
  setItems(items: RecPoolItem[]): void;
  buildTriggers(now: Date): RecTrigger[];
  runProbe(service: RecService): Promise<void>;
  logError(scope: string, error: Error): void;
}

export class RecommendationCoordinatorBindings implements RecommendationCoordinatorCallbacks {
  private readonly refreshing: (value: boolean) => void;
  private readonly items: (value: RecPoolItem[]) => void;
  private readonly triggers: (now: Date) => RecTrigger[];
  private readonly probe: (service: RecService) => Promise<void>;
  private readonly error: (scope: string, error: Error) => void;

  constructor(refreshing: (value: boolean) => void, items: (value: RecPoolItem[]) => void,
    triggers: (now: Date) => RecTrigger[], probe: (service: RecService) => Promise<void>,
    error: (scope: string, error: Error) => void) {
    this.refreshing = refreshing;
    this.items = items;
    this.triggers = triggers;
    this.probe = probe;
    this.error = error;
  }
  setRefreshing(value: boolean): void { this.refreshing(value); }
  setItems(value: RecPoolItem[]): void { this.items(value); }
  buildTriggers(now: Date): RecTrigger[] { return this.triggers(now); }
  runProbe(service: RecService): Promise<void> { return this.probe(service); }
  logError(scope: string, error: Error): void { this.error(scope, error); }
}

export class RecommendationCoordinatorService {
  private inFlight: boolean = false;

  private readonly service: RecService;
  private readonly callbacks: RecommendationCoordinatorCallbacks;

  constructor(service: RecService, callbacks: RecommendationCoordinatorCallbacks) {
    this.service = service;
    this.callbacks = callbacks;
  }

  async refresh(): Promise<void> {
    if (this.inFlight) return;
    this.inFlight = true;
    this.callbacks.setRefreshing(true);
    try {
      let triggers = this.callbacks.buildTriggers(new Date());
      for (let i = 0; i < triggers.length; i++) await this.service.onTrigger(triggers[i]);
      this.callbacks.setItems(this.service.poolItems());
      await this.callbacks.runProbe(this.service);
      this.callbacks.setItems(this.service.poolItems());
    } catch (e) {
      this.callbacks.logError('recommendation refresh failed', e as Error);
    } finally {
      this.inFlight = false;
      this.callbacks.setRefreshing(false);
    }
  }

  recordFeedback(poolItemId: string, kind: string): void {
    this.service.recordFeedback(poolItemId, kind).then((): void => {
      this.callbacks.setItems(this.service.poolItems());
    }).catch((e: Error): void => this.callbacks.logError('recommendation feedback failed', e));
  }
}
