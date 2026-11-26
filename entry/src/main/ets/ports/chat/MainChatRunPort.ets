import { AgentRunResult } from '../../agent-core/runtime/AgentRuntimeTypes';
import { CloudChatMessage, CloudModelPort } from '../model/CloudModelPort';
import { CloudModelConfig } from '../model/CloudModelConfig';
import { ChatTool, ChatToolExecutionContext } from '../../utils/ChatToolRegistry';
import { FileStorePort } from '../../agent-core/ports/AgentPorts';
import { ChatOrchestratorEvent } from './ChatOrchestratorPort';
import { ManagedCancellationToken } from '../../agent-core/runtime/OperationLifecycle';

export interface MainChatRunOptions {
  client: CloudModelPort;
  config: CloudModelConfig;
  sessionId: string;
  operationId: string;
  cancellation?: ManagedCancellationToken;
  messages: CloudChatMessage[];
  requestText: string;
  imageDataUrls: string[];
  imagePaths?: string[];
  tools: ChatTool[];
  toolContext: ChatToolExecutionContext;
  fileStore?: FileStorePort;
  onPluginError: (message: string) => void;
  onEvent: (event: ChatOrchestratorEvent) => void;
}

export abstract class MainChatRunPort {
  abstract run(options: MainChatRunOptions): Promise<AgentRunResult>;
}
