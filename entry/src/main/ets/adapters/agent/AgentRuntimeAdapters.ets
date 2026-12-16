import {
  CloudChatCompletionOptions,
  CloudChatMessage,
  CloudContentPart,
  CloudImagePart,
  CloudTextPart,
  CloudImageUrl,
  CloudChatToolDefinition,
  CloudModelPort,
  CloudToolCall
} from '../../ports/model/CloudModelPort';
import { CloudModelConfig } from '../../utils/CloudModelClient';
import {
  ChatTool,
  ChatToolExecutionContext,
  chatToolErrorPayload,
  normalizeChatToolOutcome,
  normalizeToolArguments
} from '../../utils/ChatToolRegistry';
import { AgentSessionStore } from './AgentAdapterTypes';
import { ChatMessage, CHAT_MESSAGE_KIND_CHAT, createChatMessage } from '../../domain/chat/ChatSessionTypes';
import { ModelPort, ModelRequest, ModelResponse, ModelStreamListener, ModelToolDefinition, ModelToolCall } from '../../agent-core/ports/AgentPorts';
import { RuntimeMessage, RuntimeSessionPort, RuntimeTool, RuntimeToolContext, RuntimeToolResult } from '../../agent-core/runtime/AgentRuntimeTypes';
import { CancellationToken } from '../../agent-core/runtime/CancellationToken';

export class CloudModelPortAdapter implements ModelPort {
  private port: CloudModelPort;
  private configProvider: () => CloudModelConfig;
  private operationId: string;
  private readonly fixedOperationId: string;

  constructor(port: CloudModelPort, configProvider: () => CloudModelConfig, operationId: string = '') {
    this.port = port;
    this.configProvider = configProvider;
    this.operationId = operationId;
    this.fixedOperationId = operationId;
  }

  beginRun(operationId: string): void {
    if (operationId.length === 0) throw new Error('model operation ID is required');
    if (this.fixedOperationId.length > 0 && this.fixedOperationId !== operationId) {
      throw new Error('model operation ID mismatch');
    }
    this.operationId = operationId;
  }

  async drain(): Promise<void> {
    if (this.operationId.length === 0) return;
    let operationId = this.operationId;
    if (this.fixedOperationId.length > 0) {
      if (this.port.onOperationDrained === undefined) throw new Error('model request group drain is unavailable');
      await new Promise<void>((resolve: () => void): void => {
        this.port.onOperationDrained!(operationId, (): void => { resolve(); });
      });
      return;
    }
    if (this.port.finishOperation === undefined) return;
    if (this.port.finishOperation(operationId)) return;
    if (this.port.onOperationDrained === undefined) throw new Error('model request group remains active');
    await new Promise<void>((resolve: () => void): void => {
      this.port.onOperationDrained!(operationId, (): void => { resolve(); });
    });
    if (!this.port.finishOperation(operationId)) throw new Error('model request group remains active');
  }

  async complete(request: ModelRequest): Promise<ModelResponse> {
    let result = await this.port.chatCompletion(this.toOptions(request));
    return this.toResponse(result.content, result.finishReason, result.toolCalls);
  }

  async stream(request: ModelRequest, listener: ModelStreamListener): Promise<ModelResponse> {
    let result = await this.port.chatCompletionStream(this.toOptions(request), {
      onContentDelta: (delta: string): void => { listener.onContentDelta(delta); }
    });
    return this.toResponse(result.content, result.finishReason, result.toolCalls);
  }

  cancel(): void {
    if (this.operationId.length > 0) this.port.cancelOperation(this.operationId);
    else this.port.cancelActiveRequests();
  }

