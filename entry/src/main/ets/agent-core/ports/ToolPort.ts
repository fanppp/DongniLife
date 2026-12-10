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
  /**
   * 单个工具的执行时限（毫秒）。省略时沿用 spec.toolTimeoutMs；≤0 表示该工具不受工具级超时限制，
   * 供需要长时间运行的工具（如操作手机设备）声明——它们由自身的步数上限和对话总时限约束。
   */
  timeoutMs?: number;
}
