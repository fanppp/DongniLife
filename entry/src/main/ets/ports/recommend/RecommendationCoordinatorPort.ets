import { RecTrigger } from '../../recommend/RecTypes';

export abstract class RecommendationCoordinatorPort {
  abstract refresh(): Promise<void>;
  abstract recordFeedback(poolItemId: string, kind: string): void;
  abstract trigger(trigger: RecTrigger): void;
  abstract invalidate(): void;
  abstract dispose(): void;
  abstract settleCleanup(): Promise<boolean>;
}
