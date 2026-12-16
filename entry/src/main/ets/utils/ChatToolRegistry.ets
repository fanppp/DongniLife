import {
  CloudChatToolDefinition,
  CloudToolCall
} from './CloudModelClient';
import { parseJsonCompat, stringifyJsonCompat } from './JsonCompat';
import { CancellationToken } from '../agent-core/runtime/CancellationToken';

export interface ChatToolExecutionContext {
  filesDir: string;
  sessionId: string;
  userMessage: string;
  // 本轮用户消息附带的图片（jpeg data URL，已压缩编码），供需要多模态的工具（如 ask_sub_agent）透传。
  imageDataUrls?: string[];
  imagePaths?: string[];
  cancellation?: CancellationToken;
  runId?: string;
  traceId?: string;
  toolCallId?: string;
  userId?: string;
}

export interface ChatToolOutcome {
  content: string;
  isError: boolean;
}

export interface ChatTool {
  name: string;
  description: string;
  parameters: Object;
  strict?: boolean;
  execute: (argsText: string, context: ChatToolExecutionContext) => Promise<string | ChatToolOutcome>;
  /**
   * 判断工具结果是否代表本轮聊天必须终止的用户意图。终止后不再把结果交给模型重试，
   * 适用于用户明确拒绝或取消具有真实设备副作用的操作。
   */
  terminalResultMessage?: (content: string) => string | null;
  /**
   * 本工具单次执行的时限（毫秒），在对话运行时默认的工具级超时之上单独生效；≤0 表示不限时。
   * 只给确实需要长时间运行、且自带其他约束的工具使用（如操作手机设备的 run_mobile_gui_task）。
   */
  timeoutMs?: number;
}

export interface ChatToolExecutionResult {
  toolName: string;
  toolCallId: string;
  argumentsText: string;
  content: string;
  traceLine: string;
  success: boolean;
  terminal: boolean;
  terminalMessage: string;
}

export interface ChatToolArgumentValidation {
  ok: boolean;
  normalizedArgs: string;
  error: string;
}

export interface ChatToolErrorPayload {
  ok: boolean;
  error: string;
}

interface ChatToolFailureProbe {
  ok?: boolean;
}

const MAX_TOOL_RESULT_LENGTH: number = 4000;

export class ChatToolRegistry {
  private tools: ChatTool[] = [];

  registerTool(tool: ChatTool): void {
    this.tools = this.tools.filter((item: ChatTool) => item.name !== tool.name);
    this.tools.push(tool);
  }

  hasTools(): boolean {
    return this.tools.length > 0;
  }

  listTools(): ChatTool[] {
    return this.tools.slice();
  }

  getOpenAiTools(): CloudChatToolDefinition[] {
    let definitions: CloudChatToolDefinition[] = [];
    for (let i = 0; i < this.tools.length; i++) {
      let tool = this.tools[i];
      definitions.push({
        type: 'function',
        function: {
          name: tool.name,
          description: tool.description,
          parameters: tool.parameters,
          strict: tool.strict === undefined ? false : tool.strict
        }
      });
    }
    return definitions;
  }

  async executeToolCall(toolCall: CloudToolCall, context: ChatToolExecutionContext): Promise<ChatToolExecutionResult> {
    let toolName = toolCall.function.name;
    let argsText = toolCall.function.arguments === undefined ? '' : toolCall.function.arguments;
    let normalized = normalizeToolArguments(argsText);
    if (!normalized.ok) {
      return this.errorResult(toolName, toolCall.id, normalized.normalizedArgs, normalized.error);
    }

    let tool = this.findTool(toolName);
    if (tool === null) {
      return this.errorResult(toolName, toolCall.id, normalized.normalizedArgs, 'Tool ' + toolName + ' does not exist.');
    }

    try {
      let outcome = normalizeChatToolOutcome(await tool.execute(normalized.normalizedArgs, context));
      let content = this.truncateResult(outcome.content);
      let terminalMessage = tool.terminalResultMessage === undefined ? null :
        tool.terminalResultMessage(outcome.content);
      return {
        toolName: toolName,
        toolCallId: toolCall.id,
        argumentsText: normalized.normalizedArgs,
        content: content,
        traceLine: this.buildTraceLine(toolName, normalized.normalizedArgs, outcome.content),
        success: !outcome.isError,
        terminal: terminalMessage !== null,
        terminalMessage: terminalMessage === null ? '' : terminalMessage
      };
    } catch (e) {
      let err = e as Error;
      return this.errorResult(toolName, toolCall.id, normalized.normalizedArgs,
        'Tool ' + toolName + ' failed: ' + err.message);
    }
  }

  private findTool(name: string): ChatTool | null {
    for (let i = 0; i < this.tools.length; i++) {
      if (this.tools[i].name === name) {
        return this.tools[i];
      }
    }
    return null;
  }

  private errorResult(toolName: string, toolCallId: string, argumentsText: string,
    errorMessage: string): ChatToolExecutionResult {
    let content = chatToolErrorPayload(errorMessage);
    return {
      toolName: toolName,
      toolCallId: toolCallId,
      argumentsText: argumentsText,
      content: content,
      traceLine: this.buildTraceLine(toolName, argumentsText, content),
      success: false,
      terminal: false,
      terminalMessage: ''
    };
  }

  private truncateResult(text: string): string {
    if (text.length <= MAX_TOOL_RESULT_LENGTH) {
      return text;
    }
    return text.substring(0, MAX_TOOL_RESULT_LENGTH) + '...';
  }

  private buildTraceLine(toolName: string, argumentsText: string, content: string): string {
    return '工具：' + toolName + '\n参数：' + argumentsText + '\n结果：' + content;
  }
}

export function createDefaultChatToolRegistry(): ChatToolRegistry {
  return new ChatToolRegistry();
}

export function normalizeToolArguments(argsText: string): ChatToolArgumentValidation {
  let normalizedArgs = argsText.trim().length === 0 ? '{}' : argsText.trim();
  try {
    let parsed = parseJsonCompat<Object | string | number | boolean | null>(normalizedArgs);
    if (parsed !== null && typeof parsed === 'object' && !Array.isArray(parsed)) {
      return {
        ok: true,
        normalizedArgs: normalizedArgs,
        error: ''
      };
    }
    return {
      ok: false,
      normalizedArgs: normalizedArgs,
      error: 'Tool arguments must be a JSON object.'
    };
  } catch (e) {
    let err = e as Error;
    return {
      ok: false,
      normalizedArgs: normalizedArgs,
      error: 'Tool arguments JSON parse failed: ' + err.message
    };
  }
}

export function chatToolErrorPayload(errorMessage: string): string {
  let payload: ChatToolErrorPayload = {
    ok: false,
    error: errorMessage
  };
  return stringifyJsonCompat(payload as Object);
}

export function normalizeChatToolOutcome(raw: string | ChatToolOutcome): ChatToolOutcome {
  if (typeof raw === 'string') {
    let outcome: ChatToolOutcome = { content: raw, isError: chatToolContentSignalsFailure(raw) };
    return outcome;
  }
  let explicit: ChatToolOutcome = { content: raw.content, isError: raw.isError };
  return explicit;
}

function chatToolContentSignalsFailure(content: string): boolean {
  try {
    let probe = parseJsonCompat<ChatToolFailureProbe>(content);
    return probe !== null && typeof probe === 'object' && probe.ok === false;
  } catch (_e) {
    return false;
  }
}