  private toOptions(request: ModelRequest): CloudChatCompletionOptions {
    let config = this.configProvider();
    // 纯转换：Runtime 消息 → 云端多模态消息，每条消息的全部图片都转成 image_url part。
    // 图片预算不在这里做——由 CloudModelClient.buildChatRequestBody（所有云端请求的唯一出口）统一裁，
    // 主聊天 / 子 Agent / 其它云端路径天然共用同一套，这里不再各裁一遍。
    let messages: CloudChatMessage[] = request.messages.map((message: RuntimeMessage): CloudChatMessage => {
      let allUrls = message.imageDataUrls === undefined ? [] : message.imageDataUrls;
      if (allUrls.length === 0) {
        let plainMessage: CloudChatMessage = { role: message.role, content: message.content };
        if (message.toolCallId !== undefined) {
          plainMessage.tool_call_id = message.toolCallId;
        }
        if (message.toolCalls !== undefined) {
          plainMessage.tool_calls = message.toolCalls.map((call): CloudToolCall => {
            return { id: call.id, type: 'function', function: {
              name: call.name, arguments: call.argumentsText
            } };
          });
        }
        return plainMessage;
      }
      let parts: CloudContentPart[] = [];
      let textPart: CloudTextPart = { type: 'text', text: message.content };
      parts.push(textPart);
      for (let i = 0; i < allUrls.length; i++) {
        let imageUrl: CloudImageUrl = { url: allUrls[i] };
        let imagePart: CloudImagePart = { type: 'image_url', image_url: imageUrl };
        parts.push(imagePart);
      }
      let multipartMessage: CloudChatMessage = { role: message.role, content: parts };
      if (message.toolCallId !== undefined) {
        multipartMessage.tool_call_id = message.toolCallId;
      }
      if (message.toolCalls !== undefined) {
        multipartMessage.tool_calls = message.toolCalls.map((call): CloudToolCall => {
          return { id: call.id, type: 'function', function: {
            name: call.name, arguments: call.argumentsText
          } };
        });
      }
      return multipartMessage;
    });
    let options: CloudChatCompletionOptions = {
      operationId: this.operationId,
      baseUrl: config.plannerBaseUrl,
      apiKey: config.plannerApiKey === undefined ? '' : config.plannerApiKey,
      model: request.model === 'configured-planner' ? config.plannerModel : request.model,
      messages: messages,
      temperature: request.temperature,
      maxTokens: request.maxTokens,
      tools: request.tools.map((tool: ModelToolDefinition): CloudChatToolDefinition => {
        let definition: CloudChatToolDefinition = { type: 'function', function: {
          name: tool.name, description: tool.description, parameters: tool.parameters, strict: false
        } };
        return definition;
      }),
      toolChoice: request.tools.length > 0 ? 'auto' : undefined,
      logResponseContent: false
    };
    return options;
  }

  private toResponse(content: string, finishReason: string, calls: CloudToolCall[]): ModelResponse {
    return {
      content: content,
      finishReason: finishReason,
      toolCalls: calls.map((call: CloudToolCall): ModelToolCall => {
        let toolCall: ModelToolCall = { id: call.id, name: call.function.name,
          argumentsText: call.function.arguments === undefined ? '{}' : call.function.arguments };
        return toolCall;
      })
    };
  }
}

export class ChatToolRuntimeAdapter implements RuntimeTool {
  definition: ModelToolDefinition;
  timeoutMs?: number;
  private tool: ChatTool;
  private context: ChatToolExecutionContext;

  constructor(tool: ChatTool, context: ChatToolExecutionContext) {
    this.tool = tool;
    this.context = context;
    this.timeoutMs = tool.timeoutMs;
    this.definition = {
      name: tool.name,
      description: tool.description,
      parameters: tool.parameters
    };
  }

  setContext(context: RuntimeToolContext): void {
    this.context = {
      filesDir: context.filesDir,
      sessionId: context.sessionId,
      userMessage: context.userMessage,
        imageDataUrls: context.imageDataUrls, imagePaths: context.imagePaths,
        runId: context.runId, traceId: context.traceId, userId: context.userId
    };
  }

