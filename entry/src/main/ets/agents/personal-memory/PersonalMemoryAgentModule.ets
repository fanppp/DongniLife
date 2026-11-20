import { AgentModule, AgentModuleManifest, AgentService, AgentUiDescriptor } from '../../agent-core/module/AgentModule';
import { AgentPlugin } from '../../agent-core/runtime/AgentPlugin';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { AgentRuntimeSpec } from '../../agent-core/runtime/AgentRuntimeTypes';

const PERSONAL_MEMORY_MANIFEST: AgentModuleManifest = {
  id: 'personal-memory',
  version: '1.0.0',
  displayName: '个人记忆助手',
  description: '通过 A2A 只读查询已同步的个人记忆，受授权和隐私边界限制。',
  apiVersion: 1,
  uiMode: 'domain',
  capabilities: ['a2a', 'read-only-memory', 'privacy-gate']
};

class PersonalMemoryService implements AgentService {
  readonly agentId: string = 'personal-memory';
}

/** Metadata module for the A2A extension; execution remains owned by its ability. */
export class PersonalMemoryAgentModule implements AgentModule {
  readonly manifest: AgentModuleManifest = PERSONAL_MEMORY_MANIFEST;

  createSpec(_scope: AgentScope): AgentRuntimeSpec {
    return {
      systemPrompt: '', model: 'configured-planner', maxTokens: 2048,
      temperature: 0, maxIterations: 6, stream: false, tools: [], plugins: []
    };
  }

  createPlugins(_scope: AgentScope): AgentPlugin[] { return []; }
  createService(_scope: AgentScope): AgentService { return new PersonalMemoryService(); }
  createUiDescriptor(): AgentUiDescriptor {
    return { routeName: 'agents/personal-memory', iconResource: 'memory', entryType: 'PersonalMemoryAgentAbility' };
  }
}
