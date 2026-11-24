import { HomePlannerPort } from '../../ports/model/HomePlannerPort';

export class PlannerConnectionTestUseCase {
  private readonly planner: HomePlannerPort;
  constructor(planner: HomePlannerPort) { this.planner = planner; }

  test(): Promise<string> {
    return this.planner.completePrompt('请只回复 ok');
  }
}