    async execute(callId: string, argumentsText: string, token: CancellationToken): Promise<RuntimeToolResult> {
    token.throwIfCancelled();
    let normalized = normalizeToolArguments(argumentsText);
    if (!normalized.ok) {
      let invalid: RuntimeToolResult = { content: chatToolErrorPayload(normalized.error), success: false, terminal: false };
      return invalid;
    }
    let context: ChatToolExecutionContext = { filesDir: this.context.filesDir, sessionId: this.context.sessionId,
        userMessage: this.context.userMessage, imageDataUrls: this.context.imageDataUrls, imagePaths: this.context.imagePaths, cancellation: token,
        runId: this.context.runId, traceId: this.context.traceId, userId: this.context.userId, toolCallId: callId };
    let outcome = normalizeChatToolOutcome(await this.tool.execute(normalized.normalizedArgs, context));
    token.throwIfCancelled();
    let terminal = this.tool.terminalResultMessage !== undefined &&
      this.tool.terminalResultMessage(outcome.content) !== null;
    return { content: outcome.content, success: !outcome.isError, terminal: terminal };
  }
}

export class AgentSessionRuntimeAdapter implements RuntimeSessionPort {
  private store: AgentSessionStore;

  constructor(store: AgentSessionStore) {
    this.store = store;
  }

  async load(): Promise<RuntimeMessage[]> {
    let history = await this.store.loadHistory();
    return history.map((message: ChatMessage): RuntimeMessage => {
      return { role: message.role, content: message.content,
        imagePaths: message.imagePaths === undefined ? [] : message.imagePaths.slice() };
    });
  }

  async append(message: RuntimeMessage): Promise<void> {
    let chatMessage = createChatMessage('runtime-' + new Date().getTime().toString(),
      message.role === 'assistant' ? 'assistant' : 'user', CHAT_MESSAGE_KIND_CHAT,
      message.content, new Date().getTime());
    if (message.imagePaths !== undefined && message.imagePaths.length > 0) {
      chatMessage.imagePaths = message.imagePaths.slice();
    }
    if (message.role === 'assistant') {
      await this.store.appendAssistant(chatMessage);
    } else {
      await this.store.appendUser(chatMessage);
    }
  }

  async replace(messages: RuntimeMessage[]): Promise<void> {
    if (this.store.clear !== undefined) await this.store.clear();
    for (let i = 0; i < messages.length; i++) {
      await this.append(messages[i]);
    }
  }
}

export class NoopSessionRuntimeAdapter implements RuntimeSessionPort {
  async load(): Promise<RuntimeMessage[]> { return []; }
  async append(_message: RuntimeMessage): Promise<void> { }
  async replace(_messages: RuntimeMessage[]): Promise<void> { }
}

export function cloudMessagesToRuntime(messages: CloudChatMessage[]): RuntimeMessage[] {
  let result: RuntimeMessage[] = [];
  for (let i = 0; i < messages.length; i++) {
    let message = messages[i];
    let text = '';
    let images: string[] = [];
    if (typeof message.content === 'string') {
      text = message.content;
    } else {
      for (let p = 0; p < message.content.length; p++) {
        let part = message.content[p];
        if (part.type === 'text') {
          text += (part as CloudTextPart).text;
        } else {
          images.push((part as CloudImagePart).image_url.url);
        }
      }
    }
    let runtimeMessage: RuntimeMessage = { role: message.role, content: text, imageDataUrls: images };
    if (message.tool_calls !== undefined) {
      runtimeMessage.toolCalls = message.tool_calls.map((call: CloudToolCall): ModelToolCall => {
        let toolCall: ModelToolCall = { id: call.id, name: call.function.name,
          argumentsText: call.function.arguments === undefined ? '{}' : call.function.arguments };
        return toolCall;
      });
    }
    if (message.tool_call_id !== undefined) {
      runtimeMessage.toolCallId = message.tool_call_id;
    }
    result.push(runtimeMessage);
  }
  return result;
}
