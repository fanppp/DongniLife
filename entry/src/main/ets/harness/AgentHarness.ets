import { AppLogger, AppModuleLogger } from '../utils/AppLogger';
import { ChatTool, ChatToolRegistry } from '../utils/ChatToolRegistry';
import {
  ChatReactAgent,
  ChatReactAgentRunOptions,
  ChatToolStructuredEnd
} from '../utils/ChatReactAgent';
import {
  CloudChatMessage,
  CloudContentPart,
  CloudImagePart,
  CloudImageUrl,
  CloudModelConfig,
  CloudTextPart
} from '../utils/CloudModelClient';
import {
  ChatMessage,
  ChatStreamThinkingState,
  CHAT_MESSAGE_KIND_CHAT,
  buildCloudContextMessages,
  createChatMessage,
  createChatStreamThinkingState,
  parseChatStreamThinkingDelta
} from '../pages/chat/ChatSessionTypes';
import { AgentImageEncoder } from './AgentImageEncoder';
import {
  makeAgentEnd,
  makeAgentError,
  makeAgentStart,
  makeContextCompressed,
  makeMessageUpdate,
  makeRunCancelled,
  makeThinkingUpdate,
  makeToolEnd,
  makeToolStart,
  makeTurnEnd,
  makeTurnStart
} from './AgentEvents';
import {
  AgentDeps,
  AgentEvent,
  AgentEventListener,
  AgentImageAttachments,
  AgentRunResult,
  AgentSpec,
  AgentToolEnv
} from './AgentHarnessTypes';

// AgentHarness：全 App 唯一的对话执行底座（设计稿 docs/AgentHarnessDesign.md v0.4 §4.1/§4.1a）。
// 主聊天与子 Agent 都是本类的实例，差异只在 AgentSpec（prompt/工具/会话存储/上下文策略/记忆）。
// 铁律：harness 只有一套；会话/记忆/权限的隔离由各实例的 AgentSessionStore 与 spec 工厂闭包承担，
// harness 本体对所有实例无差别。可观测性=事件流（§4.2），UI/审计/hilog 都是订阅者。

export class AgentHarness {
  private spec: AgentSpec;
  private deps: AgentDeps;
  private listeners: AgentEventListener[] = [];
  private log: AppModuleLogger;

  // —— 运行态（每次 prompt 在 finally 复位，§8：按 run 初始化并在 finally 清理）——
  private busy: boolean = false;
  private aborted: boolean = false;
  private runId: string = '';
  private runSeq: number = 0;

  constructor(spec: AgentSpec, deps: AgentDeps) {
    this.spec = spec;
    this.deps = deps;
    this.log = AppLogger.forModule('AgentHarness:' + spec.id);
  }

  getSpec(): AgentSpec {
    return this.spec;
  }

  get isBusy(): boolean {
    return this.busy;
  }

  subscribe(listener: AgentEventListener): () => void {
    this.listeners.push(listener);
    return (): void => {
      let index = this.listeners.indexOf(listener);
      if (index >= 0) {
        this.listeners.splice(index, 1);
      }
    };
  }

  abort(): void {
    if (!this.busy) {
      return;
    }
    this.aborted = true;
    try {
      this.deps.modelPort.cancelActiveRequests();
    } catch (e) {
      this.log.warn('cancelActiveRequests failed: ' + (e as Error).message);
    }
  }

  // emit：订阅者异常隔离（§4.2）——逐个 try/catch，绝不影响循环与其他订阅者。
  private emit(event: AgentEvent): void {
    let snapshot = this.listeners.slice();
    for (let i = 0; i < snapshot.length; i++) {
      try {
        snapshot[i](event);
      } catch (e) {
        this.log.error('subscriber threw on ' + event.kind + ': ' + (e as Error).message);
      }
    }
  }

