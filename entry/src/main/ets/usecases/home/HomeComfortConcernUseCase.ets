import { IndexedEvent } from '../../datamanager/DataManagerTypes';
import { HomePlannerPort } from '../../ports/model/HomePlannerPort';
import { HomeComfortConcern, buildHomeComfortConcernPrompt, parseHomeComfortConcerns } from './HomeEmotionalSupport';

export class HomeComfortConcernUseCase {
  private readonly planner: HomePlannerPort;
  constructor(planner: HomePlannerPort) { this.planner = planner; }

  async generate(events: IndexedEvent[], dateKey: string, nextBatchId: () => string): Promise<HomeComfortConcern[]> {
    let prompt = buildHomeComfortConcernPrompt(events, dateKey);
    let response = await this.planner.completePrompt(prompt);
    return parseHomeComfortConcerns(response, nextBatchId(), events);
  }
}
