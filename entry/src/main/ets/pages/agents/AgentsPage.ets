import { AppTheme } from '../../utils/AppTheme';
import { FrostedPage } from '../../components/FrostedPage';
import { APP_HEADER_CONTENT_GAP, AppHeader } from '../../components/AppHeader';
import { showToastSafely } from '../../utils/PromptSafe';
import { AgentMemoryEntry } from '../../services/agent/AgentMemory';
import { AgentOperationCancelledError } from '../../domain/agent/AgentOperationCancelledError';
import {
  AgentAuditSummary,
  AgentChatTurn,
  AgentDetail,
  AgentOverview,
  AgentToolCallRecord
} from '../../services/agent/AgentTypes';

// 智能体页（功能1）：展示所有扩展 Agent，点进详情查看 Agent 的记忆条目
// （进餐记录 / 旅游规划记录等）与审计流水（每次任务的输入/工具调用/回答）。
// 详情页顶部支持与扩展 Agent 直接多轮聊天（走 adapter 底座，会话持久化在
// 该 Agent 自己的沙箱里——杀 App 重进仍在），支持发图片（如饮食照片）。
// 记忆/审计数据仍由 Index 经 AgentRegistry 只读提供，本页不做任何持久化写入。

const AGENT_ICON_TEXT: Record<string, string> = { 'health': '健', 'travel': '游' };
const SUB_AGENT_CHAT_IMAGE_MAX = 4;

@Component
export struct AgentsPage {
  @Prop overviews: AgentOverview[] = [];
  @Prop navigationBottomInset: number = 0;
  @Prop @Watch('onInitialAgentIdChanged') initialAgentId: string = '';
  @Prop @Watch('onActiveChanged') isActive: boolean = true;
  loadDetail: (agentId: string) => AgentDetail = (): AgentDetail => {
    return { id: '', displayName: '', description: '', memoryEntries: [], audits: [] };
  };
  // 读回该 Agent 已持久化的会话（沙箱 sessions/，进页时展示）。
  loadChatHistory: (agentId: string) => Promise<AgentChatTurn[]> = async (): Promise<AgentChatTurn[]> => {
    return [];
  };
  // 清空该 Agent 的会话。
  clearChat: (agentId: string) => Promise<void> = async (): Promise<void> => {
  };
  // 选图（复用主聊天相册通道，返回本地 URI）。
  pickImages: (maxCount: number) => Promise<string[]> = (): Promise<string[]> => {
    return Promise.resolve([]);
  };
  // 与子智能体对话：发本轮文本（可带图 URI），多轮历史由底座持久化。
  sendChat: (agentId: string, text: string, imageUris: string[]) => Promise<string> =
    (): Promise<string> => {
      return Promise.resolve('');
    };
  @State private selectedAgentId: string = '';
  @State private detail: AgentDetail | null = null;
  @State private chatTurns: AgentChatTurn[] = [];
  @State private chatInput: string = '';
  @State private chatBusy: boolean = false;
  @State private pendingImageUris: string[] = [];
  private pageScroller: Scroller = new Scroller();
  private chatGeneration: number = 0;
  private handledInitialAgentId: string = '';

  aboutToAppear(): void {
    if (this.isActive) this.onActiveChanged();
  }
  aboutToDisappear(): void { this.chatGeneration++; }

  private onInitialAgentIdChanged(): void {
    if (this.initialAgentId.length === 0) { this.handledInitialAgentId = ''; return; }
    if (this.isActive && this.initialAgentId.length > 0) {
      this.handledInitialAgentId = this.initialAgentId;
      this.openAgent(this.initialAgentId);
    }
  }

  private onActiveChanged(): void {
    if (!this.isActive) {
      this.chatGeneration++;
      this.chatBusy = false;
      return;
    }
    if (this.initialAgentId.length > 0 && this.initialAgentId !== this.handledInitialAgentId) {
      this.handledInitialAgentId = this.initialAgentId;
      this.openAgent(this.initialAgentId);
    } else if (this.selectedAgentId.length > 0) {
      this.reloadVisibleHistory();
    }
  }

  private async reloadVisibleHistory(): Promise<void> {
    let generation = ++this.chatGeneration;
    let agentId = this.selectedAgentId;
    this.chatBusy = true;
    try {
      let turns = await this.loadChatHistory(agentId);
      if (generation === this.chatGeneration && this.isActive) this.chatTurns = turns;
    } catch (error) {
      if (!(error instanceof AgentOperationCancelledError) && generation === this.chatGeneration && this.isActive) {
        showToastSafely('读取会话失败：' + (error as Error).message, 2000);
      }
    } finally { if (generation === this.chatGeneration && this.isActive) this.chatBusy = false; }
  }

