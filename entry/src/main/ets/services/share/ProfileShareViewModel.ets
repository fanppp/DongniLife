import { ProfileShareAnalysisConfig, ProfileShareAnalysisPort, ProfileShareStreamPort } from '../../ports/share/ProfileShareAnalysisPort';
import { ProfileShareSnapshotInput, ProfileShareSnapshotPort } from '../../ports/share/ProfileShareSnapshotPort';
import { ProfileShareEnvelope } from '../../domain/share/ProfileShareTypes';
import { ChatMessage, createChatMessage, CHAT_MESSAGE_KIND_CHAT, CHAT_MESSAGE_KIND_CONTEXT_NOTICE } from '../../domain/chat/ChatSessionTypes';
import { ProfileShareReceivedEvent } from '../../ports/share/ProfileKnockSharePort';
import { ChatMessageIdPort } from '../../ports/chat/ChatMessageIdPort';
import { WallClockPort } from '../../ports/platform/WallClockPort';

export interface ProfileShareAnalysisInput {
  localProfile: string;
  remoteProfile: string;
  config: ProfileShareAnalysisConfig;
}

export interface ProfileShareRunResult {
  status: 'completed' | 'failed' | 'cancelled';
  error: string;
}

export interface ProfileShareConversationDraft {
  title: string;
  notice: string;
  question: string;
  pending: string;
}
export interface ProfileShareReceiveActions {
  openChat: () => void;
  createSession: (title: string) => string;
  append: (sessionId: string, message: ChatMessage) => void;
  plannerReady: () => boolean;
  update: (sessionId: string, messageId: string, content: string) => void;
  localProfile: () => string;
  log: (message: string) => void;
}

export class ProfileShareViewModel {
  private readonly analysis: ProfileShareAnalysisPort;
  private readonly stream: ProfileShareStreamPort;
  private readonly onActive: (active: boolean) => void;
  private readonly snapshot: ProfileShareSnapshotPort | null;
  private readonly readConfig: (() => ProfileShareAnalysisConfig) | null;
  private readonly messageIds: ChatMessageIdPort | null;
  private readonly clock: WallClockPort | null;
  private generation: number = 0;
  private disposed: boolean = false;
  private running: boolean = false;
  private cancelling: boolean = false;
  private pendingRuns: Promise<void>[] = [];

