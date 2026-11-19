import { AppTheme } from '../../utils/AppTheme';
import { FrostedPage } from '../../components/FrostedPage';
import { APP_HEADER_CONTENT_GAP, AppHeader } from '../../components/AppHeader';
import { showToastSafely } from '../../utils/PromptSafe';
import { SubAgentMemoryEntry } from '../../agents/SubAgentMemory';
import {
  SubAgentAuditSummary,
  SubAgentChatTurn,
  SubAgentDetail,
  SubAgentOverview,
  SubAgentToolCallRecord
} from '../../agents/SubAgentTypes';

// 智能体页（功能1）：展示所有子智能体，点进详情查看该 Agent 的记忆条目
// （进餐记录 / 旅游规划记录等）与审计流水（每次任务的输入/工具调用/回答）。
// 详情页顶部支持与子智能体直接多轮聊天（sendChat 由 Index 提供，
// 循环复用与主 Agent 同一套 ChatReactAgent）。记忆/审计数据仍由 Index 经
// SubAgentRegistry 只读提供，本页不做任何持久化写入。

const AGENT_ICON_TEXT: Record<string, string> = { 'health': '健', 'travel': '游' };

@Component
export struct AgentsPage {
  @Prop overviews: SubAgentOverview[] = [];
  @Prop navigationBottomInset: number = 0;
  loadDetail: (agentId: string) => SubAgentDetail = (): SubAgentDetail => {
    return { id: '', displayName: '', description: '', memoryEntries: [], audits: [] };
  };
  // 与子智能体对话：传该 Agent 的对话历史与本轮用户消息，返回它的回复文本。
  sendChat: (agentId: string, history: SubAgentChatTurn[], text: string) => Promise<string> =
    (): Promise<string> => {
      return Promise.resolve('');
    };
  @State private selectedAgentId: string = '';
  @State private detail: SubAgentDetail | null = null;
  @State private chatTurns: SubAgentChatTurn[] = [];
  @State private chatInput: string = '';
  @State private chatBusy: boolean = false;
  @State private detailVersion: number = 0;
  private pageScroller: Scroller = new Scroller();

  private agentIconText(id: string): string {
    let value = AGENT_ICON_TEXT[id];
    return value === undefined ? '能' : value;
  }

  private openAgent(agentId: string): void {
    this.detail = this.loadDetail(agentId);
    this.selectedAgentId = agentId;
    this.chatTurns = [];
    this.chatInput = '';
    this.chatBusy = false;
    this.pageScroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private closeAgent(): void {
    this.selectedAgentId = '';
    this.detail = null;
    this.chatTurns = [];
    this.chatInput = '';
  }

  private async sendChatMessage(): Promise<void> {
    let text = this.chatInput.trim();
    if (text.length === 0 || this.chatBusy || this.selectedAgentId.length === 0) {
      return;
    }
    let agentId = this.selectedAgentId;
    let history = this.chatTurns.slice();
    this.chatTurns = history.concat([{ role: 'user', text: text } as SubAgentChatTurn]);
    this.chatInput = '';
    this.chatBusy = true;
    try {
      let reply = await this.sendChat(agentId, history, text);
      this.chatTurns = this.chatTurns.concat([{ role: 'assistant', text: reply } as SubAgentChatTurn]);
      // 聊天可能写入子 Agent 记忆，刷新详情投影。
      this.detail = this.loadDetail(agentId);
      this.detailVersion += 1;
    } catch (e) {
      let err = e as Error;
      showToastSafely('对话失败：' + err.message, 2000);
    } finally {
      this.chatBusy = false;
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

  @Builder AgentCard(overview: SubAgentOverview) {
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
    ForEach(this.overviews, (overview: SubAgentOverview) => {
      this.AgentCard(overview)
    }, (overview: SubAgentOverview) => overview.id)
  }

  @Builder SectionLabel(text: string) {
    Text(text)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor(AppTheme.text('#7B8290'))
      .width('92%')
      .margin({ top: 22, bottom: 2 })
  }

  @Builder MemoryList(entries: SubAgentMemoryEntry[]) {
    if (entries.length === 0) {
      Text('还没有记忆条目。与该助手对话后，它会把值得长期记住的事实存在这里。')
        .fontSize(13)
        .fontColor(AppTheme.text('#9AA1AE'))
        .width('92%')
        .margin({ top: 8 })
    }
    ForEach(entries, (entry: SubAgentMemoryEntry) => {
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
    }, (entry: SubAgentMemoryEntry) => entry.id)
  }

  @Builder AuditList(audits: SubAgentAuditSummary[]) {
    if (audits.length === 0) {
      Text('还没有任务记录。')
        .fontSize(13)
        .fontColor(AppTheme.text('#9AA1AE'))
        .width('92%')
        .margin({ top: 8 })
    }
    ForEach(audits, (audit: SubAgentAuditSummary) => {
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
          Text('调用工具：' + audit.toolCalls.map((call: SubAgentToolCallRecord): string =>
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
    }, (audit: SubAgentAuditSummary) => audit.runId)
  }

  @Builder ChatBubble(turn: SubAgentChatTurn) {
    Row() {
      if (turn.role === 'user') {
        Blank()
      }
      Text(turn.text)
        .fontSize(14)
        .fontColor(turn.role === 'user' ? Color.White : AppTheme.text('#11182F'))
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
    this.SectionLabel('和它聊聊')
    if (this.chatTurns.length === 0) {
      Text('直接发消息给这个助手，比如让健康助手记一餐、让旅游助手排行程。对话内容它只在本次停留期间记得，值得长期记住的事实它会存进下面的记忆。')
        .fontSize(13)
        .fontColor(AppTheme.text('#9AA1AE'))
        .width('92%')
        .margin({ top: 8 })
    }
    ForEach(this.chatTurns, (turn: SubAgentChatTurn, index: number) => {
      this.ChatBubble(turn)
    }, (turn: SubAgentChatTurn, index: number) => index.toString() + '_' + turn.role)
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
    Row() {
      TextInput({ text: this.chatInput, placeholder: '发消息…' })
        .fontSize(14)
        .layoutWeight(1)
        .height(42)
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

  @Builder DetailView(detail: SubAgentDetail) {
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
