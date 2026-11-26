import { RecTrigger } from '../../recommend/RecTypes';
import { RecPoolItem } from '../../recommend/RecTypes';

export abstract class RecommendationCoordinatorPort {
  abstract refresh(): Promise<void>;
  abstract recordFeedback(poolItemId: string, kind: string): void | Promise<void>;
  historyItems(): RecPoolItem[] { return []; }
  abstract trigger(trigger: RecTrigger): void;
  abstract invalidate(): void;
  abstract dispose(): void;
  abstract settleCleanup(): Promise<boolean>;
}
