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
import { ChatTool, ChatToolExecutionContext } from '../../utils/ChatToolRegistry';
import { AgentSessionStore } from './AgentAdapterTypes';
import { ChatMessage, CHAT_MESSAGE_KIND_CHAT, createChatMessage } from '../../domain/chat/ChatSessionTypes';
import { ModelPort, ModelRequest, ModelResponse, ModelStreamListener, ModelToolDefinition, ModelToolCall } from '../../agent-core/ports/AgentPorts';
import { RuntimeMessage, RuntimeSessionPort, RuntimeTool, RuntimeToolContext, RuntimeToolResult } from '../../agent-core/runtime/AgentRuntimeTypes';
import { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import { CHAT_CLOUD_IMAGE_MAX_COUNT, CHAT_HISTORY_IMAGE_PLACEHOLDER } from '../../domain/chat/ChatImagePolicy';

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
    // 云端每请求图片预算：从最新消息往前，实际放行 N 张 image_url 就停；更早的图片降级为文字占位，
    // 避免"发过一次图后再发图"撞服务端 limit-mm-per-prompt 400。主/子 Agent 共用此边界。
    // 注意按"实际送出张数"计预算，而不是按"不同 URL 的个数"——同一张图在多条消息里重复出现时，
    // 按不同 URL 计数会只扣一次预算却送出多张，服务端仍按张数算，照样 400。
    let budget = CHAT_CLOUD_IMAGE_MAX_COUNT;
    // 占预算：消息从后往前，消息内也从后往前，实际放行 N 张就停
    let allowance: boolean[][] = request.messages.map((): boolean[] => []);
    for (let i = request.messages.length - 1; i >= 0 && budget > 0; i--) {
      let urls = request.messages[i].imageDataUrls;
      if (urls === undefined) continue;
      let flags = new Array<boolean>(urls.length).fill(false);
      for (let j = urls.length - 1; j >= 0 && budget > 0; j--) {
        flags[j] = true;
        budget -= 1;
      }
      allowance[i] = flags;
    }
    let messages: CloudChatMessage[] = request.messages.map((message: RuntimeMessage, index: number): CloudChatMessage => {
      let allUrls = message.imageDataUrls === undefined ? [] : message.imageDataUrls;
      let imageUrls: string[] = [];
      let droppedCount = 0;
      for (let i = 0; i < allUrls.length; i++) {
        if (allowance[index].length > 0 && allowance[index][i]) imageUrls.push(allUrls[i]);
        else droppedCount += 1;
      }
      let contentText = droppedCount > 0 ?
        (message.content.length > 0 ? message.content + '\n' : '') + CHAT_HISTORY_IMAGE_PLACEHOLDER : message.content;
      if (imageUrls.length === 0) {
        let plainMessage: CloudChatMessage = { role: message.role, content: contentText };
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
      let textPart: CloudTextPart = { type: 'text', text: contentText };
      parts.push(textPart);
      for (let i = 0; i < imageUrls.length; i++) {
        let imageUrl: CloudImageUrl = { url: imageUrls[i] };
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
  private tool: ChatTool;
  private context: ChatToolExecutionContext;

  constructor(tool: ChatTool, context: ChatToolExecutionContext) {
    this.tool = tool;
    this.context = context;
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
    let context: ChatToolExecutionContext = { filesDir: this.context.filesDir, sessionId: this.context.sessionId,
        userMessage: this.context.userMessage, imageDataUrls: this.context.imageDataUrls, imagePaths: this.context.imagePaths, cancellation: token,
        runId: this.context.runId, traceId: this.context.traceId, userId: this.context.userId, toolCallId: callId };
    let content = await this.tool.execute(argumentsText, context);
    token.throwIfCancelled();
    let terminal = this.tool.terminalResultMessage !== undefined &&
      this.tool.terminalResultMessage(content) !== null;
    return { content: content, success: true, terminal: terminal };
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
