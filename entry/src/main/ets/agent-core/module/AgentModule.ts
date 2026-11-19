import { AgentPlugin } from '../runtime/AgentPlugin';
import { AgentScope } from '../runtime/AgentScope';
import { AgentRuntime } from '../runtime/AgentRuntime';
import { AgentRuntimeDeps, AgentRuntimeSpec } from '../runtime/AgentRuntimeTypes';

export interface AgentModuleManifest {
  id: string;
  version: string;
  displayName: string;
  description: string;
  apiVersion: number;
  uiMode: 'chat' | 'domain' | 'hybrid';
  capabilities: string[];
}

export interface AgentUiDescriptor {
  routeName: string;
  iconResource: string;
  entryType: string;
}

export interface AgentService {
  readonly agentId: string;
  dispose?(): Promise<void>;
}

export interface AgentModule {
  readonly manifest: AgentModuleManifest;
  createSpec(scope: AgentScope): AgentRuntimeSpec;
  createPlugins(scope: AgentScope): AgentPlugin[];
  createService(scope: AgentScope): AgentService;
  createUiDescriptor(): AgentUiDescriptor;
  // Transitional compatibility: legacy ETS harnesses may supply the runtime
  // until their model/session/tool adapters move behind agent-core ports.
  createRuntime?(scope: AgentScope, deps: AgentRuntimeDeps): AgentRuntime;
}

export class AgentModuleRegistry {
  private modules: AgentModule[] = [];

  register(module: AgentModule): void {
    this.validate(module.manifest);
    if (this.get(module.manifest.id) !== null) {
      throw new Error('Agent module already registered: ' + module.manifest.id);
    }
    this.modules.push(module);
  }

  get(id: string): AgentModule | null {
    for (let i = 0; i < this.modules.length; i++) {
      if (this.modules[i].manifest.id === id) {
        return this.modules[i];
      }
    }
    return null;
  }

  list(): AgentModule[] {
    return this.modules.slice();
  }

  private validate(manifest: AgentModuleManifest): void {
    if (manifest.id.trim().length === 0 || manifest.version.trim().length === 0) {
      throw new Error('Agent module id and version are required.');
    }
    if (manifest.apiVersion <= 0) {
      throw new Error('Agent module apiVersion must be positive: ' + manifest.id);
    }
    if (manifest.capabilities.some((item: string): boolean => item.trim().length === 0)) {
      throw new Error('Agent module capabilities cannot contain empty values: ' + manifest.id);
    }
  }
}