  /**
   * 跑一轮对话（§4.1a 精确时序）。images 见 §4.4：uris（UI 边界，harness 负责 adopt+编码）
   * 或 dataUrls（ask_sub_agent 转发，零重编码）二选一，显式互斥。
   * runIdPrefix：评测路径传 'eval-'（§8：eval- runId 只能用于评测路径）。
   */
  async prompt(text: string, images?: AgentImageAttachments, runIdPrefix?: string): Promise<AgentRunResult> {
    if (this.busy) {
      throw new Error('该智能体正在处理其他任务，请稍候。');
    }
    this.busy = true;
    this.aborted = false;
    this.runSeq += 1;
    let prefix = runIdPrefix === undefined ? '' : runIdPrefix;
    this.runId = prefix + AgentHarness.formatRunTimestamp(new Date()) +
      (this.runSeq > 1 ? '-' + this.runSeq.toString() : '');

    let agentId = this.spec.id;
    let filesDir = this.deps.filesDirProvider();
    let assistantMessageId = '';
    let placeholderCreated = false;
    let streamedVisible = '';
    let streamedThinking = '';
    let thinkingState: ChatStreamThinkingState = createChatStreamThinkingState(this.spec.enableThinking);
    let traceLines: string[] = [];
    // 循环侧计数（harness 自持）：取消时 agent.run 不会返回 result，终态事件仍要带真实统计。
    let runToolCallCount = 0;

    try {
      // 步 0'：图片附件（§4.4）——uris/dataUrls 显式互斥
      let imageDataUrls: string[] = [];
      let adoptedPaths: string[] = [];
      let hasUris = images !== undefined && images.uris !== undefined && images.uris.length > 0;
      let hasDataUrls = images !== undefined && images.dataUrls !== undefined && images.dataUrls.length > 0;
      if (hasUris && hasDataUrls) {
        throw new Error('图片附件 uris 与 dataUrls 不能同时提供。');
      }
      if (hasUris) {
        let uris = images!.uris!;
        AgentHarness.assertNoEmptyEntry(uris, 'uris');
        adoptedPaths = await this.spec.sessionStore.adoptImages(uris);
        for (let i = 0; i < adoptedPaths.length; i++) {
          try {
            imageDataUrls.push(await AgentImageEncoder.encodeUri(adoptedPaths[i]));
          } catch (e) {
            throw new Error('第' + (i + 1).toString() + '张图片编码失败：' + (e as Error).message);
          }
        }
      } else if (hasDataUrls) {
        let dataUrls = images!.dataUrls!;
        AgentHarness.assertNoEmptyEntry(dataUrls, 'dataUrls');
        imageDataUrls = dataUrls.slice(); // 转发路径：零重编码零再归档
      }

      // 步 1：会话存在性校验（占位之前）+ 写用户消息
      if (!this.spec.sessionStore.sessionExists()) {
        throw new Error('会话不存在，无法继续对话。');
      }
      let userMessage = this.buildUserMessage(text, adoptedPaths);
      this.spec.sessionStore.appendUser(userMessage);

      // 步 2/3：system prompt + 工具装配
      let systemPrompt = this.spec.systemPromptProvider();
      let systemPromptSha256 = this.deps.storage.sha256Text(systemPrompt);
      let toolEnv: AgentToolEnv = { log: this.log, filesDir: filesDir };
      let tools: ChatTool[] = this.spec.createTools(toolEnv);
      let registry = new ChatToolRegistry();
      let toolNames: string[] = [];
      for (let i = 0; i < tools.length; i++) {
        registry.registerTool(tools[i]);
        toolNames.push(tools[i].name);
      }
      let config: CloudModelConfig = this.deps.configProvider();

      this.emit(makeAgentStart(agentId, this.runId, new Date().getTime(), text,
        systemPromptSha256, config.plannerModel, toolNames));

      // 步 4：上下文组装（按 contextPolicy）
      let history = this.spec.sessionStore.loadHistory();
      let priorHistory = history.filter((item: ChatMessage): boolean => item.id !== userMessage.id);
      let contextMessages = this.composeContext(systemPrompt, priorHistory, text, imageDataUrls);

      // 步 5：assistant 占位
      let placeholder = createChatMessage(this.nextMessageId('assistant'), 'assistant',
        CHAT_MESSAGE_KIND_CHAT, '', new Date().getTime());
      assistantMessageId = this.spec.sessionStore.appendAssistant(placeholder);
      placeholderCreated = true;

      // 步 6：循环
      this.emit(makeTurnStart(agentId, this.runId, new Date().getTime()));
      let enableThinking = this.spec.enableThinking;
      let runOptions: ChatReactAgentRunOptions = {
        filesDir: filesDir,
        sessionId: this.runId,
        userMessage: text,
        imageDataUrls: imageDataUrls,
        maxIterations: this.spec.maxIterations,
        maxTokens: this.spec.maxTokens,
        enableThinking: enableThinking,
        beforeIteration: async (): Promise<void> => {
          if (this.aborted) {
            throw new Error('已取消本次回复。');
          }
        },
        onTrace: (line: string): void => { traceLines.push(line); },
        onToolExecutionStart: (toolCallId: string, toolName: string, argumentsText: string): void => {
          this.emit(makeToolStart(agentId, this.runId, new Date().getTime(), toolCallId, toolName, argumentsText));
        },
        onToolExecutionEnd: (r: ChatToolStructuredEnd): void => {
          runToolCallCount += 1;
          this.emit(makeToolEnd(agentId, this.runId, new Date().getTime(), r.toolCallId, r.toolName,
            r.argumentsText, r.success, r.terminal, AgentHarness.preview(r.content), r.durationMs));
        }
      };
      if (this.spec.streamReply) {
        runOptions.onContentDelta = (delta: string): void => {
          if (enableThinking) {
            let parsed = parseChatStreamThinkingDelta(delta, thinkingState);
            thinkingState = parsed.state;
            streamedThinking += parsed.thinkingDelta;
            streamedVisible += parsed.contentDelta;
            if (parsed.thinkingDelta.length > 0) {
              this.emit(makeThinkingUpdate(agentId, this.runId, new Date().getTime(), parsed.thinkingDelta));
            }
            if (parsed.contentDelta.length > 0) {
              this.emit(makeMessageUpdate(agentId, this.runId, new Date().getTime(), parsed.contentDelta));
            }
          } else {
            streamedVisible += delta;
            this.emit(makeMessageUpdate(agentId, this.runId, new Date().getTime(), delta));
          }
        };
      }

      let agent = new ChatReactAgent(this.deps.modelPort, registry);
      // 取消时 agent.run 必抛错（beforeIteration 检查 aborted / cancelActiveRequests 销毁在途
      // HTTP 导致 reject），不会正常返回——取消终态统一在 catch 处理（§4.1a 步 8）。
      let result = await agent.run(contextMessages, config, runOptions);

      // 步 7：正常结束
      let finalContent = this.spec.streamReply && streamedVisible.length > 0 ? streamedVisible : result.content;
      let finishReason = AgentHarness.mapFinishReason(result.finishReason, result.reachedLimit);
      this.spec.sessionStore.updateAssistant(assistantMessageId, finalContent, traceLines,
        this.spec.streamReply ? streamedThinking : '');
      this.emit(makeTurnEnd(agentId, this.runId, new Date().getTime(), finalContent));
      this.emit(makeAgentEnd(agentId, this.runId, new Date().getTime(), finalContent,
        finishReason, result.iterations, result.toolCallCount, result.reachedLimit));
      let runResult: AgentRunResult = {
        runId: this.runId,
        agentId: agentId,
        content: finalContent,
        finishReason: finishReason,
        iterations: result.iterations,
        toolCallCount: result.toolCallCount,
        reachedLimit: result.reachedLimit
      };
      return runResult;
    } catch (e) {
      let err = e as Error;
      // 步 8：取消路径（两种触发都到这里：beforeIteration 抛错 / HTTP 被销毁 reject）
      if (this.aborted) {
        let partial = this.spec.streamReply ? streamedVisible : '';
        let cancelledContent = AgentHarness.cancelledContent(partial);
        if (placeholderCreated) {
          this.spec.sessionStore.updateAssistant(assistantMessageId, cancelledContent, traceLines,
            this.spec.streamReply ? streamedThinking : '');
        }
        this.emit(makeRunCancelled(agentId, this.runId, new Date().getTime()));
        this.emit(makeAgentEnd(agentId, this.runId, new Date().getTime(), cancelledContent,
          'cancelled', 0, runToolCallCount, false));
        throw err;
      }
      // 步 9：错误路径
      if (this.spec.persistErrorAsMessage) {
        if (placeholderCreated) {
          this.spec.sessionStore.updateAssistant(assistantMessageId, '[错误] ' + err.message, traceLines, '');
        } else {
          let errMessage = createChatMessage(this.nextMessageId('assistant'), 'assistant',
            CHAT_MESSAGE_KIND_CHAT, '[错误] ' + err.message, new Date().getTime());
          this.spec.sessionStore.appendAssistant(errMessage);
        }
      } else if (placeholderCreated) {
        this.spec.sessionStore.deleteMessage(assistantMessageId);
      }
      this.emit(makeAgentError(agentId, this.runId, new Date().getTime(), err.message));
      this.emit(makeAgentEnd(agentId, this.runId, new Date().getTime(), '', 'error', 0, runToolCallCount, false));
      throw err;
    } finally {
      this.busy = false;
      this.aborted = false;
    }
  }

