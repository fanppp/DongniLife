import { RecPoolItem, RecTrigger } from '../../recommend/RecTypes';

export interface RecommendationPort {
  onTrigger(trigger: RecTrigger, canContinue?: () => boolean): Promise<void>;
  poolItems(): RecPoolItem[];
  historyItems?(): RecPoolItem[];
  recordFeedback(poolItemId: string, kind: string): Promise<void>;
  dispose?(): void;
}
