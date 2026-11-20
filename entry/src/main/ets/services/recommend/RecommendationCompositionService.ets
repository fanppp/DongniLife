import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { RecService } from '../../recommend/RecService';
import { RecScenarioDeps } from '../../recommend/RecTypes';
import { MealScenario } from '../../recommend/meal/MealScenario';
import { ExpressScenario } from '../../recommend/express/ExpressScenario';
import { TripScenario } from '../../recommend/trip/TripScenario';

export class RecommendationCompositionService {
  static create(storage: DataManagerStorage, filesDir: string,
    depsProvider: (scenarioId: string) => RecScenarioDeps): RecService {
    let service = new RecService(storage, filesDir, depsProvider);
    service.register(new MealScenario(storage));
    service.register(new ExpressScenario(storage, (): string => filesDir));
    service.register(new TripScenario(storage, (): string => filesDir));
    return service;
  }
}
