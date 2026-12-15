import type { AgentRunResult, AgentToolFact } from '../../agent-core/runtime/AgentRuntimeTypes';
import type { MainChatExecutionPort, MainChatExecutionRequest } from '../../ports/chat/MainChatExecutionPort';
import type { MainChatRunPort, MainChatRunOptions } from '../../ports/chat/MainChatRunPort';
import type { CloudChatMessage, CloudToolCall, CloudModelPort } from '../../ports/model/CloudModelPort';
import type { CloudModelConfig } from '../../ports/model/CloudModelConfig';
import type { ChatTool, ChatToolExecutionContext, ChatToolRegistry, ChatToolExecutionResult } from '../../utils/ChatToolRegistry';
import { announcedHandoffAgent, unhandledMealRecordAgent, CHAT_HANDOFF_TOOL_NAME } from '../../domain/chat/ChatHandoffPolicy';
import type { ChatHandoffAgent } from '../../domain/chat/ChatHandoffPolicy';
import { RunCancellationToken } from '../../agent-core/runtime/CancellationToken';

// 主助手有时只在文字里说"已转交健康助手"，却没有调用 ask_sub_agent，子助手从未启动。
// 这里在每一轮结束后做确定性补救：发现这种"口头转交"时，按模型自己宣布的目标
// 用同一条转发工具把任务真正交给子助手，再让模型基于真实返回组织回答。
// 用户明确要求记录用餐（如"帮我记录这一餐"+照片）而主助手只回了一张确认卡片时，同样直接转交健康助手记录：
// 记餐不需要用户再确认一次。如果模型已经自己调用过转发工具，则不做任何处理。
export class MainChatExecutionAdapter implements MainChatExecutionPort {
  private readonly runner: MainChatRunPort;
  private readonly client: CloudModelPort;
  private readonly config: () => CloudModelConfig;
  private readonly registry: () => ChatToolRegistry;
  private readonly filesDir: () => string;
  private readonly handoffAgents: () => ChatHandoffAgent[];
  constructor(runner: MainChatRunPort, client: CloudModelPort, config: () => CloudModelConfig,
    registry: () => ChatToolRegistry, filesDir: () => string, handoffAgents: () => ChatHandoffAgent[]) {
    this.runner = runner; this.client = client; this.config = config; this.registry = registry;
    this.filesDir = filesDir; this.handoffAgents = handoffAgents;
  }

  async run(request: MainChatExecutionRequest): Promise<AgentRunResult> {
    let first = await this.runOnce(request, request.messages, request.requestText);
    let toolNames: string[] = (first.toolFacts ?? []).map((fact: AgentToolFact): string => fact.toolName);
    let agents: ChatHandoffAgent[] = this.handoffAgents();
    let target: string = announcedHandoffAgent(first.content, toolNames, agents);
    if (target.length === 0) target = unhandledMealRecordAgent(request.requestText, toolNames, agents);
    if (target.length === 0) return first;
    if (request.cancellation.cancelled) throw new Error('已取消本次回复。');
    return this.completeHandoff(request, first, target);
  }

  /** 把口头转交变成真实转交，再让模型根据子助手的真实返回给出最终回答。 */
  private async completeHandoff(request: MainChatExecutionRequest, first: AgentRunResult,
    target: string): Promise<AgentRunResult> {
    let callId = 'handoff-' + new Date().getTime().toString();
    let argsText = JSON.stringify({ agent_id: target, task: request.requestText });
    let call: CloudToolCall = { id: callId, type: 'function',
      function: { name: CHAT_HANDOFF_TOOL_NAME, arguments: argsText } };
    // 用户取消整轮回复时，转交也随之取消；行为与模型自己调用转发工具时一致。
    let token = new RunCancellationToken();
    let unsubscribe = request.cancellation.subscribe((): void => token.cancel());
    if (request.cancellation.cancelled) token.cancel();
    // 第一段只是"声称转交"的叙述，或者是一张多余的确认卡片：转交可能耗时较久，先把它从界面上撤掉，
    // 不留一个转灰的按钮让用户去点；最终回答只依据子助手的真实返回生成。
    request.onEvent({ kind: 'message_reset' });
    let handed: ChatToolExecutionResult;
    try {
      handed = await this.registry().executeToolCall(call, this.toolContext(request, token));
    } finally { unsubscribe(); }
    if (request.cancellation.cancelled) throw new Error('已取消本次回复。');
    request.onEvent({ kind: 'tool_end', toolName: CHAT_HANDOFF_TOOL_NAME, argumentsText: argsText,
      content: handed.content });
    let fact: AgentToolFact = { toolName: CHAT_HANDOFF_TOOL_NAME, toolCallId: callId, success: handed.success,
      content: handed.content };
    let messages: CloudChatMessage[] = request.messages.slice();
    messages.push({ role: 'assistant', content: first.content, tool_calls: [call] });
    messages.push({ role: 'tool', content: handed.content, tool_call_id: callId, name: CHAT_HANDOFF_TOOL_NAME });
    let second = await this.runOnce(request, messages, '');
    let facts: AgentToolFact[] = (first.toolFacts ?? []).slice();
    facts.push(fact);
    return { content: second.content, finishReason: second.finishReason, iterations: second.iterations,
      toolCallCount: first.toolCallCount + 1, toolFacts: facts };
  }

  private toolContext(request: MainChatExecutionRequest,
    cancellation?: RunCancellationToken): ChatToolExecutionContext {
    let context: ChatToolExecutionContext = { filesDir: this.filesDir(), sessionId: request.sessionId,
      userMessage: request.requestText, imageDataUrls: request.imageDataUrls.slice(),
      imagePaths: request.imagePaths === undefined ? [] : request.imagePaths.slice() };
    if (cancellation !== undefined) context.cancellation = cancellation;
    return context;
  }

  private runOnce(request: MainChatExecutionRequest, messages: CloudChatMessage[],
    requestText: string): Promise<AgentRunResult> {
    let toolContext: ChatToolExecutionContext = this.toolContext(request);
    let tools: ChatTool[] = this.registry().listTools();
    let options: MainChatRunOptions = {
      client: this.client, config: this.config(), sessionId: request.sessionId, operationId: request.operationId,
      cancellation: request.cancellation, messages: messages, requestText: requestText,
      imageDataUrls: request.imageDataUrls, tools: tools, toolContext: toolContext,
      imagePaths: request.imagePaths,
      onPluginError: request.onPluginError, onEvent: request.onEvent
    };
    return this.runner.run(options);
  }
}
