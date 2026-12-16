import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { CloudModelPort } from '../../ports/model/CloudModelPort';
import { CloudModelConfig } from '../../utils/CloudModelClient';
import { AgentModuleRegistry } from '../../agent-core/module/AgentModule';
import { MainAgentModule } from '../../agents/main/MainAgentModule';
import { HealthAgentModule } from '../../agents/health/HealthAgentModule';
import { TravelAgentModule } from '../../agents/travel/TravelAgentModule';
import { PersonalMemoryAgentModule } from '../../agents/personal-memory/PersonalMemoryAgentModule';
import { AgentDirectory } from './AgentDirectory';
import { AgentDeps } from '../../adapters/agent/AgentAdapterTypes';
import { createAgentModuleAdapter, AgentAdapterBundle } from '../../adapters/agent/AgentAdapterFactory';
import { RuntimeAgentTarget } from '../../adapters/agent/RuntimeAgentTarget';
import { AgentTargetRegistry } from '../../adapters/agent/AgentTargetRegistry';
import { AgentConcurrencyPort } from '../../agent-core/runtime/AgentRuntimeTypes';
import { PhotoTimePort } from '../../ports/platform/PhotoTimePort';
import { photoTakenAtIso } from '../../domain/health/PhotoTime';
import type { TravelPlanningService } from '../../domain/travel/TravelPlanningService';

export interface AgentCompositionResult {
  directory: AgentDirectory;
  targets: AgentTargetRegistry;
  bundles: AgentAdapterBundle[];
}

export class AgentCompositionService {
  static initialize(filesDir: string, storage: DataManagerStorage, modelPort: CloudModelPort,
    configProvider: () => CloudModelConfig, concurrency?: AgentConcurrencyPort,
    onCleanupBlocked?: (retry: () => Promise<boolean>) => () => void,
    travelPlanning?: TravelPlanningService): AgentCompositionResult {
    let directory = new AgentDirectory(storage);
    let main = new MainAgentModule();
    let health = new HealthAgentModule();
    // 旅游 Agent 经共享的规划服务执行命令：主 Agent 转交、旅游 Agent 直聊和首页入口读写同一份数据。
    let travel = new TravelAgentModule(travelPlanning);
    let personalMemory = new PersonalMemoryAgentModule();
    directory.register(health.manifest);
    directory.register(travel.manifest);
    // The A2A extension is a module, but it is not a sandbox chat target and
    // therefore must not appear in the AgentsPage directory projection.

    let modules = new AgentModuleRegistry();
    modules.register(main);
    modules.register(health);
    modules.register(travel);
    modules.register(personalMemory);

    let deps: AgentDeps = {
      modelPort: modelPort,
      storage: storage,
      filesDirProvider: (): string => filesDir,
      configProvider: configProvider,
      concurrency: concurrency,
      onCleanupBlocked: onCleanupBlocked
    };
    let healthBundle = createAgentModuleAdapter(health, storage, filesDir, deps);
    let travelBundle = createAgentModuleAdapter(travel, storage, filesDir, deps);
    const photoTime: PhotoTimePort = { takenAt: photoTakenAtIso };
    let healthTarget = new RuntimeAgentTarget(healthBundle.spec, healthBundle.runtimeSpec,
      healthBundle.runtime, healthBundle.scopeFactory, undefined, (): Promise<void> => healthBundle.auditSubscriber.flush(),
      (): void => healthBundle.refreshSystemPrompt(), photoTime);
    let travelTarget = new RuntimeAgentTarget(travelBundle.spec, travelBundle.runtimeSpec,
      travelBundle.runtime, travelBundle.scopeFactory, undefined, (): Promise<void> => travelBundle.auditSubscriber.flush(),
      (): void => travelBundle.refreshSystemPrompt(), photoTime);
    healthTarget.subscribe((event): void => { healthBundle.auditSubscriber.onEvent(event); });
    travelTarget.subscribe((event): void => { travelBundle.auditSubscriber.onEvent(event); });
    let targets = new AgentTargetRegistry();
    targets.register(healthTarget);
    targets.register(travelTarget);
    return { directory: directory, targets: targets,
      bundles: [healthBundle, travelBundle] };
  }
}

