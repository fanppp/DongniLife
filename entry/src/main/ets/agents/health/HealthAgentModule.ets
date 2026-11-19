import { AgentModule, AgentModuleManifest, AgentService, AgentUiDescriptor } from '../../agent-core/module/AgentModule';
import { AgentPlugin } from '../../agent-core/runtime/AgentPlugin';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { AgentRuntimeSpec } from '../../agent-core/runtime/AgentRuntimeTypes';
import { createHealthAgentSpec } from './HealthAgentSpec';

class HealthService implements AgentService {
  readonly agentId: string = 'health';
}

const HEALTH_MANIFEST: AgentModuleManifest = {
  id: 'health',
  version: '1.0.0',
  displayName: '健康助手',
  description: '记录饮食、回答饮食历史、给一般性健康生活建议；不做医疗诊断和用药建议。',
  apiVersion: 1,
  uiMode: 'hybrid',
  capabilities: ['chat', 'memory', 'image-input', 'health-domain']
};

export class HealthAgentModule implements AgentModule {
  readonly manifest: AgentModuleManifest = HEALTH_MANIFEST;

  createSpec(_scope: AgentScope): AgentRuntimeSpec {
    let legacy = createHealthAgentSpec();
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
    return new HealthService();
  }

  createUiDescriptor(): AgentUiDescriptor {
    return {
      routeName: 'agents/health',
      iconResource: 'health',
      entryType: 'HealthAgentPage'
    };
  }
}