  private agentIconText(id: string): string {
    let value = AGENT_ICON_TEXT[id];
    return value === undefined ? '能' : value;
  }

  private async openAgent(agentId: string): Promise<void> {
    let generation = ++this.chatGeneration;
    this.detail = this.loadDetail(agentId);
    this.selectedAgentId = agentId;
    this.chatTurns = [];
    this.chatInput = '';
    this.chatBusy = true;
    this.pendingImageUris = [];
    this.pageScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    try {
      let turns = await this.loadChatHistory(agentId);
      if (generation === this.chatGeneration) this.chatTurns = turns;
    } catch (error) {
      if (!(error instanceof AgentOperationCancelledError) && generation === this.chatGeneration) {
        showToastSafely('读取会话失败：' + (error as Error).message, 2000);
      }
    } finally { if (generation === this.chatGeneration) this.chatBusy = false; }
  }

  private closeAgent(): void {
    this.chatGeneration++;
    this.selectedAgentId = '';
    this.detail = null;
    this.chatTurns = [];
    this.chatInput = '';
    this.pendingImageUris = [];
    this.chatBusy = false;
  }

  private async clearChatHistory(): Promise<void> {
    if (this.selectedAgentId.length === 0 || this.chatBusy) {
      return;
    }
    let agentId = this.selectedAgentId;
    let generation = this.chatGeneration;
    this.chatBusy = true;
    try {
      await this.clearChat(agentId);
      if (generation === this.chatGeneration) this.chatTurns = [];
    } catch (error) {
      if (!(error instanceof AgentOperationCancelledError) && generation === this.chatGeneration) {
        showToastSafely('清空会话失败：' + (error as Error).message, 2000);
      }
    } finally { if (generation === this.chatGeneration) this.chatBusy = false; }
  }

  private async pickChatImages(): Promise<void> {
    if (this.chatBusy) {
      return;
    }
    let remaining = SUB_AGENT_CHAT_IMAGE_MAX - this.pendingImageUris.length;
    if (remaining <= 0) {
      showToastSafely('最多支持 ' + SUB_AGENT_CHAT_IMAGE_MAX.toString() + ' 张图片', 1600);
      return;
    }
    let generation = this.chatGeneration;
    let uris = await this.pickImages(remaining);
    if (generation !== this.chatGeneration) return;
    if (uris.length > 0) {
      this.pendingImageUris = this.pendingImageUris.concat(uris);
    }
  }

  private async sendChatMessage(): Promise<void> {
    let text = this.chatInput.trim();
    let images = this.pendingImageUris.slice();
    if ((text.length === 0 && images.length === 0) || this.chatBusy || this.selectedAgentId.length === 0) {
      return;
    }
    let agentId = this.selectedAgentId;
    let generation = this.chatGeneration;
    let displayText = text.length > 0 ? text : '请分析这张图片。';
    let userTurn: AgentChatTurn = { role: 'user', text: displayText };
    if (images.length > 0) {
      userTurn.imagePaths = images.slice();
    }
    this.chatTurns = this.chatTurns.concat([userTurn]);
    this.chatInput = '';
    this.pendingImageUris = [];
    this.chatBusy = true;
    try {
      let reply = await this.sendChat(agentId, text.length > 0 ? text : displayText, images);
      if (generation !== this.chatGeneration) return;
      this.chatTurns = this.chatTurns.concat([{ role: 'assistant', text: reply } as AgentChatTurn]);
      // 聊天可能写入扩展 Agent 记忆，刷新详情投影；并以持久化会话为准回读（含归档图路径）。
      this.detail = this.loadDetail(agentId);
      let turns = await this.loadChatHistory(agentId);
      if (generation === this.chatGeneration) this.chatTurns = turns;
    } catch (e) {
      let err = e as Error;
      if (!(e instanceof AgentOperationCancelledError) && generation === this.chatGeneration) {
        showToastSafely('对话失败：' + err.message, 2000);
      }
    } finally {
      if (generation === this.chatGeneration) this.chatBusy = false;
    }
  }

  @Builder PageHeader() {
    if (this.selectedAgentId.length === 0) {
      AppHeader({ title: '智能体', showBackButton: false })
    } else {
      AppHeader({
        title: this.detail === null ? '智能体' : this.detail.displayName,
        showBackButton: true,
        onBackClick: (): void => { this.closeAgent(); }
      })
    }
  }

