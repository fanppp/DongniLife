import { AgentMemoryEntry } from './AgentMemoryEntry';

// Agent 框架全部命名类型（设计稿 docs/AgentsDesign.md §4）。
// ArkTS 严格模式：不用索引签名、不用匿名对象字面量、JSON 解析先落命名 interface。

// —— 审计 ——
export interface AgentToolCallRecord {
  toolName: string;
  argumentsText: string;
  success: boolean;
  terminal: boolean;
  contentPreview: string;
}

export interface AgentAuditEvent {
  seq: number;
  at: string;
  kind: string; // 'trace' | 'tool' | 'error'
  payload: string;
}

export interface AgentAuditRecord {
  schemaVersion?: number;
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
  toolCalls: AgentToolCallRecord[];
  reachedLimit: boolean;
  finishReason: string; // 'running' | 'stop' | 'tool_terminal' | 'limit' | 'loop_detected' | 'error'
  content: string;
  memoryEntryCount: number;
  toolCallsComplete: boolean;
}

// ChatToolRegistry.errorResult 的固定错误载荷形态，用于 success 判定（设计稿 §7b 步骤7）。
export interface AgentToolResultProbe {
  ok?: boolean;
  error?: string;
}

export interface AgentOverview {
  id: string;
  displayName: string;
  description: string;
  memoryCount: number;
  auditCount: number;
}

// 智能体页详情视图数据（只读投影，不含 sha 等内部字段）。
export interface AgentAuditSummary {
  runId: string;
  startedAt: string;
  finishReason: string;
  userMessage: string;
  content: string;
  toolCalls: AgentToolCallRecord[];
}

export interface AgentDetail {
  id: string;
  displayName: string;
  description: string;
  memoryEntries: AgentMemoryEntry[];
  audits: AgentAuditSummary[];
}

export interface AgentRunResult {
  runId: string;
  agentId: string;
  content: string;
  iterations: number;
  toolCallCount: number;
  reachedLimit: boolean;
  finishReason: string;
  auditPersisted: boolean;
}

// Agent 聊天页的一轮消息（role: 'user' | 'assistant'）。imagePaths 为用户消息
// 归档后的本地路径（沙箱 assets/），供气泡缩略图展示；多轮持久化在沙箱 sessions/。
export interface AgentChatTurn {
  role: string;
  text: string;
  imagePaths?: string[];
}

/** 本轮一次工具调用的客观事实（Runtime 从工具真实返回采集，不经过模型）。 */
export interface AgentToolFact {
  toolName: string;
  toolCallId: string;
  success: boolean;
  /** 工具结构化返回原文（截断），供上层按工具语义判定业务事实。 */
  content: string;
}

/** 直达子智能体一轮的结果：content 是最终回答；toolFacts 是客观事实（Runtime 采集，非模型自述）。 */
export interface AgentSendOutcome {
  content: string;
  /** 本轮全部工具调用事实。业务"是否真完成"以此为准，不信模型说"已保存"。 */
  toolFacts: AgentToolFact[];
}
