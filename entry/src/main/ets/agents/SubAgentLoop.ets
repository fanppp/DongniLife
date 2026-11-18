import {
  CloudChatMessage,
  CloudModelClient,
  CloudModelConfig
} from '../utils/CloudModelClient';
import {
  ChatReactAgent,
  ChatReactAgentResult,
  ChatReactAgentRunOptions
} from '../utils/ChatReactAgent';
import {
  ChatToolExecutionContext,
  ChatToolRegistry
} from '../utils/ChatToolRegistry';
import { SubAgentScriptStep, SubAgentScriptToolCall } from './SubAgentTypes';
import { CloudToolCall, CloudToolCallFunction } from '../utils/CloudModelClient';

// 循环端口（设计稿 §7a）：ArkTS 禁结构化类型，mock 无法冒充具体 class CloudModelClient，
// 故在 agents/ 内定义循环级抽象。生产走 ReactLoop（包真实 ChatReactAgent），
// 评测走 ScriptedLoop（模型回复替换为脚本，工具仍经真实 ChatToolRegistry 全链路执行）。
// 等价范围：Runner 组装/沙箱/记忆/审计契约；不覆盖 ChatReactAgent 内部行为。

export interface SubAgentLoop {
  run(messages: CloudChatMessage[], config: CloudModelConfig,
    options: ChatReactAgentRunOptions): Promise<ChatReactAgentResult>;
}

export type SubAgentLoopFactory = (registry: ChatToolRegistry) => SubAgentLoop;

export class ReactLoop implements SubAgentLoop {
  private client: CloudModelClient;
  private registry: ChatToolRegistry;

  constructor(client: CloudModelClient, registry: ChatToolRegistry) {
    this.client = client;
    this.registry = registry;
  }

  run(messages: CloudChatMessage[], config: CloudModelConfig,
    options: ChatReactAgentRunOptions): Promise<ChatReactAgentResult> {
    let agent = new ChatReactAgent(this.client, this.registry);
    return agent.run(messages, config, options);
  }
}

const SCRIPT_ITERATION_LIMIT_MESSAGE: string = '脚本步骤已用尽，未生成最终答案。';

/**
 * 评测替身：按脚本逐步返回预设回复；toolCalls 非空时经真实 registry.executeToolCall
 * 执行（含参数校验/截断/异常转失败/onTrace），行为对齐 ChatReactAgent 循环。
 */
export class ScriptedLoop implements SubAgentLoop {
  private registry: ChatToolRegistry;
  private steps: SubAgentScriptStep[];
  private filesDir: string = '';
  private userMessage: string = '';

  constructor(registry: ChatToolRegistry, steps: SubAgentScriptStep[]) {
    this.registry = registry;
    this.steps = steps;
  }

  async run(messages: CloudChatMessage[], config: CloudModelConfig,
    options: ChatReactAgentRunOptions): Promise<ChatReactAgentResult> {
    this.filesDir = options.filesDir === undefined ? '' : options.filesDir;
    this.userMessage = options.userMessage === undefined ? '' : options.userMessage;
    let workingMessages = messages.slice();
    let toolCallCount = 0;
    let iteration = 0;
    for (let i = 0; i < this.steps.length; i++) {
      iteration = i + 1;
      let step = this.steps[i];
      if (step.toolCalls.length === 0) {
        let content = step.content.trim();
        return {
          content: content.length > 0 ? content : '脚本未返回有效内容。',
          iterations: iteration,
          toolCallCount: toolCallCount,
          reachedLimit: false,
          finishReason: 'stop'
        };
      }
      let assistantToolCalls: CloudToolCall[] = [];
      for (let j = 0; j < step.toolCalls.length; j++) {
        assistantToolCalls.push(ScriptedLoop.buildToolCall(step.toolCalls[j], i, j));
      }
      let assistantMessage: CloudChatMessage = {
        role: 'assistant',
        content: step.content,
        tool_calls: assistantToolCalls
      };
      workingMessages.push(assistantMessage);
      for (let j = 0; j < assistantToolCalls.length; j++) {
        let toolCall = assistantToolCalls[j];
        let context: ChatToolExecutionContext = {
          filesDir: this.filesDir,
          sessionId: '',
          userMessage: this.userMessage
        };
        let toolResult = await this.registry.executeToolCall(toolCall, context);
        toolCallCount += 1;
        if (options.onTrace !== undefined) {
          options.onTrace(toolResult.traceLine);
        }
        if (toolResult.terminal) {
          return {
            content: toolResult.terminalMessage,
            iterations: iteration,
            toolCallCount: toolCallCount,
            reachedLimit: false,
            finishReason: 'tool_terminal'
          };
        }
        let toolMessage: CloudChatMessage = {
          role: 'tool',
          content: toolResult.content,
          tool_call_id: toolResult.toolCallId,
          name: toolResult.toolName
        };
        workingMessages.push(toolMessage);
      }
    }
    return {
      content: SCRIPT_ITERATION_LIMIT_MESSAGE,
      iterations: iteration,
      toolCallCount: toolCallCount,
      reachedLimit: true,
      finishReason: ''
    };
  }

  private static buildToolCall(scriptCall: SubAgentScriptToolCall, stepIndex: number,
    callIndex: number): CloudToolCall {
    let fn: CloudToolCallFunction = {
      name: scriptCall.name,
      arguments: scriptCall.argumentsText
    };
    return {
      id: 'scripted-' + stepIndex.toString() + '-' + callIndex.toString(),
      type: 'function',
      function: fn
    };
  }
}
