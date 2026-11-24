import { ChatRunStatePort } from '../../ports/chat/ChatRunStatePort';
import { ChatStreamPersistencePort } from '../../ports/chat/ChatStreamPersistencePort';
import { ChatSessionViewState } from '../../domain/chat/ChatSessionViewState';
import { ChatVoiceMetadata } from '../../domain/chat/VoiceInteractionTypes';
import { ChatMessage, ChatSessionRecord, createChatMessage, CHAT_MESSAGE_KIND_CHAT,
  CHAT_MESSAGE_KIND_CONTEXT_NOTICE } from '../../domain/chat/ChatSessionTypes';
import { CHAT_CONTEXT_COMPRESSION_NOTICE } from '../../domain/chat/ChatContextBudget';
import { normalizeChatImageAttachments } from '../../domain/chat/ChatImagePolicy';
import { ChatPreparationPort, ChatTurnPort } from '../../ports/chat/ChatTurnPort';
import { ChatSessionCommandPort } from '../../ports/chat/ChatSessionCommandPort';

export interface MainChatSendCallbacks {
  publishSession: (state: ChatSessionViewState) => void;
  onAccepted: () => void;
  onBusy: (busy: boolean) => void;
  onError: (error: Error) => void;
  log: (message: string) => void;
}

export class MainChatViewModel {
  private readonly state: ChatRunStatePort;
  private readonly persistence: ChatStreamPersistencePort;
  private readonly sessions: () => ChatSessionCommandPort;
  private readonly prepare: (operationId: string) => ChatPreparationPort;
  private readonly createStream: (thinking: boolean, sessionId: string, messageId: string, generation: number) => ChatTurnPort;
  constructor(state: ChatRunStatePort, persistence: ChatStreamPersistencePort, sessions: () => ChatSessionCommandPort,
    prepare: (operationId: string) => ChatPreparationPort,
    createStream: (thinking: boolean, sessionId: string, messageId: string, generation: number) => ChatTurnPort) {
    this.state = state; this.persistence = persistence; this.sessions = sessions;
    this.prepare = prepare; this.createStream = createStream;
  }
  async send(input: () => string, imageUris: string[], thinking: () => boolean, callbacks: MainChatSendCallbacks,
    voice?: ChatVoiceMetadata): Promise<void> {
    if (input().trim().length === 0 && normalizeChatImageAttachments(imageUris).length === 0) return;
    let accepted = false;
    let acceptedGeneration = 0;
    try {
      await this.state.run(async (): Promise<void> => {
        let generation = this.state.generation;
        let operationId = this.state.operationId;
        try { await this.sendAccepted(input(), imageUris, thinking, callbacks, generation, operationId, voice); }
        finally { this.persistence.clearPendingPersistence(); }
      }, (): void => { accepted = true; acceptedGeneration = this.state.generation; callbacks.onBusy(true); });
    } catch (error) {
      if (!this.state.isDisposed && (!accepted || this.state.generation === acceptedGeneration)) callbacks.onError(error as Error);
    } finally {
      if (accepted && !this.state.isDisposed && this.state.generation === acceptedGeneration) callbacks.onBusy(false);
    }
  }
  private async sendAccepted(input: string, imageUris: string[], thinking: () => boolean,
    callbacks: MainChatSendCallbacks, generation: number, operationId: string, voice?: ChatVoiceMetadata): Promise<void> {
    let sessions = this.sessions();
    let initial = sessions.ensureActive();
    if (!this.state.acceptsEvents(generation)) return;
    callbacks.publishSession(initial);
    if (!this.state.acceptsEvents(generation)) return;
    if (initial.activeSession === null) { callbacks.log('会话初始化失败，无法调用 Planner。'); return; }
    let sessionId = initial.activeSession.id;
    let preparation = this.prepare(operationId);
    if (!this.state.acceptsEvents(generation)) return;
    let appended = sessions.prepareUserMessage(sessionId, input, imageUris,
      (): string => sessions.nextMessageId('user'), (): number => sessions.nowMs(), voice);
    if (!this.state.acceptsEvents(generation)) return;
    callbacks.publishSession(appended.state);
    if (!this.state.acceptsEvents(generation)) return;
    if (appended.status !== 'appended') throw new Error('保存用户消息失败，请重试。');
    callbacks.onAccepted();
    if (!this.state.acceptsEvents(generation)) return;
    let messageId = sessions.nextMessageId('assistant');
    let thinkingEnabled = thinking();
    if (!this.state.acceptsEvents(generation)) return;
    let stream = this.createStream(thinkingEnabled, sessionId, messageId, generation);
    await stream.runTurn(preparation, appended.message, appended.task, thinkingEnabled, {
      loadSession: (): ChatSessionRecord | null =>
        this.state.acceptsEvents(generation) ? sessions.loadSession(sessionId) : null,
      onSummary: (summary: string, untilMessageId: string, count: number): void => {
        if (!this.state.acceptsEvents(generation)) return;
        let updated = sessions.updateContextSummary(sessionId, summary, sessions.nowMs(), untilMessageId, count);
        if (this.state.acceptsEvents(generation)) callbacks.publishSession(updated);
      },
      onNotice: (): void => {
        if (!this.state.acceptsEvents(generation)) return;
        let notice = createChatMessage(sessions.nextMessageId('context-notice'), 'system', CHAT_MESSAGE_KIND_CONTEXT_NOTICE,
          CHAT_CONTEXT_COMPRESSION_NOTICE, sessions.nowMs());
        if (!this.state.acceptsEvents(generation)) return;
        let updated = sessions.appendToSession(sessionId, notice);
        if (this.state.acceptsEvents(generation)) callbacks.publishSession(updated);
      },
      append: (content: string): void => {
        if (!this.state.acceptsEvents(generation)) return;
        let message: ChatMessage = createChatMessage(messageId, 'assistant', CHAT_MESSAGE_KIND_CHAT, content, sessions.nowMs());
        if (!this.state.acceptsEvents(generation)) return;
        let updated = sessions.appendToSession(sessionId, message);
        if (this.state.acceptsEvents(generation)) callbacks.publishSession(updated);
      },
      update: (content: string, trace: string[]): void => {
        if (!this.state.acceptsEvents(generation)) return;
        let updated = sessions.updateMessageInSession(sessionId, messageId, content, trace);
        if (this.state.acceptsEvents(generation)) callbacks.publishSession(updated);
      },
      log: (message: string): void => { if (this.state.acceptsEvents(generation)) callbacks.log(message); }
    });
  }
}