  constructor(analysis: ProfileShareAnalysisPort, stream: ProfileShareStreamPort, onActive: (active: boolean) => void,
    snapshot: ProfileShareSnapshotPort | null = null, readConfig: (() => ProfileShareAnalysisConfig) | null = null,
    messageIds: ChatMessageIdPort | null = null, clock: WallClockPort | null = null) {
    this.analysis = analysis; this.stream = stream; this.onActive = onActive; this.snapshot = snapshot;
    this.readConfig = readConfig;
    this.messageIds = messageIds; this.clock = clock;
  }
  buildEnvelope(input: ProfileShareSnapshotInput): ProfileShareEnvelope {
    if (this.snapshot === null) throw new Error('Profile share snapshot is not configured');
    return this.snapshot.buildEnvelope(input);
  }
  conversationDraft(source: string, sourceUri: string, now: number): ProfileShareConversationDraft {
    let date = new Date(now);
    let timeText = String(date.getMonth() + 1).padStart(2, '0') + '-' +
      String(date.getDate()).padStart(2, '0') + ' ' + String(date.getHours()).padStart(2, '0') + ':' +
      String(date.getMinutes()).padStart(2, '0');
    let label = source.indexOf('dataReceive') >= 0 || source.indexOf('Inbox') >= 0 ? '一碰' : '分享';
    let sourceText = sourceUri.length > 0 ? '\n文件：' + sourceUri : '';
    return { title: label + '同频报告 ' + timeText,
      notice: '收到一碰分享的用户画像，已创建新的云端 Agent 会话，正在准备生成同频报告。' + sourceText,
      question: '请根据本机用户画像和对方刚刚通过碰一碰分享的用户画像，分析两个人的画像相似度和同频点，并生成同频报告。',
      pending: '正在根据双方画像生成同频报告...' };
  }
  writeConversation(draft: ProfileShareConversationDraft, nextId: (prefix: string) => string,
    now: () => number, append: (message: ChatMessage) => void,
    canContinue: () => boolean = (): boolean => true): string {
    if (!canContinue()) return '';
    append(createChatMessage(nextId('profile-share'), 'system', CHAT_MESSAGE_KIND_CONTEXT_NOTICE, draft.notice, now()));
    if (!canContinue()) return '';
    append(createChatMessage(nextId('profile-user'), 'user', CHAT_MESSAGE_KIND_CHAT, draft.question, now()));
    if (!canContinue()) return '';
    let assistantId = nextId('profile-report');
    append(createChatMessage(assistantId, 'assistant', CHAT_MESSAGE_KIND_CHAT, draft.pending, now()));
    return assistantId;
  }
  async receive(event: ProfileShareReceivedEvent, actions: ProfileShareReceiveActions): Promise<void> {
    if (this.disposed || this.cancelling) return;
    let generation = this.generation + 1;
    this.cancel();
    if (this.disposed || generation !== this.generation) return;
    let messageIds = this.messageIds;
    let clock = this.clock;
    if (messageIds === null || clock === null) throw new Error('Profile share identity is not configured');
    let activeIds: ChatMessageIdPort = messageIds;
    let activeClock: WallClockPort = clock;
    actions.openChat();
    if (this.disposed || generation !== this.generation) return;
    let draft = this.conversationDraft(event.source, event.sourceUri, clock.nowMs());
    if (this.disposed || generation !== this.generation) return;
    let sessionId = actions.createSession(draft.title);
    if (this.disposed || generation !== this.generation) return;
    if (sessionId.length === 0) {
      actions.log('[一碰分享] 云端 Agent 会话创建失败，无法写入同频报告。');
      return;
    }
    let messageId = this.writeConversation(draft, (prefix: string): string => prefix + '-' + activeIds.nextId(),
      (): number => activeClock.nowMs(),
      (message: ChatMessage): void => {
        if (!this.disposed && generation === this.generation) actions.append(sessionId, message);
      }, (): boolean => !this.disposed && generation === this.generation);
    if (this.disposed || generation !== this.generation) return;
    if (!actions.plannerReady()) {
      if (this.disposed || generation !== this.generation) return;
      actions.update(sessionId, messageId, '已收到对方画像，但 Planner 服务地址或 API Key 尚未配置，暂时无法生成同频报告。');
      return;
    }
    if (this.disposed || generation !== this.generation) return;
    let result = await this.run(sessionId, messageId, (): ProfileShareAnalysisInput => {
      let localProfile = actions.localProfile();
      if (this.disposed || this.generation !== generation + 1) throw new Error('Profile share cancelled');
      if (this.readConfig === null) throw new Error('Profile share configuration is not available');
      return { localProfile: localProfile, remoteProfile: event.profileText, config: this.readConfig() };
    });
    if (this.disposed || this.generation !== generation + 1) return;
    if (result.status === 'completed') actions.log('[一碰分享] 同频报告生成完成。');
    else if (result.status === 'failed') actions.log('[一碰分享] 同频报告生成失败：' + result.error);
  }
  cancel(): void {
    if (this.cancelling) return;
    this.generation++;
    this.running = false;
    this.cancelling = true;
    try { this.analysis.cancel(); } finally {
      try { this.stream.cancel(); } finally {
        this.cancelling = false;
        this.publishActive(false);
      }
    }
  }
  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    try { this.cancel(); } finally { this.stream.dispose(); }
  }
  async settleCleanup(): Promise<boolean> {
    await Promise.all(this.pendingRuns.slice());
    let clean = await this.analysis.settleCleanup();
    return clean && this.pendingRuns.length === 0;
  }
  run(sessionId: string, messageId: string, input: () => ProfileShareAnalysisInput): Promise<ProfileShareRunResult> {
    let finish: () => void = (): void => {};
    let tracked = new Promise<void>((resolve: () => void): void => { finish = resolve; });
    this.pendingRuns.push(tracked);
    tracked.then((): void => {
      this.pendingRuns = this.pendingRuns.filter((item: Promise<void>): boolean => item !== tracked);
    });
    let operation = this.runWork(sessionId, messageId, input);
    operation.then((): void => finish(), (_error: Error): void => finish());
    return operation;
  }
  private async runWork(sessionId: string, messageId: string, input: () => ProfileShareAnalysisInput): Promise<ProfileShareRunResult> {
    if (this.disposed || this.running || this.cancelling) return { status: 'cancelled', error: '' };
    this.running = true;
    let generation = ++this.generation;
    let content = '';
    try {
      this.stream.begin(sessionId, messageId);
      if (this.disposed || generation !== this.generation) return { status: 'cancelled', error: '' };
      this.publishActive(true);
      if (this.disposed || generation !== this.generation) return { status: 'cancelled', error: '' };
      let request = input();
      if (this.disposed || generation !== this.generation) return { status: 'cancelled', error: '' };
      let response = await this.analysis.analyze(request.localProfile, request.remoteProfile, request.config, (delta: string): void => {
        if (this.disposed || generation !== this.generation) return;
        content += delta;
        this.stream.schedule(sessionId, messageId, content);
      });
      if (this.disposed || generation !== this.generation) return { status: 'cancelled', error: '' };
      let finalContent = content.length > 0 ? content : response;
      if (finalContent.trim().length === 0) throw new Error('Planner 返回了空的同频报告。');
      this.stream.finish(sessionId, messageId, finalContent);
      if (this.disposed || generation !== this.generation) return { status: 'cancelled', error: '' };
      this.running = false;
      this.publishActive(false);
      return { status: 'completed', error: '' };
    } catch (error) {
      if (this.disposed || generation !== this.generation) return { status: 'cancelled', error: '' };
      let message = (error as Error).message;
      let suffix = '[错误] 同频报告生成失败：' + message;
      this.stream.finish(sessionId, messageId, content.length > 0 ? content + '\n\n' + suffix : suffix);
      if (this.disposed || generation !== this.generation) return { status: 'cancelled', error: '' };
      this.running = false;
      this.publishActive(false);
      return { status: 'failed', error: message };
    } finally {
      if (generation === this.generation) this.running = false;
    }
  }

  private publishActive(active: boolean): void {
    try { this.onActive(active); } catch (_error) {}
  }
}
