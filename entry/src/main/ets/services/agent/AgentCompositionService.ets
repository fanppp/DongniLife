import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { CloudModelConfig, CloudModelPort } from '../../utils/CloudModelClient';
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

export interface AgentCompositionResult {
  directory: AgentDirectory;
  modules: AgentModuleRegistry;
  targets: AgentTargetRegistry;
  bundles: AgentAdapterBundle[];
}

export class AgentCompositionService {
  static initialize(filesDir: string, storage: DataManagerStorage, modelPort: CloudModelPort,
    configProvider: () => CloudModelConfig): AgentCompositionResult {
    let directory = new AgentDirectory(storage);
    let main = new MainAgentModule();
    let health = new HealthAgentModule();
    let travel = new TravelAgentModule();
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
      configProvider: configProvider
    };
    let healthBundle = createAgentModuleAdapter(health, storage, filesDir, deps);
    let travelBundle = createAgentModuleAdapter(travel, storage, filesDir, deps);
    let healthTarget = new RuntimeAgentTarget(healthBundle.spec, healthBundle.runtimeSpec,
      healthBundle.runtime, healthBundle.scopeFactory);
    let travelTarget = new RuntimeAgentTarget(travelBundle.spec, travelBundle.runtimeSpec,
      travelBundle.runtime, travelBundle.scopeFactory);
    healthTarget.subscribe((event): void => { healthBundle.auditSubscriber.onEvent(event); });
    travelTarget.subscribe((event): void => { travelBundle.auditSubscriber.onEvent(event); });
    let targets = new AgentTargetRegistry();
    targets.register(healthTarget);
    targets.register(travelTarget);
    return { directory: directory, modules: modules, targets: targets,
      bundles: [healthBundle, travelBundle] };
  }
}
