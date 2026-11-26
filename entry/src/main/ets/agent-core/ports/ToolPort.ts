import { CancellationToken } from '../runtime/CancellationToken';
import { ModelToolDefinition } from './AgentPorts';

export interface AgentToolContext {
  filesDir: string;
  sessionId: string;
  userMessage: string;
  imageDataUrls: string[];
  imagePaths?: string[];
  runId?: string;
  traceId?: string;
  userId?: string;
}

export interface AgentToolResult {
  content: string;
  success: boolean;
  terminal: boolean;
}

export interface AgentTool {
  definition: ModelToolDefinition;
  execute(callId: string, argumentsText: string, token: CancellationToken,
    context?: AgentToolContext): Promise<AgentToolResult>;
  setContext?(context: AgentToolContext): void;
}
