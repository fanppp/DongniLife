import { AgentModule, AgentModuleManifest, AgentService, AgentUiDescriptor } from '../../agent-core/module/AgentModule';
import { AgentPlugin } from '../../agent-core/runtime/AgentPlugin';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { AgentRuntimeSpec } from '../../agent-core/runtime/AgentRuntimeTypes';
import { createTravelAgentSpec } from './TravelAgentSpec';

class TravelService implements AgentService {
  readonly agentId: string = 'travel';
}

const TRAVEL_MANIFEST: AgentModuleManifest = {
  id: 'travel',
  version: '1.0.0',
  displayName: '旅游助手',
  description: '制定旅行计划、安排逐日行程、旅途中动态调整建议；不执行预订、下单和支付。',
  apiVersion: 1,
  uiMode: 'hybrid',
  capabilities: ['chat', 'memory', 'travel-domain', 'calendar-signal']
};

export class TravelAgentModule implements AgentModule {
  readonly manifest: AgentModuleManifest = TRAVEL_MANIFEST;

  createSpec(_scope: AgentScope): AgentRuntimeSpec {
    let legacy = createTravelAgentSpec();
    return {
      systemPrompt: legacy.systemPrompt,
      model: 'configured-planner',
      maxTokens: legacy.maxTokens,
      temperature: 0,
      maxIterations: legacy.maxIterations,
      stream: false,
      tools: [],
      plugins: []
    };
  }

  createPlugins(_scope: AgentScope): AgentPlugin[] {
    return [];
  }

  createService(_scope: AgentScope): AgentService {
    return new TravelService();
  }

  createUiDescriptor(): AgentUiDescriptor {
    return {
      routeName: 'agents/travel',
      iconResource: 'travel',
      entryType: 'TravelAgentPage'
    };
  }
}