  // 上下文组装（§4.3 contextPolicy）。P1：truncate（子）+ none；summary（主）在 P2 接线。
  private composeContext(systemPrompt: string, priorHistory: ChatMessage[], currentText: string,
    imageDataUrls: string[]): CloudChatMessage[] {
    let messages: CloudChatMessage[] = [{ role: 'system', content: systemPrompt }];
    let history = priorHistory;
    if (this.spec.contextPolicy === 'truncate' && this.spec.truncateMaxTurns > 0) {
      let maxMessages = this.spec.truncateMaxTurns * 2;
      if (history.length > maxMessages) {
        history = history.slice(history.length - maxMessages);
        this.emit(makeContextCompressed(this.spec.id, this.runId, new Date().getTime(),
          priorHistory.length, history.length, this.spec.truncateMaxTurns, false));
      }
    }
    let historyMessages = buildCloudContextMessages(history);
    for (let i = 0; i < historyMessages.length; i++) {
      messages.push(historyMessages[i]);
    }
    messages.push({ role: 'user', content: AgentHarness.buildUserContent(currentText, imageDataUrls) });
    return messages;
  }

  private static buildUserContent(text: string, imageDataUrls: string[]): string | CloudContentPart[] {
    if (imageDataUrls.length === 0) {
      return text;
    }
    let normalized = text.trim().length > 0 ? text.trim() : '请分析这张图片。';
    let textPart: CloudTextPart = { type: 'text', text: normalized };
    let parts: CloudContentPart[] = [textPart];
    for (let i = 0; i < imageDataUrls.length; i++) {
      let imageUrl: CloudImageUrl = { url: imageDataUrls[i] };
      let imagePart: CloudImagePart = { type: 'image_url', image_url: imageUrl };
      parts.push(imagePart);
    }
    return parts;
  }

