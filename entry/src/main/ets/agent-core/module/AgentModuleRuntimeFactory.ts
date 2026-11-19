import { AgentModule } from './AgentModule';
import { AgentScope } from '../runtime/AgentScope';
import { AgentRuntime } from '../runtime/AgentRuntime';
import { AgentRuntimeDeps } from '../runtime/AgentRuntimeTypes';
import { PluginFailureHandler, PluginHost } from '../runtime/AgentPlugin';

export interface AgentModuleRuntimeBundle {
  runtime: AgentRuntime;
  spec: ReturnType<AgentModule['createSpec']>;
  service: ReturnType<AgentModule['createService']>;
  ui: ReturnType<AgentModule['createUiDescriptor']>;
  dispose(): Promise<void>;
}

export class AgentModuleRuntimeFactory {
  private failureHandler: PluginFailureHandler;

  constructor(failureHandler: PluginFailureHandler) {
    this.failureHandler = failureHandler;
  }

  create(module: AgentModule, scope: AgentScope, deps: AgentRuntimeDeps): AgentRuntime {
    // Force module configuration to be resolved against this immutable scope before wiring plugins.
    module.createSpec(scope);
    let plugins = module.createPlugins(scope);
    let runtimeDeps: AgentRuntimeDeps = {
      model: deps.model,
      session: deps.session,
      emit: deps.emit,
      pluginHost: new PluginHost(plugins, this.failureHandler),
      checkpointStore: deps.checkpointStore,
      concurrency: deps.concurrency,
      retryPolicy: deps.retryPolicy,
      recorder: deps.recorder,
      mcpCatalog: deps.mcpCatalog,
      circuitBreaker: deps.circuitBreaker,
      modelTimeoutMs: deps.modelTimeoutMs,
      eventSinks: deps.eventSinks
    };
    return new AgentRuntime(runtimeDeps);
  }

  createBundle(module: AgentModule, scope: AgentScope, deps: AgentRuntimeDeps): AgentModuleRuntimeBundle {
    let spec = module.createSpec(scope);
    let runtime = this.create(module, scope, deps);
    let service = module.createService(scope);
    return {
      runtime: runtime,
      spec: spec,
      service: service,
      ui: module.createUiDescriptor(),
      dispose: async (): Promise<void> => {
        if (service.dispose !== undefined) {
          await service.dispose();
        }
        await scope.resources.dispose();
      }
    };
  }
}
