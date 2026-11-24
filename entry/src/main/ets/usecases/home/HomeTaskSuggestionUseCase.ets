import { IndexedEvent, HomeDomainViewModel } from '../../datamanager/DataManagerTypes';
import { HomeTaskSuggestion, buildHomeTaskSuggestionPrompt, parseHomeTaskSuggestions } from '../../domain/home/HomeTaskSuggestion';
import { HomePlannerPort } from '../../ports/model/HomePlannerPort';

export class HomeTaskSuggestionUseCase {
  private readonly planner: HomePlannerPort;

  constructor(planner: HomePlannerPort) { this.planner = planner; }

  async generate(events: IndexedEvent[], domains: HomeDomainViewModel[], previous: HomeTaskSuggestion[],
    dateKey: string, nextBatchId: () => string): Promise<HomeTaskSuggestion[]> {
    let previousTasks = previous.map((item: HomeTaskSuggestion): string => item.task);
    let prompt = buildHomeTaskSuggestionPrompt(events, domains, previousTasks, dateKey, previous);
    let response = await this.planner.completePrompt(prompt);
    return parseHomeTaskSuggestions(response, nextBatchId(), previousTasks, events, domains, previous);
  }
}
