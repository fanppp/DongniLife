import { RecommendationPort } from '../../ports/recommend/RecommendationPort';
import { RecService } from '../../recommend/RecService';
import { RecPoolItem, RecTrigger } from '../../recommend/RecTypes';

export class RecommendationAdapter implements RecommendationPort {
  private readonly service: RecService;
  constructor(service: RecService) { this.service = service; }
  async onTrigger(trigger: RecTrigger, canContinue?: () => boolean): Promise<void> {
    await this.service.onTrigger(trigger, canContinue);
  }
  poolItems(): RecPoolItem[] { return this.service.poolItems(); }
  recordFeedback(poolItemId: string, kind: string): Promise<void> {
    return this.service.recordFeedback(poolItemId, kind);
  }
}
