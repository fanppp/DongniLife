import { AgentRunResult } from '../../agent-core/runtime/AgentRuntimeTypes';
import { ManagedCancellationToken } from '../../agent-core/runtime/OperationLifecycle';
import { ChatOrchestratorEvent } from './ChatOrchestratorPort';
import { CloudChatMessage } from '../model/CloudModelPort';

export interface MainChatExecutionRequest {
  sessionId: string;
  operationId: string;
  cancellation: ManagedCancellationToken;
  messages: CloudChatMessage[];
  requestText: string;
  imageDataUrls: string[];
  imagePaths?: string[];
  onPluginError: (message: string) => void;
  onEvent: (event: ChatOrchestratorEvent) => void;
}

export interface MainChatExecutionPort {
  run(request: MainChatExecutionRequest): Promise<AgentRunResult>;
}