  private buildUserMessage(text: string, imagePaths: string[]): ChatMessage {
    return createChatMessage(this.nextMessageId('user'), 'user', CHAT_MESSAGE_KIND_CHAT, text,
      new Date().getTime(), [], imagePaths.length > 0 ? imagePaths[0] : '', imagePaths.slice());
  }

  private nextMessageId(prefix: string): string {
    return this.spec.id + '-' + prefix + '-' + this.runId + '-' + new Date().getTime().toString();
  }

  private static assertNoEmptyEntry(values: string[], label: string): void {
    for (let i = 0; i < values.length; i++) {
      if (values[i].trim().length === 0) {
        throw new Error(label + ' 含空项（第' + (i + 1).toString() + '个）。');
      }
    }
  }

  private static preview(content: string): string {
    return content.length <= 500 ? content : content.substring(0, 500) + '...';
  }

  private static cancelledContent(partial: string): string {
    let trimmed = partial.trim();
    return trimmed.length > 0 ? trimmed + '\n\n（已取消）' : '（已取消）';
  }

  private static mapFinishReason(raw: string, reachedLimit: boolean): string {
    if (reachedLimit) {
      return 'limit';
    }
    if (raw === 'tool_terminal') {
      return 'tool_terminal';
    }
    return 'stop';
  }

  private static formatRunTimestamp(date: Date): string {
    let pad = (n: number, width: number): string => n.toString().padStart(width, '0');
    return date.getFullYear().toString() + pad(date.getMonth() + 1, 2) + pad(date.getDate(), 2) +
      '-' + pad(date.getHours(), 2) + pad(date.getMinutes(), 2) + pad(date.getSeconds(), 2) +
      '-' + pad(date.getMilliseconds(), 3);
  }
}
