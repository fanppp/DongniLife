import { AppModuleLogger } from '../utils/AppLogger';
import { ChatTool } from '../utils/ChatToolRegistry';
import { SubAgentSandbox } from './SubAgentSandbox';
import { SubAgentMemory, SubAgentMemoryEntry } from './SubAgentMemory';
import { SubAgentAudit } from './SubAgentAudit';

// 子 Agent 框架全部命名类型（设计稿 docs/SubAgentsDesign.md §4）。
// ArkTS 严格模式：不用索引签名、不用匿名对象字面量、JSON 解析先落命名 interface。

// —— 审计 ——
export interface SubAgentToolCallRecord {
  toolName: string;
  argumentsText: string;
  success: boolean;
  terminal: boolean;
  contentPreview: string;
}

export interface SubAgentAuditEvent {
  seq: number;
  at: string;
  kind: string; // 'trace' | 'tool' | 'error'
  payload: string;
}

export interface SubAgentAuditRecord {
  runId: string;
  agentId: string;
  startedAt: string;
  finishedAt: string;
  userMessage: string;
  systemPromptSha256: string;
  model: string;
  registeredTools: string[];
  iterations: number;
  toolCallCount: number;
  toolCalls: SubAgentToolCallRecord[];
  reachedLimit: boolean;
  finishReason: string; // 'running' | 'stop' | 'tool_terminal' | 'limit' | 'error'
  content: string;
  memoryEntryCount: number;
  toolCallsComplete: boolean;
}

// ChatToolRegistry.errorResult 的固定错误载荷形态，用于 success 判定（设计稿 §7b 步骤7）。
export interface SubAgentToolResultProbe {
  ok?: boolean;
  error?: string;
}

// —— 运行环境 / 定义 / 结果 ——
export interface SubAgentToolEnv {
  sandbox: SubAgentSandbox;
  memory: SubAgentMemory;
  audit?: SubAgentAudit; // 旧 Runner 路径用；harness 路径审计走事件订阅者，不注入
  log: AppModuleLogger;
  filesDir: string; // 宿主 filesDir（非 sandbox.root）：领域工具写沙箱外共享数据用（如 trip 信号）
}

export interface SubAgentSpec {
  id: string; // 仅 [a-z0-9-]，也是沙箱目录名
  displayName: string;
  description: string; // 能力与边界一句话说明，供智能体页展示
  systemPrompt: string;
  maxIterations: number;
  maxTokens: number;
  enableThinking: boolean;
  createTools: (env: SubAgentToolEnv) => ChatTool[];
}

export interface SubAgentOverview {
  id: string;
  displayName: string;
  description: string;
  memoryCount: number;
  auditCount: number;
}

// 智能体页详情视图数据（只读投影，不含 sha 等内部字段）。
export interface SubAgentAuditSummary {
  runId: string;
  startedAt: string;
  finishReason: string;
  userMessage: string;
  content: string;
  toolCalls: SubAgentToolCallRecord[];
}

export interface SubAgentDetail {
  id: string;
  displayName: string;
  description: string;
  memoryEntries: SubAgentMemoryEntry[];
  audits: SubAgentAuditSummary[];
}

export interface SubAgentRunResult {
  runId: string;
  agentId: string;
  content: string;
  iterations: number;
  toolCallCount: number;
  reachedLimit: boolean;
  finishReason: string;
  auditPersisted: boolean;
}

// 子 Agent 聊天页的一轮消息（role: 'user' | 'assistant'）。imagePaths 为用户消息
// 归档后的本地路径（沙箱 assets/），供气泡缩略图展示；多轮持久化在沙箱 sessions/。
export interface SubAgentChatTurn {
  role: string;
  text: string;
  imagePaths?: string[];
}

// —— 评测 ——
export interface SubAgentScriptToolCall {
  name: string;
  argumentsText: string;
}

export interface SubAgentScriptStep {
  content: string;
  toolCalls: SubAgentScriptToolCall[]; // 空数组 = 终止循环
}

export interface SubAgentEvalCase {
  name: string;
  userMessage: string;
  script: SubAgentScriptStep[];
  expectContentContains: string[];
  expectToolsUsed: string[];
  forbidToolsUsed: string[];
}

export interface SubAgentEvalFailure {
  caseName: string;
  reason: string;
}

export interface SubAgentEvalReport {
  agentId: string;
  passed: number;
  failed: number;
  failures: SubAgentEvalFailure[];
}
