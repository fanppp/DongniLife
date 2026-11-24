import { RecScenarioDeps } from '../../recommend/RecTypes';

export interface RecommendationScenarioPort {
  forScenario(scenarioId: string): RecScenarioDeps;
}
