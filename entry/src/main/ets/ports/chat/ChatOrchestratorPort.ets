import { AgentRuntimeSpec, AgentRunResult, RuntimeMessage } from '../../agent-core/runtime/AgentRuntimeTypes';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { CloudModelPort } from '../model/CloudModelPort';
import { CloudModelConfig } from '../model/CloudModelConfig';
import { FileStorePort } from '../../agent-core/ports/AgentPorts';
import { ManagedCancellationToken } from '../../agent-core/runtime/OperationLifecycle';

export interface ChatOrchestratorEvent {
  kind: string;
  content?: string;
  toolName?: string;
  argumentsText?: string;
}

export interface ChatOrchestratorRunOptions {
  modelClient: CloudModelPort;
  config: CloudModelConfig;
  messages: RuntimeMessage[];
  requestText: string;
  scope: AgentScope;
  cancellation?: ManagedCancellationToken;
  imageDataUrls?: string[];
  imagePaths?: string[];
  spec: AgentRuntimeSpec;
  onEvent: (event: ChatOrchestratorEvent) => void;
  onPluginError?: (message: string) => void;
  fileStore?: FileStorePort;
}

export abstract class ChatOrchestratorPort {
  abstract run(options: ChatOrchestratorRunOptions): Promise<AgentRunResult>;
}
