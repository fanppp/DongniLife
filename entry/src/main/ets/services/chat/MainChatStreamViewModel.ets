import { buildAssistantStreamingRenderContent, buildChatToolTraceLine, createChatStreamThinkingState,
  parseChatStreamThinkingDelta, ChatStreamThinkingState, ChatMessage, ChatSessionRecord,
  chatMessageImagePaths } from '../../domain/chat/ChatSessionTypes';
import { ChatStreamPersistencePort } from '../../ports/chat/ChatStreamPersistencePort';
import { ChatOrchestratorEvent } from '../../ports/chat/ChatOrchestratorPort';
import { cancelledChatContent, unfinishedChatContent } from './ChatRunProjection';
import { buildChatActionCardBlock, ChatCardAction } from '../../domain/chat/ChatActionCard';
import { MainChatExecutionPort } from '../../ports/chat/MainChatExecutionPort';
import { ChatRunStatePort } from '../../ports/chat/ChatRunStatePort';
import { CloudChatMessage } from '../../ports/model/CloudModelPort';
import { AgentRunResult, FINISH_REASON_LOOP_DETECTED, isInconclusiveFinishReason } from '../../agent-core/runtime/AgentRuntimeTypes';
import { ChatPreparationPort, ChatTurnPort, MainChatStreamFailureCallbacks,
  MainChatTurnCallbacks } from '../../ports/chat/ChatTurnPort';

export interface MainChatStreamSnapshot {
  content: string;
  visibleContent: string;
  thinkingContent: string;
  toolTraceLines: string[];
}
export class MainChatStreamRun implements ChatTurnPort {
  private closed: boolean = false;
  private readonly stream: MainChatStreamViewModel;
  private readonly persistence: ChatStreamPersistencePort;
  private readonly sessionId: string;
  private readonly messageId: string;
  private readonly execution: MainChatExecutionPort;
  private readonly runState: ChatRunStatePort;
  private readonly generation: number;
  constructor(stream: MainChatStreamViewModel, persistence: ChatStreamPersistencePort, sessionId: string, messageId: string,
    execution: MainChatExecutionPort, runState: ChatRunStatePort, generation: number) {
    this.stream = stream; this.persistence = persistence; this.sessionId = sessionId; this.messageId = messageId;
    this.execution = execution; this.runState = runState; this.generation = generation;
  }
  async runTurn(preparation: ChatPreparationPort, userMessage: ChatMessage, task: string,
    thinkingEnabled: boolean, callbacks: MainChatTurnCallbacks): Promise<void> {
    let messageCreated = false;
    this.persistence.reset();
    try {
      let session = callbacks.loadSession();
      if (session === null) throw new Error('发起会话已不存在，无法继续云端聊天。');
      let context = await preparation.prepare(session, userMessage, {
        requireActive: (): void => this.runState.requireActive(this.generation),
        onSummary: callbacks.onSummary, onNotice: callbacks.onNotice, onCompression: callbacks.log
      });
      this.runState.requireActive(this.generation);
      callbacks.append('');
      messageCreated = true;
      callbacks.log('ReAct 云端聊天开始，Think：' + (thinkingEnabled ? '开启' : '关闭') + '，任务：' + task);
      await this.execute(context.messages, task, context.imageDataUrls, callbacks.log, context.imagePaths ?? chatMessageImagePaths(userMessage));
    } catch (error) {
      if (!this.runState.isDisposed) {
        this.finishFailure(this.runState.cancelRequested, this.runState.timedOut, error as Error, messageCreated, callbacks);
      }
    } finally {
      this.close();
    }
  }
  async execute(messages: CloudChatMessage[], requestText: string, imageDataUrls: string[],
    log: (message: string) => void, imagePaths: string[] = []): Promise<AgentRunResult> {
    this.runState.requireActive(this.generation);
    let result = await this.execution.run({
      sessionId: this.sessionId, operationId: this.runState.operationId, cancellation: this.runState,
      messages: messages, requestText: requestText, imageDataUrls: imageDataUrls,
      imagePaths: imagePaths.slice(),
      onPluginError: (message: string): void => {
        if (this.runState.acceptsEvents(this.generation)) log('主 Agent Plugin 错误：' + message);
      },
      onEvent: (event: ChatOrchestratorEvent): void => {
        if (this.runState.acceptsEvents(this.generation)) this.onEvent(event);
      }
    });
    this.runState.requireActive(this.generation);
    let streamed = this.stream.snapshot().content.length > 0 ? this.stream.renderContent() : result.content;
    if (isInconclusiveFinishReason(result.finishReason)) {
      this.persistFinal(unfinishedChatContent(streamed, result.finishReason === FINISH_REASON_LOOP_DETECTED));
    } else {
      this.finishResponse(result.content);
    }
    let finishReason = result.finishReason.length > 0 ? '\nfinish_reason: ' + result.finishReason : '';
    log('ReAct 云端聊天返回：\n' + result.content + finishReason);
    return result;
  }
  onEvent(event: ChatOrchestratorEvent): void {
    if (this.closed) return;
    if (event.kind === 'message_reset') {
      // 主助手只是口头声称转交：撤掉这段叙述，只保留随后的真实结果。
      this.stream.reset();
      this.persistence.schedule(this.sessionId, this.messageId, this.stream.renderContent(), this.trace());
      return;
    }
    if (event.kind !== 'message_update' && event.kind !== 'tool_end') return;
    let snapshot = this.stream.apply(event.kind, event.content, event.toolName, event.argumentsText);
    this.persistence.schedule(this.sessionId, this.messageId, this.stream.renderContent(), snapshot.toolTraceLines);
  }
  trace(): string[] { return this.stream.snapshot().toolTraceLines; }
  cancelledContent(timedOut: boolean): string { return cancelledChatContent(this.stream.renderContent(), timedOut); }
  finishResponse(response: string): void {
    this.persistFinal(this.stream.snapshot().content.length > 0 ? this.stream.renderContent() : response);
  }
  private persistFinal(content: string): void {
    this.persistence.finish(this.sessionId, this.messageId, content, this.trace());
  }
  finishCancelled(timedOut: boolean): void {
    this.persistence.finish(this.sessionId, this.messageId, this.cancelledContent(timedOut), this.trace());
  }
  finishFailure(cancelled: boolean, timedOut: boolean, error: Error, messageCreated: boolean,
    callbacks: MainChatStreamFailureCallbacks): void {
    if (cancelled) {
      if (messageCreated) this.finishCancelled(timedOut);
      else { this.persistence.reset(); callbacks.append(this.cancelledContent(timedOut)); }
      callbacks.log(timedOut ? 'ReAct 云端聊天已超时。' : 'ReAct 云端聊天已取消。');
      return;
    }
    this.persistence.reset();
    let retryAction: ChatCardAction = { label: '重试', message: '请重试刚才的请求。' };
    let content = '[错误] ' + error.message + '\n\n' +
      buildChatActionCardBlock('本次回复失败，可一键重试', [retryAction]);
    if (messageCreated) callbacks.update(content, this.trace());
    else callbacks.append(content);
    callbacks.log('ReAct 云端聊天失败：' + error.message);
  }
  close(): void { this.closed = true; this.stream.close(); }
}