  @Builder AgentCard(overview: AgentOverview) {
    Row() {
      Text(this.agentIconText(overview.id))
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.text(Color.White))
        .width(48)
        .height(48)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppTheme.filledBackground('#4F68FF'))
        .borderRadius(16)
      Column() {
        Text(overview.displayName)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text('#11182F'))
          .width('100%')
        Text(overview.description)
          .fontSize(12)
          .fontColor(AppTheme.text('#7B8290'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 4 })
        Text('记忆 ' + overview.memoryCount.toString() + ' 条 · 任务 ' + overview.auditCount.toString() + ' 次')
          .fontSize(11)
          .fontColor(AppTheme.text('#9AA1AE'))
          .width('100%')
          .margin({ top: 6 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12, right: 10 })
      Text('›')
        .fontSize(28)
        .fontColor(AppTheme.text('#8A93A3'))
    }
    .width('92%')
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(18)
    .margin({ top: 12 })
    .onClick(() => { this.openAgent(overview.id); })
  }

  @Builder ListView() {
    if (this.overviews.length === 0) {
      Text('暂无可用子智能体')
        .fontSize(14)
        .fontColor(AppTheme.text('#9AA1AE'))
        .margin({ top: 40 })
    }
    ForEach(this.overviews, (overview: AgentOverview) => {
      this.AgentCard(overview)
    }, (overview: AgentOverview) => overview.id)
  }

  @Builder SectionLabel(text: string) {
    Text(text)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor(AppTheme.text('#7B8290'))
      .width('92%')
      .margin({ top: 22, bottom: 2 })
  }

  @Builder MemoryList(entries: AgentMemoryEntry[]) {
    if (entries.length === 0) {
      Text('还没有记忆条目。与该助手对话后，它会把值得长期记住的事实存在这里。')
        .fontSize(13)
        .fontColor(AppTheme.text('#9AA1AE'))
        .width('92%')
        .margin({ top: 8 })
    }
    ForEach(entries, (entry: AgentMemoryEntry) => {
      Row() {
        Column() {
          Text(entry.text)
            .fontSize(14)
            .fontColor(AppTheme.text('#11182F'))
            .width('100%')
          Text(entry.createdAt)
            .fontSize(11)
            .fontColor(AppTheme.text('#9AA1AE'))
            .width('100%')
            .margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('92%')
      .padding(14)
      .backgroundColor(AppTheme.background(Color.White))
      .borderRadius(14)
      .margin({ top: 10 })
    }, (entry: AgentMemoryEntry) => entry.id)
  }

  @Builder AuditList(audits: AgentAuditSummary[]) {
    if (audits.length === 0) {
      Text('还没有任务记录。')
        .fontSize(13)
        .fontColor(AppTheme.text('#9AA1AE'))
        .width('92%')
        .margin({ top: 8 })
    }
    ForEach(audits, (audit: AgentAuditSummary) => {
      Column() {
        Text(audit.userMessage)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.text('#11182F'))
          .width('100%')
        Text(audit.content)
          .fontSize(13)
          .fontColor(AppTheme.text('#5B6472'))
          .width('100%')
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 6 })
        if (audit.toolCalls.length > 0) {
          Text('调用工具：' + audit.toolCalls.map((call: AgentToolCallRecord): string =>
            call.toolName + (call.success ? '' : '(失败)')).join('、'))
            .fontSize(11)
            .fontColor(AppTheme.text('#9AA1AE'))
            .width('100%')
            .margin({ top: 6 })
        }
        Text(audit.startedAt + ' · ' + audit.finishReason)
          .fontSize(11)
          .fontColor(AppTheme.text('#9AA1AE'))
          .width('100%')
          .margin({ top: 6 })
      }
      .alignItems(HorizontalAlign.Start)
      .width('92%')
      .padding(14)
      .backgroundColor(AppTheme.background(Color.White))
      .borderRadius(14)
      .margin({ top: 10 })
    }, (audit: AgentAuditSummary) => audit.runId)
  }

  @Builder BubbleImages(paths: string[]) {
    Row({ space: 6 }) {
      ForEach(paths, (path: string, index: number) => {
        Image(path)
          .width(64)
          .height(64)
          .borderRadius(10)
          .objectFit(ImageFit.Cover)
          .alt($r('app.media.chat_card_image'))
      }, (path: string, index: number) => index.toString() + '_' + path)
    }
    .margin({ bottom: 6 })
  }

  @Builder ChatBubble(turn: AgentChatTurn) {
    Row() {
      if (turn.role === 'user') {
        Blank()
      }
      Column() {
        if (turn.imagePaths !== undefined && turn.imagePaths.length > 0) {
          this.BubbleImages(turn.imagePaths)
        }
        if (turn.text.length > 0) {
          Text(turn.text)
            .fontSize(14)
            .fontColor(turn.role === 'user' ? Color.White : AppTheme.text('#11182F'))
        }
      }
      .alignItems(turn.role === 'user' ? HorizontalAlign.End : HorizontalAlign.Start)
      .backgroundColor(turn.role === 'user' ? AppTheme.filledBackground('#4F68FF') : AppTheme.background(Color.White))
      .borderRadius(14)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .constraintSize({ maxWidth: '78%' })
      if (turn.role !== 'user') {
        Blank()
      }
    }
    .width('92%')
    .margin({ top: 8 })
  }

  @Builder ChatSection() {
    Row() {
      Text('和它聊聊')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppTheme.text('#7B8290'))
        .layoutWeight(1)
      if (this.chatTurns.length > 0) {
        Text('清空对话')
          .fontSize(13)
          .fontColor(AppTheme.text('#9AA1AE'))
          .onClick(() => { this.clearChatHistory(); })
      }
    }
    .width('92%')
    .margin({ top: 22, bottom: 2 })
    if (this.chatTurns.length === 0) {
      Text('直接发消息给这个助手，比如让健康助手记一餐、让旅游助手排行程；也可以点「+」发图片（如饮食照片）。对话会保存在这个助手的记忆里，下次进来还能接着聊。')
        .fontSize(13)
        .fontColor(AppTheme.text('#9AA1AE'))
        .width('92%')
        .margin({ top: 8 })
    }
    ForEach(this.chatTurns, (turn: AgentChatTurn, index: number) => {
      this.ChatBubble(turn)
    }, (turn: AgentChatTurn, index: number) => index.toString() + '_' + turn.role)
    if (this.chatBusy) {
      Row() {
        LoadingProgress()
          .width(20)
          .height(20)
          .color(AppTheme.text('#7B8290'))
        Text('思考中…')
          .fontSize(13)
          .fontColor(AppTheme.text('#9AA1AE'))
          .margin({ left: 8 })
      }
      .width('92%')
      .margin({ top: 8 })
    }
    if (this.pendingImageUris.length > 0) {
      Row({ space: 8 }) {
        ForEach(this.pendingImageUris, (uri: string, index: number) => {
          Stack({ alignContent: Alignment.TopEnd }) {
            Image(uri)
              .width(56)
              .height(56)
              .borderRadius(10)
              .objectFit(ImageFit.Cover)
            Text('✕')
              .fontSize(12)
              .fontColor(Color.White)
              .backgroundColor('#80000000')
              .borderRadius(8)
              .padding({ left: 4, right: 4, top: 1, bottom: 1 })
              .onClick(() => {
                this.pendingImageUris = this.pendingImageUris.filter((_item: string, i: number): boolean => i !== index);
              })
          }
        }, (uri: string, index: number) => index.toString() + '_' + uri)
      }
      .width('92%')
      .margin({ top: 8 })
    }
    Row() {
      Button('+')
        .fontSize(20)
        .width(42)
        .height(42)
        .backgroundColor(AppTheme.background(Color.White))
        .fontColor(AppTheme.text('#5B6472'))
        .enabled(!this.chatBusy)
        .onClick(() => { this.pickChatImages(); })
      TextInput({ text: this.chatInput, placeholder: '发消息…' })
        .fontSize(14)
        .layoutWeight(1)
        .height(42)
        .margin({ left: 8 })
        .backgroundColor(AppTheme.background(Color.White))
        .borderRadius(21)
        .onChange((value: string) => { this.chatInput = value; })
        .onSubmit(() => { this.sendChatMessage(); })
      Button(this.chatBusy ? '…' : '发送')
        .fontSize(14)
        .height(42)
        .margin({ left: 8 })
        .enabled(!this.chatBusy)
        .onClick(() => { this.sendChatMessage(); })
    }
    .width('92%')
    .margin({ top: 10 })
  }

  @Builder DetailView(detail: AgentDetail) {
    Text(detail.description)
      .fontSize(13)
      .fontColor(AppTheme.text('#7B8290'))
      .width('92%')
      .margin({ top: 12 })
    this.ChatSection()
    this.SectionLabel('记忆条目')
    this.MemoryList(detail.memoryEntries)
    this.SectionLabel('任务记录（审计）')
    this.AuditList(detail.audits)
  }

  @Builder PageContent() {
    Scroll(this.pageScroller) {
      Column() {
        if (this.selectedAgentId.length === 0) {
          this.ListView()
        } else if (this.detail !== null) {
          this.DetailView(this.detail)
        }
      }
      .width('100%')
      .padding({ top: APP_HEADER_CONTENT_GAP, bottom: this.navigationBottomInset + 40 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
    .backgroundColor(AppTheme.background('#F7FAFE'))
    .clip(false)
  }

  build() {
    FrostedPage({
      pageBackgroundColor: '#F7FAFE',
      scrollers: [this.pageScroller],
      headerBuilder: (): void => { this.PageHeader(); },
      contentBuilder: (): void => { this.PageContent(); }
    })
  }
}
