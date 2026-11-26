import { AgentRunResult } from '../../agent-core/runtime/AgentRuntimeTypes';
import { MainChatExecutionPort, MainChatExecutionRequest } from '../../ports/chat/MainChatExecutionPort';
import { MainChatRunPort, MainChatRunOptions } from '../../ports/chat/MainChatRunPort';
import { CloudModelPort } from '../../ports/model/CloudModelPort';
import { CloudModelConfig } from '../../ports/model/CloudModelConfig';
import { ChatToolRegistry, ChatToolExecutionContext } from '../../utils/ChatToolRegistry';

export class MainChatExecutionAdapter implements MainChatExecutionPort {
  private readonly runner: MainChatRunPort;
  private readonly client: CloudModelPort;
  private readonly config: () => CloudModelConfig;
  private readonly registry: () => ChatToolRegistry;
  private readonly filesDir: () => string;
  constructor(runner: MainChatRunPort, client: CloudModelPort, config: () => CloudModelConfig,
    registry: () => ChatToolRegistry, filesDir: () => string) {
    this.runner = runner; this.client = client; this.config = config; this.registry = registry; this.filesDir = filesDir;
  }
  run(request: MainChatExecutionRequest): Promise<AgentRunResult> {
    let toolContext: ChatToolExecutionContext = { filesDir: this.filesDir(), sessionId: request.sessionId,
      userMessage: request.requestText, imageDataUrls: request.imageDataUrls.slice(), imagePaths: request.imagePaths?.slice() };
    let options: MainChatRunOptions = {
      client: this.client, config: this.config(), sessionId: request.sessionId, operationId: request.operationId,
      cancellation: request.cancellation, messages: request.messages, requestText: request.requestText,
      imageDataUrls: request.imageDataUrls, tools: this.registry().listTools(), toolContext: toolContext,
      imagePaths: request.imagePaths,
      onPluginError: request.onPluginError, onEvent: request.onEvent
    };
    return this.runner.run(options);
  }
}
