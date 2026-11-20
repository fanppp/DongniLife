import { AgentRuntimeSpec, AgentRunResult } from '../../agent-core/runtime/AgentRuntimeTypes';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { CloudChatMessage, CloudModelClient, CloudModelConfig } from '../../utils/CloudModelClient';
import { ChatTool, ChatToolExecutionContext } from '../../utils/ChatToolRegistry';
import { ChatOrchestrator, ChatOrchestratorEvent } from '../../pages/chat/ChatOrchestrator';
import { AgentRunService } from '../agent/AgentRunService';
import { MainAgentModule } from '../../agents/main/MainAgentModule';
import { ChatToolRuntimeAdapter } from '../../adapters/agent/AgentRuntimeAdapters';
import { DataManagerFileStoreAdapter } from '../../adapters/agent/DataManagerFileStoreAdapter';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { cloudMessagesToRuntime } from '../../adapters/agent/AgentRuntimeAdapters';
import { FileStorePort } from '../../agent-core/ports/AgentPorts';

export interface MainChatRunOptions {
  client: CloudModelClient;
  config: CloudModelConfig;
  storage: DataManagerStorage;
  filesDir: string;
  scope: AgentScope;
  messages: CloudChatMessage[];
  requestText: string;
  imageDataUrls: string[];
  tools: ChatTool[];
  toolContext: ChatToolExecutionContext;
  fileStore?: FileStorePort;
  onPluginError: (message: string) => void;
  onEvent: (event: ChatOrchestratorEvent) => void;
}

export class MainChatRunService {
  private orchestrator: ChatOrchestrator;

  constructor(runService: AgentRunService) { this.orchestrator = new ChatOrchestrator(runService); }

  async run(options: MainChatRunOptions): Promise<AgentRunResult> {
    let runtimeTools: ChatToolRuntimeAdapter[] = [];
    for (let i = 0; i < options.tools.length; i++) {
      runtimeTools.push(new ChatToolRuntimeAdapter(options.tools[i], options.toolContext));
    }
    let module = new MainAgentModule();
    let spec: AgentRuntimeSpec = module.createRuntimeSpec(options.scope, options.config.plannerModel,
      runtimeTools, true);
    let fileStore: FileStorePort = new DataManagerFileStoreAdapter(options.storage, options.filesDir);
    if (options.fileStore !== undefined) fileStore = options.fileStore;
    return this.orchestrator.run({ modelClient: options.client, config: options.config,
      messages: cloudMessagesToRuntime(options.messages), requestText: options.requestText, scope: options.scope,
      imageDataUrls: options.imageDataUrls, fileStore: fileStore, spec: spec,
      onPluginError: options.onPluginError, onEvent: options.onEvent });
  }
}
