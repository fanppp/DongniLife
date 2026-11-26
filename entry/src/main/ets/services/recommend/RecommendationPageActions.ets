import { MainRecommendationViewModel } from './MainRecommendationViewModel';

export class RecommendationPageActions {
  private readonly recommendation: MainRecommendationViewModel;
  constructor(recommendation: MainRecommendationViewModel) { this.recommendation = recommendation; }
  initialize(filesDir: string): void { this.recommendation.initialize(filesDir); }
  refresh(): Promise<void> { return this.recommendation.refresh(); }
  invalidate(): void { this.recommendation.invalidate(); }
  feedback(poolItemId: string, kind: string): Promise<void> { return this.recommendation.feedback(poolItemId, kind); }
  expressDetected(): void { this.recommendation.expressDetected(); }
}
