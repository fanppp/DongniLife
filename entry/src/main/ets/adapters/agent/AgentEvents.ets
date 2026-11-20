import {
  AGENT_EVENT_CONTEXT_COMPRESSED,
  AGENT_EVENT_END,
  AGENT_EVENT_ERROR,
  AGENT_EVENT_MESSAGE_UPDATE,
  AGENT_EVENT_RUN_CANCELLED,
  AGENT_EVENT_START,
  AGENT_EVENT_THINKING_UPDATE,
  AGENT_EVENT_TOOL_END,
  AGENT_EVENT_TOOL_START,
  AGENT_EVENT_TURN_END,
  AGENT_EVENT_TURN_START,
  AgentEndEvent,
  AgentErrorEvent,
  AgentStartEvent,
  ContextCompressedEvent,
  MessageUpdateEvent,
  RunCancelledEvent,
  ThinkingUpdateEvent,
  ToolExecutionEndEvent,
  ToolExecutionStartEvent,
  TurnEndEvent,
  TurnStartEvent
} from './AgentHarnessTypes';

// 事件构造器（设计稿 §4.2）：ArkTS 严格模式禁匿名对象字面量与 Object.assign，
// 每种事件用显式具名 interface 全字段字面量构造。集中在此，保证字段齐全。

export function makeAgentStart(agentId: string, runId: string, at: number, userMessage: string,
  systemPromptSha256: string, model: string, registeredTools: string[]): AgentStartEvent {
  return {
    kind: AGENT_EVENT_START, agentId: agentId, runId: runId, at: at,
    userMessage: userMessage, systemPromptSha256: systemPromptSha256,
    model: model, registeredTools: registeredTools
  };
}

export function makeAgentEnd(agentId: string, runId: string, at: number, content: string,
  finishReason: string, iterations: number, toolCallCount: number, reachedLimit: boolean): AgentEndEvent {
  return {
    kind: AGENT_EVENT_END, agentId: agentId, runId: runId, at: at,
    content: content, finishReason: finishReason, iterations: iterations,
    toolCallCount: toolCallCount, reachedLimit: reachedLimit
  };
}

export function makeAgentError(agentId: string, runId: string, at: number, message: string): AgentErrorEvent {
  return { kind: AGENT_EVENT_ERROR, agentId: agentId, runId: runId, at: at, message: message };
}

export function makeRunCancelled(agentId: string, runId: string, at: number): RunCancelledEvent {
  return { kind: AGENT_EVENT_RUN_CANCELLED, agentId: agentId, runId: runId, at: at };
}

export function makeTurnStart(agentId: string, runId: string, at: number): TurnStartEvent {
  return { kind: AGENT_EVENT_TURN_START, agentId: agentId, runId: runId, at: at };
}

export function makeTurnEnd(agentId: string, runId: string, at: number, content: string): TurnEndEvent {
  return { kind: AGENT_EVENT_TURN_END, agentId: agentId, runId: runId, at: at, content: content };
}

export function makeMessageUpdate(agentId: string, runId: string, at: number, delta: string): MessageUpdateEvent {
  return { kind: AGENT_EVENT_MESSAGE_UPDATE, agentId: agentId, runId: runId, at: at, delta: delta };
}

export function makeThinkingUpdate(agentId: string, runId: string, at: number, delta: string): ThinkingUpdateEvent {
  return { kind: AGENT_EVENT_THINKING_UPDATE, agentId: agentId, runId: runId, at: at, delta: delta };
}

export function makeToolStart(agentId: string, runId: string, at: number, toolCallId: string,
  toolName: string, argumentsText: string): ToolExecutionStartEvent {
  return {
    kind: AGENT_EVENT_TOOL_START, agentId: agentId, runId: runId, at: at,
    toolCallId: toolCallId, toolName: toolName, argumentsText: argumentsText
  };
}

export function makeToolEnd(agentId: string, runId: string, at: number, toolCallId: string,
  toolName: string, argumentsText: string, success: boolean, terminal: boolean,
  contentPreview: string, durationMs: number): ToolExecutionEndEvent {
  return {
    kind: AGENT_EVENT_TOOL_END, agentId: agentId, runId: runId, at: at,
    toolCallId: toolCallId, toolName: toolName, argumentsText: argumentsText,
    success: success, terminal: terminal, contentPreview: contentPreview, durationMs: durationMs
  };
}

export function makeContextCompressed(agentId: string, runId: string, at: number,
  originalEstimatedTokens: number, estimatedTokens: number, retainedRounds: number,
  summaryUpdated: boolean): ContextCompressedEvent {
  return {
    kind: AGENT_EVENT_CONTEXT_COMPRESSED, agentId: agentId, runId: runId, at: at,
    originalEstimatedTokens: originalEstimatedTokens, estimatedTokens: estimatedTokens,
    retainedRounds: retainedRounds, summaryUpdated: summaryUpdated
  };
}
