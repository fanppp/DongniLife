import { AgentAuditRecord, AgentToolCallRecord } from './AgentTypes';

export interface LegacyAuditRecord {
  schemaVersion?: number;
  runId?: string;
  agentId?: string;
  startedAt?: string;
  finishedAt?: string;
  userMessage?: string;
  systemPromptSha256?: string;
  model?: string;
  registeredTools?: string[];
  iterations?: number;
  toolCallCount?: number;
  toolCalls?: AgentToolCallRecord[];
  reachedLimit?: boolean;
  finishReason?: string;
  content?: string;
  memoryEntryCount?: number;
  toolCallsComplete?: boolean;
}

function text(value: string | undefined): string { return typeof value === 'string' ? value : ''; }
function count(value: number | undefined): number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 ? value : 0;
}

export function normalizeAgentAuditRecord(raw: LegacyAuditRecord | null, agentId: string, runId: string): AgentAuditRecord | null {
  if (raw === null || typeof raw !== 'object' || raw.runId !== runId || raw.agentId !== agentId ||
    (raw.schemaVersion !== undefined && raw.schemaVersion !== 1)) return null;
  let calls: AgentToolCallRecord[] = [];
  if (Array.isArray(raw.toolCalls)) {
    for (let i = 0; i < raw.toolCalls.length; i++) {
      let call = raw.toolCalls[i];
      if (call === null || typeof call !== 'object' || typeof call.toolName !== 'string') continue;
      calls.push({ toolName: call.toolName, argumentsText: text(call.argumentsText), success: call.success === true,
        terminal: call.terminal === true, contentPreview: text(call.contentPreview) });
    }
  }
  let tools: string[] = Array.isArray(raw.registeredTools) ? raw.registeredTools.filter(
    (value: string): boolean => typeof value === 'string') : [];
  let total = count(raw.toolCallCount);
  return { schemaVersion: 1, runId: runId, agentId: agentId, startedAt: text(raw.startedAt),
    finishedAt: text(raw.finishedAt), userMessage: text(raw.userMessage), systemPromptSha256: text(raw.systemPromptSha256),
    model: text(raw.model), registeredTools: tools, iterations: count(raw.iterations), toolCallCount: total,
    toolCalls: calls, reachedLimit: raw.reachedLimit === true, finishReason: text(raw.finishReason),
    content: text(raw.content), memoryEntryCount: count(raw.memoryEntryCount),
    toolCallsComplete: raw.toolCallsComplete === true && calls.length === total };
}
