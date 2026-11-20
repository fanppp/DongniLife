import { AgentModule, AgentModuleManifest, AgentService, AgentUiDescriptor } from '../../agent-core/module/AgentModule';
import { AgentPlugin } from '../../agent-core/runtime/AgentPlugin';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { AgentRuntimeSpec, RuntimeTool } from '../../agent-core/runtime/AgentRuntimeTypes';

const MAIN_MANIFEST: AgentModuleManifest = {
  id: 'main',
  version: '1.0.0',
  displayName: '主助手',
  description: '懂你 Life 的主对话助手，负责通用问答和 Agent 路由。',
  apiVersion: 1,
  uiMode: 'chat',
  capabilities: ['chat', 'memory', 'agent-routing', 'image-input']
};

class MainAgentService implements AgentService {
  readonly agentId: string = 'main';
}

export class MainAgentModule implements AgentModule {
  readonly manifest: AgentModuleManifest = MAIN_MANIFEST;

  createSpec(_scope: AgentScope): AgentRuntimeSpec {
    return {
      systemPrompt: '',
      model: 'configured-planner',
      maxTokens: 4096,
      temperature: 0,
      maxIterations: 30,
      stream: true,
      tools: [],
      plugins: []
    };
  }

  createRuntimeSpec(scope: AgentScope, model: string, tools: RuntimeTool[], stream: boolean): AgentRuntimeSpec {
    let spec = this.createSpec(scope);
    return {
      systemPrompt: spec.systemPrompt,
      model: model,
      maxTokens: spec.maxTokens,
      temperature: spec.temperature,
      maxIterations: spec.maxIterations,
      stream: stream,
      tools: tools.slice(),
      plugins: this.createPlugins(scope)
    };
  }

  createPlugins(_scope: AgentScope): AgentPlugin[] { return []; }

  createService(_scope: AgentScope): AgentService { return new MainAgentService(); }

  createUiDescriptor(): AgentUiDescriptor {
    return { routeName: 'chat', iconResource: 'chat', entryType: 'ChatPage' };
  }
}
