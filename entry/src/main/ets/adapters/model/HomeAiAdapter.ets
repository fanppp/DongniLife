import { HomeAiPort } from '../../ports/model/HomeAiPort';
import { HomeDomainViewModel, IndexedEvent } from '../../datamanager/DataManagerTypes';
import { HomeTaskSuggestion } from '../../domain/home/HomeTaskSuggestion';
import { HomeComfortChatMessage, HomeComfortConcern } from '../../usecases/home/HomeEmotionalSupport';
import { HomeComfortChatResult, HomeComfortChatUseCase } from '../../usecases/home/HomeComfortChatUseCase';
import { HomeComfortConcernUseCase } from '../../usecases/home/HomeComfortConcernUseCase';
import { HomeTaskSuggestionUseCase } from '../../usecases/home/HomeTaskSuggestionUseCase';
import { MainCloudGateway } from '../../ports/model/MainCloudGateway';
import { CloudModelConfig, cloudPlannerApiKey } from '../../ports/model/CloudModelConfig';
import { HomePlannerAdapter } from './HomePlannerAdapter';
import { ModelOperationRunnerPort } from '../../ports/model/ModelOperationRunnerPort';

export class HomeAiAdapter implements HomeAiPort {
  private readonly gateway: MainCloudGateway;
  private readonly readConfig: () => CloudModelConfig;
  private readonly runner: ModelOperationRunnerPort;
  constructor(gateway: MainCloudGateway, readConfig: () => CloudModelConfig, runner: ModelOperationRunnerPort) {
    this.gateway = gateway;
    this.readConfig = readConfig;
    this.runner = runner;
  }
  private planner(operationId?: string): HomePlannerAdapter {
    let config = this.readConfig();
    if (config.plannerBaseUrl.trim().length === 0 || cloudPlannerApiKey(config).trim().length === 0) {
      throw new Error('请先在“我的”中配置 Planner 服务');
    }
    return new HomePlannerAdapter(this.gateway, config, operationId);
  }
  ensureReady(): void { this.planner(); }
  cancelAll(): void { this.runner.cancelAll(); }
  settleCleanup(): Promise<boolean> { return this.runner.settleCleanup(); }
  private run<T>(action: (planner: HomePlannerAdapter) => Promise<T>): Promise<T> {
    return this.runner.run<T>((operationId: string, _acceptsEvents: () => boolean): Promise<T> =>
      action(this.planner(operationId)));
  }
  suggest(events: IndexedEvent[], domains: HomeDomainViewModel[], previous: HomeTaskSuggestion[],
    dateKey: string, nextBatchId: () => string): Promise<HomeTaskSuggestion[]> {
    return this.run<HomeTaskSuggestion[]>((planner: HomePlannerAdapter): Promise<HomeTaskSuggestion[]> =>
      new HomeTaskSuggestionUseCase(planner).generate(events, domains, previous, dateKey, nextBatchId));
  }
  concerns(events: IndexedEvent[], dateKey: string, nextBatchId: () => string): Promise<HomeComfortConcern[]> {
    return this.run<HomeComfortConcern[]>((planner: HomePlannerAdapter): Promise<HomeComfortConcern[]> =>
      new HomeComfortConcernUseCase(planner).generate(events, dateKey, nextBatchId));
  }
  reply(concern: HomeComfortConcern, history: HomeComfortChatMessage[], events: IndexedEvent[],
    dateKey: string): Promise<HomeComfortChatResult> {
    return this.run<HomeComfortChatResult>((planner: HomePlannerAdapter): Promise<HomeComfortChatResult> =>
      new HomeComfortChatUseCase(planner).send(concern, history, events, dateKey));
  }
}
