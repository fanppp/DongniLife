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