export class MainChatStreamViewModel {
  private thinkingEnabled: boolean;
  private closed: boolean = false;
  private state: ChatStreamThinkingState;
  private snapshotValue: MainChatStreamSnapshot = {
    content: '', visibleContent: '', thinkingContent: '', toolTraceLines: []
  };

  constructor(thinkingEnabled: boolean) {
    this.thinkingEnabled = thinkingEnabled;
    this.state = createChatStreamThinkingState(thinkingEnabled);
  }

  apply(kind: string, content?: string, toolName?: string, argumentsText?: string): MainChatStreamSnapshot {
    if (this.closed) return this.snapshot();
    if (kind === 'message_update') {
      let delta = content === undefined ? '' : content;
      this.snapshotValue.content += delta;
      if (this.thinkingEnabled) {
        let parsed = parseChatStreamThinkingDelta(delta, this.state);
        this.state = parsed.state;
        this.snapshotValue.thinkingContent += parsed.thinkingDelta;
        this.snapshotValue.visibleContent += parsed.contentDelta;
      }
    } else if (kind === 'tool_end') {
      this.snapshotValue.toolTraceLines.push(buildChatToolTraceLine(toolName === undefined ? '' : toolName,
        argumentsText === undefined ? '' : argumentsText, content === undefined ? '' : content));
    }
    return this.snapshot();
  }

  /** 清空已经流出的正文和思考内容，保留工具执行记录。 */
  reset(): void {
    if (this.closed) return;
    this.state = createChatStreamThinkingState(this.thinkingEnabled);
    this.snapshotValue = { content: '', visibleContent: '', thinkingContent: '',
      toolTraceLines: this.snapshotValue.toolTraceLines };
  }

  renderContent(): string {
    return this.thinkingEnabled ? buildAssistantStreamingRenderContent(
      this.snapshotValue.visibleContent, this.snapshotValue.thinkingContent) : this.snapshotValue.content;
  }

  snapshot(): MainChatStreamSnapshot {
    return { content: this.snapshotValue.content, visibleContent: this.snapshotValue.visibleContent,
      thinkingContent: this.snapshotValue.thinkingContent,
      toolTraceLines: this.snapshotValue.toolTraceLines.slice() };
  }

  close(): void { this.closed = true; }
}
