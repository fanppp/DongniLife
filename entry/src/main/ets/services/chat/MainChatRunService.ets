import { AgentRuntimeSpec, AgentRunResult } from '../../agent-core/runtime/AgentRuntimeTypes';
import { AgentScopeFactory } from '../../agent-core/module/AgentScopeFactory';
import { ChatOrchestratorPort } from '../../ports/chat/ChatOrchestratorPort';
import { MainChatRunOptions, MainChatRunPort } from '../../ports/chat/MainChatRunPort';
import { MainAgentModule } from '../../agents/main/MainAgentModule';
import { ChatToolRuntimeAdapter } from '../../adapters/agent/AgentRuntimeAdapters';
import { cloudMessagesToRuntime } from '../../adapters/agent/AgentRuntimeAdapters';
import { FileStorePort } from '../../agent-core/ports/AgentPorts';

export class MainChatRunService extends MainChatRunPort {
  private orchestrator: ChatOrchestratorPort;
  private readonly fileStoreFactory: () => FileStorePort;
  private readonly scopeFactory: AgentScopeFactory;

  constructor(orchestrator: ChatOrchestratorPort, fileStoreFactory: () => FileStorePort, scopeFactory: AgentScopeFactory) {
    super();
    this.orchestrator = orchestrator;
    this.fileStoreFactory = fileStoreFactory;
    this.scopeFactory = scopeFactory;
  }

  async run(options: MainChatRunOptions): Promise<AgentRunResult> {
    let runtimeTools: ChatToolRuntimeAdapter[] = [];
    for (let i = 0; i < options.tools.length; i++) {
      runtimeTools.push(new ChatToolRuntimeAdapter(options.tools[i], options.toolContext));
    }
    let scope = this.scopeFactory.create({ agentId: 'main', userId: 'local-user', sessionId: options.sessionId,
      runId: options.operationId });
    let module = new MainAgentModule();
    let spec: AgentRuntimeSpec = module.createRuntimeSpec(scope, options.config.plannerModel,
      runtimeTools, true);
    let fileStore: FileStorePort = options.fileStore === undefined ? this.fileStoreFactory() : options.fileStore;
    return this.orchestrator.run({ modelClient: options.client, config: options.config,
      messages: cloudMessagesToRuntime(options.messages), requestText: options.requestText, scope: scope,
      cancellation: options.cancellation,
      imageDataUrls: options.imageDataUrls, imagePaths: options.imagePaths, fileStore: fileStore, spec: spec,
      onPluginError: options.onPluginError, onEvent: options.onEvent });
  }
}
