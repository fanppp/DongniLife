import { TravelPlanningBridge } from '../../adapters/agent/TravelPlanningBridge';
import { TRAVEL_PLAN_CHANGE_KEY } from '../../ports/travel/TravelPlanPort';
import { travelJourneyStateLabel } from '../../domain/travel/TravelJourneyView';
import type { TravelJourneyView } from '../../domain/travel/TravelJourneyView';
import { AppTheme } from '../../utils/AppTheme';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FrostedPage } from '../../components/FrostedPage';
import { APP_HEADER_CONTENT_GAP, AppHeader } from '../../components/AppHeader';
import { showToastSafely } from '../../utils/PromptSafe';
import { AgentMemoryEntry } from '../../services/agent/AgentMemory';
import { AgentOperationCancelledError } from '../../domain/agent/AgentOperationCancelledError';
import { ChatPage } from '../chat/ChatPage';
import { HealthMealPanel } from '../../components/health/HealthMealPanel';
import { MealDraft, MealRecord } from '../../domain/health/MealModels';
import { WeightSaveInput, WeightRecord } from '../../domain/health/WeightModels';
import { HealthReport, ReportPeriodType } from '../../domain/health/HealthReport';
import type { DailyNutritionAnalysis } from '../../domain/health/DailyNutritionAnalysis';
import { subAgentChatMessages } from './SubAgentChatMessages';
import { CHAT_IMAGE_ATTACHMENT_MAX_COUNT } from '../../domain/chat/ChatImagePolicy';
import { parseAgentMessageRequest } from '../../domain/agent/AgentMessageRequest';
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

@Component
export struct AgentsPage {
  loadMeals: () => Promise<MealRecord[]> = async (): Promise<MealRecord[]> => [];
  saveMeal: (id: string, draft: MealDraft, images: string[], canContinue?: () => boolean) => Promise<void> = async (): Promise<void> => {};
  deleteMeal: (id: string, canContinue?: () => boolean) => Promise<void> = async (): Promise<void> => {};
  loadWeights: () => Promise<WeightRecord[]> = async (): Promise<WeightRecord[]> => [];
  saveWeight: (id: string, version: number, input: WeightSaveInput, canContinue?: () => boolean) => Promise<WeightRecord | null> =
    async (): Promise<WeightRecord | null> => null;
  deleteWeight: (id: string, canContinue?: () => boolean) => Promise<void> = async (): Promise<void> => {};
  loadReport: (type: ReportPeriodType, anchor: string, canContinue?: () => boolean) => Promise<HealthReport> =
    async (): Promise<HealthReport> => { throw new Error('健康报告服务未就绪'); };
  loadAnalysis: (date: string, canContinue?: () => boolean) => Promise<DailyNutritionAnalysis | null> =
    async (): Promise<DailyNutritionAnalysis | null> => null;
  @State private mealRecords: MealRecord[] = [];
  @State private mealLoadError: string = '';
  @State private travelRecords: TravelJourneyView[] = [];
  @State private selectedTravelIds: string[] = [];
  @State private managingTravel: boolean = false;
  @State private deletingTravel: boolean = false;
  @StorageLink(TRAVEL_PLAN_CHANGE_KEY) @Watch('reloadTravelRecords') private travelChange: number = 0;
  @Prop @Watch('onMealRevisionChanged') mealRecordsRevision: number = 0;
  @Prop weightRecordsRevision: number = 0;
  onCancelPending: () => void = (): void => {};
  @Prop overviews: AgentOverview[] = [];
  @Prop navigationBottomInset: number = 0;
  @Prop @Watch('onInitialAgentIdChanged') initialAgentId: string = '';
  @Prop @Watch('onActiveChanged') isActive: boolean = true;
  // 主页面转来的请求（首页、攻略页回到旅游助手时使用）：打开指定智能体，并把一条消息作为用户的第一句发给它。
  @Prop @Watch('onMessageRequestChanged') messageRequest: string = '';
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
  selectAttachments: (source: string, current: string[]) => Promise<string[]> =
    async (_source: string, current: string[]): Promise<string[]> => current;
  // 与子智能体对话：发本轮文本（可带图 URI），多轮历史由底座持久化。
  sendChat: (agentId: string, text: string, imageUris: string[], onText?: (text: string) => void, canContinue?: () => boolean) => Promise<string> =
    (): Promise<string> => {
      return Promise.resolve('');
    };
  @State private selectedAgentId: string = '';
  @State private detail: AgentDetail | null = null;
  @State private chatTurns: AgentChatTurn[] = [];
  @State private chatInput: string = '';
  @State private chatBusy: boolean = false;
  @State private detailVisible: boolean = false;
  @State private thinkingEnabled: boolean = false;
  @State private streamActive: boolean = false;
  @State private pendingImageUris: string[] = [];
  private pageScroller: Scroller = new Scroller();
  private chatGeneration: number = 0;
  private handledInitialAgentId: string = '';
  private handledMessageRequest: string = '';

  aboutToAppear(): void {
    if (this.isActive) this.onActiveChanged();
  }
  aboutToDisappear(): void { this.onCancelPending(); this.chatGeneration++; this.streamActive = false; }

  private onInitialAgentIdChanged(): void {
    if (this.initialAgentId.length === 0) { this.handledInitialAgentId = ''; return; }
    if (this.isActive && this.initialAgentId.length > 0) {
      this.handledInitialAgentId = this.initialAgentId;
      this.openAgent(this.initialAgentId).then((): Promise<void> => this.deliverMessageRequest());
    }
  }

  private onMessageRequestChanged(): void {
    void this.deliverMessageRequest();
  }

  /** 每个请求只处理一次；页面不在前台或正在回复时不处理，留到回到前台后再发。 */
  private async deliverMessageRequest(): Promise<void> {
    const request = parseAgentMessageRequest(this.messageRequest);
    if (request === null || this.messageRequest === this.handledMessageRequest) return;
    if (!this.isActive || this.chatBusy) return;
    this.handledMessageRequest = this.messageRequest;
    if (this.selectedAgentId !== request.agentId) await this.openAgent(request.agentId);
    await this.sendChatCardAction(request.message);
  }

  private onActiveChanged(): void {
    if (!this.isActive) {
      this.onCancelPending();
      this.mealRecords = [];
      this.chatGeneration++;
      this.chatBusy = false;
      this.streamActive = false;
      return;
    }
    if (this.initialAgentId.length > 0 && this.initialAgentId !== this.handledInitialAgentId) {
      this.handledInitialAgentId = this.initialAgentId;
      this.openAgent(this.initialAgentId).then((): Promise<void> => this.deliverMessageRequest());
    } else if (this.selectedAgentId.length > 0) {
      this.reloadVisibleHistory().then((): Promise<void> => this.deliverMessageRequest());
      if (this.selectedAgentId === 'health' && this.detailVisible) this.openDetails();
    } else {
      void this.deliverMessageRequest();
    }
  }
  private onMealRevisionChanged(): void {
    if (this.isActive && this.selectedAgentId === 'health' && this.detailVisible) this.openDetails();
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
    if (this.selectedAgentId.length > 0) this.onCancelPending();
    this.mealRecords = [];
    this.detailVisible = false;
    this.streamActive = false;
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
    this.onCancelPending();
    this.streamActive = false;
    this.chatGeneration++;
    this.selectedAgentId = '';
    this.detail = null;
    this.chatTurns = [];
    this.chatInput = '';
    this.pendingImageUris = [];
    this.chatBusy = false;
    this.mealRecords = [];
  }
  private async openDetails(): Promise<void> {
    this.detailVisible = true;
    if (this.selectedAgentId === 'travel') {
      await this.reloadTravelRecords();
      return;
    }
    if (this.selectedAgentId !== 'health') return;
    const generation = this.chatGeneration;
    this.mealLoadError = '';
    try {
      const records = await this.loadMeals();
      if (generation === this.chatGeneration && this.selectedAgentId === 'health') this.mealRecords = records;
    } catch (error) { this.mealLoadError = (error as Error).message; }
  }

  private async reloadTravelRecords(): Promise<void> {
    if (!this.detailVisible || this.selectedAgentId !== 'travel') return;
    const service = TravelPlanningBridge.current();
    const generation = this.chatGeneration;
    const records = service === null ? [] : await service.listJourneys(true);
    if (generation !== this.chatGeneration || this.selectedAgentId !== 'travel' || !this.detailVisible) return;
    this.travelRecords = records.filter((item: TravelJourneyView): boolean => item.planRevision !== undefined);
    this.selectedTravelIds = this.selectedTravelIds.filter((id: string): boolean =>
      this.travelRecords.some((item: TravelJourneyView): boolean => item.planId === id));
  }

  private toggleTravelSelection(planId: string): void {
    this.selectedTravelIds = this.selectedTravelIds.includes(planId) ?
      this.selectedTravelIds.filter((id: string): boolean => id !== planId) : this.selectedTravelIds.concat([planId]);
  }

  private confirmTravelDeletion(): void {
    const selected = this.travelRecords.filter((item: TravelJourneyView): boolean => this.selectedTravelIds.includes(item.planId));
    if (selected.length === 0 || this.deletingTravel) return;
    this.getUIContext().showAlertDialog({ title: '删除攻略', message: '删除选中的 ' + selected.length + ' 份攻略？',
      buttons: [{ value: '返回', action: (): void => {} },
        { value: '删除', action: (): void => { void this.deleteTravelSelection(selected); } }] });
  }

  private async deleteTravelSelection(selected: TravelJourneyView[]): Promise<void> {
    const service = TravelPlanningBridge.current();
    if (this.deletingTravel || service === null) return;
    this.deletingTravel = true;
    const failed: string[] = [];
    let removed = 0;
    try {
      for (const item of selected) {
        const result = await service.cancelTripPlan(item.planId, item.planRevision ?? 0, true);
        if (result.ok) removed++;
        else failed.push(item.title + '：' + result.message);
      }
      await this.reloadTravelRecords();
      this.managingTravel = failed.length > 0;
      const summary = '已删除 ' + removed + ' 份攻略';
      if (failed.length === 0) showToastSafely(summary, 2400);
      else this.getUIContext().showAlertDialog({ title: summary, message: failed.join('\n'),
        buttons: [{ value: '确定', action: (): void => {} }] });
    } finally {
      this.deletingTravel = false;
    }
  }

  private openTravelRecord(item: TravelJourneyView): void {
    if (this.managingTravel) {
      if (!this.deletingTravel) this.toggleTravelSelection(item.planId);
      return;
    }
    void this.getUIContext().getRouter().pushUrl({ url: 'pages/travel/TravelPlanPage', params: { planId: item.planId } });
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

  private async pickChatImages(source: string = 'album'): Promise<void> {
    if (this.chatBusy) {
      return;
    }
    let remaining = CHAT_IMAGE_ATTACHMENT_MAX_COUNT - this.pendingImageUris.length;
    if (remaining <= 0) {
      showToastSafely('最多支持 ' + CHAT_IMAGE_ATTACHMENT_MAX_COUNT.toString() + ' 张图片', 1600);
      return;
    }
    let generation = this.chatGeneration;
    try {
      let uris = source === 'camera' ? await this.selectAttachments('camera', this.pendingImageUris.slice()) :
        await this.selectAttachments('album', this.pendingImageUris.slice());
      if (generation !== this.chatGeneration) return;
      this.pendingImageUris = uris;
    } catch (error) {
      if (generation === this.chatGeneration) showToastSafely('添加图片失败：' + (error as Error).message, 2500);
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
    this.streamActive = false;
    try {
      const replyIndex = this.chatTurns.length;
      let reply = await this.sendChat(agentId, text.length > 0 ? text : displayText, images, (content: string): void => {
        if (generation !== this.chatGeneration || !this.isActive) return;
        const turns = this.chatTurns.slice(0, replyIndex);
        turns.push({ role: 'assistant', text: content });
        this.chatTurns = turns; this.streamActive = true;
      }, (): boolean => generation === this.chatGeneration && this.isActive && this.selectedAgentId === agentId);
      if (generation !== this.chatGeneration) return;
      hilog.info(0xD003D00, 'TravelReply', 'replyLength=%{public}d', reply.length);
      this.chatTurns = this.chatTurns.slice(0, replyIndex).concat([{ role: 'assistant', text: reply } as AgentChatTurn]);
      this.streamActive = false;
      // 聊天可能写入扩展 Agent 记忆，刷新详情投影；并以持久化会话为准回读（含归档图路径）。
      try {
        this.detail = this.loadDetail(agentId);
        let turns = await this.loadChatHistory(agentId);
        if (generation === this.chatGeneration && turns.length > 0 && turns[turns.length - 1].role === 'assistant' &&
          turns[turns.length - 1].text.trim().length > 0) this.chatTurns = turns;
      } catch (refreshError) {
        if (generation === this.chatGeneration && !(refreshError instanceof AgentOperationCancelledError)) {
          showToastSafely('回复已完成，历史或详情刷新未完成，可重新进入查看', 2500);
        }
      }
    } catch (e) {
      let err = e as Error;
      hilog.error(0xD003D00, 'DongniAgent', 'Subagent send failed: %{public}s', err.stack || err.message);
      if (!(e instanceof AgentOperationCancelledError) && generation === this.chatGeneration) {
        if (agentId === 'travel') {
          this.chatTurns = this.chatTurns.slice(0, this.streamActive ? -1 : this.chatTurns.length)
            .concat([{ role: 'assistant', text: '对话未完成，请先在旅游记录中核对行程状态。' } as AgentChatTurn]);
        }
        showToastSafely('对话失败：' + err.message, 2500);
      }
    } finally {
      if (generation === this.chatGeneration) { this.chatBusy = false; this.streamActive = false; }
    }
  }

  // 交互卡片按钮：把 action.message 作为用户消息发回子 Agent（与手动输入同一链路）。
  private async sendChatCardAction(message: string): Promise<void> {
    let text = message.trim();
    if (await TravelPlanningBridge.showTaskProgress(text, this.getUIContext())) return;
    if (text.length === 0 || this.chatBusy) return;
    this.chatInput = text;
    await this.sendChatMessage();
  }

  @Builder PageHeader() {
    if (this.selectedAgentId.length === 0) {
      AppHeader({ title: '智能体', showBackButton: false })
    } else {
      AppHeader({
        title: this.detail === null ? '智能体' : this.detail.displayName,
        showBackButton: true,
        onBackClick: (): void => { this.detailVisible = false; }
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

  @Builder DetailView(detail: AgentDetail) {
    Button('清空对话').onClick((): void => { this.clearChatHistory(); })
    Text(detail.description)
      .fontSize(13)
      .fontColor(AppTheme.text('#7B8290'))
      .width('92%')
      .margin({ top: 12 })

    if (detail.id === 'health') {
      if (this.mealLoadError.length > 0) {
        Text('读取用餐历史失败：' + this.mealLoadError).fontSize(13).fontColor(AppTheme.text('#E5484D')).width('92%')
        Button('重新读取').onClick((): void => { this.openDetails(); })
      } else {
        HealthMealPanel({ records: this.mealRecords,
          onSave: async (id: string, draft: MealDraft, imageUris: string[]): Promise<void> => {
            const generation = this.chatGeneration;
            await this.saveMeal(id, draft, imageUris, (): boolean => this.isActive && this.detailVisible && generation === this.chatGeneration);
            if (generation === this.chatGeneration) this.mealRecords = await this.loadMeals();
          },
          onDelete: async (id: string): Promise<void> => {
            const generation = this.chatGeneration;
            await this.deleteMeal(id, (): boolean => this.isActive && this.detailVisible && generation === this.chatGeneration);
            if (generation === this.chatGeneration) this.mealRecords = await this.loadMeals();
          },
          onPickImages: (): Promise<string[]> => this.pickImages(1),
          weightRecordsRevision: this.weightRecordsRevision,
          loadWeights: (): Promise<WeightRecord[]> => this.loadWeights(),
          saveWeight: (id: string, version: number, input: WeightSaveInput): Promise<WeightRecord | null> => {
            const generation = this.chatGeneration;
            return this.saveWeight(id, version, input, (): boolean => this.isActive && this.detailVisible && generation === this.chatGeneration);
          },
          deleteWeight: (id: string): Promise<void> => {
            const generation = this.chatGeneration;
            return this.deleteWeight(id, (): boolean => this.isActive && this.detailVisible && generation === this.chatGeneration);
          },
          loadReport: (type: ReportPeriodType, anchor: string): Promise<HealthReport> => {
            const generation = this.chatGeneration;
            return this.loadReport(type, anchor, (): boolean => this.isActive && this.detailVisible && generation === this.chatGeneration);
          },
          loadAnalysis: (date: string): Promise<DailyNutritionAnalysis | null> => {
            const generation = this.chatGeneration;
            return this.loadAnalysis(date, (): boolean => this.isActive && this.detailVisible && generation === this.chatGeneration);
          }
        })
      }
    } else if (detail.id === 'travel') {
      Row() {
        Text('旅游记录').fontSize(19).fontWeight(FontWeight.Bold).layoutWeight(1)
        if (this.travelRecords.length > 0) {
          Button(this.managingTravel ? '完成' : '多选').height(34).enabled(!this.deletingTravel)
            .onClick((): void => {
              this.managingTravel = !this.managingTravel;
              this.selectedTravelIds = [];
            })
        }
      }.width('92%').margin({ top: 18, bottom: 10 })
      if (this.managingTravel) {
        Row() {
          Text('已选 ' + this.selectedTravelIds.length + ' 份').fontSize(13).layoutWeight(1)
          Button(this.deletingTravel ? '删除中…' : '删除所选').height(36)
            .enabled(this.selectedTravelIds.length > 0 && !this.deletingTravel)
            .onClick((): void => { this.confirmTravelDeletion(); })
        }.width('92%').padding({ bottom: 10 })
      }
      if (this.travelRecords.length === 0) {
        Text('还没有保存的旅游攻略').fontSize(14).width('92%')
      }
      ForEach(this.travelRecords, (item: TravelJourneyView) => {
        Row({ space: 12 }) {
          if (this.managingTravel) {
            Checkbox().select(this.selectedTravelIds.includes(item.planId)).enabled(!this.deletingTravel)
              .onChange((checked: boolean): void => {
                if (checked !== this.selectedTravelIds.includes(item.planId)) this.toggleTravelSelection(item.planId);
              })
          }
          Column({ space: 6 }) {
            Text(item.title).fontSize(16).fontWeight(FontWeight.Medium)
            Text(item.dateText + ' · ' + travelJourneyStateLabel(item.state)).fontSize(13)
              .fontColor(AppTheme.text('#5B6472'))
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (!this.managingTravel) Text('查看 ›').fontSize(13).fontColor(AppTheme.text('#4F68FF'))
        }.width('92%').padding(14).margin({ bottom: 8 }).borderRadius(16)
          .backgroundColor(AppTheme.background(Color.White))
          .onClick((): void => { this.openTravelRecord(item); })
      }, (item: TravelJourneyView): string => item.id + ':' + (item.planRevision ?? 0).toString())
    } else {
      this.SectionLabel('记忆条目')
      this.MemoryList(detail.memoryEntries)
      this.SectionLabel('任务记录（审计）')
      this.AuditList(detail.audits)
    }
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
    if (this.selectedAgentId.length > 0 && !this.detailVisible) {
      ChatPage({
        standaloneAgent: true,
        conversationTitle: this.detail === null ? '智能体' : this.detail.displayName,
        conversationLabel: this.detail === null ? '助手' : this.detail.displayName,
        chatMode: 'cloud_agent',
        chatDeepThinkingEnabled: $thinkingEnabled,
        cloudUserInput: this.chatInput,
        onInputChange: (value: string): void => { this.chatInput = value; },
        messages: subAgentChatMessages(this.selectedAgentId, this.chatTurns, this.streamActive),
        activeSessionId: this.selectedAgentId,
        cloudThinking: this.chatBusy,
        navigationBottomInset: this.navigationBottomInset,
        pendingImageAttachmentUris: this.pendingImageUris,
        onPickImageAttachment: async (): Promise<void> => { await this.pickChatImages(); },
        onTakePhotoAttachment: async (): Promise<void> => { await this.pickChatImages('camera'); },
        onClearImageAttachment: (): void => { this.pendingImageUris = []; },
        onRunCloudPlanner: async (): Promise<void> => { await this.sendChatMessage(); },
        onCardAction: (message: string): void => { this.sendChatCardAction(message); },
        onBack: (): void => { this.closeAgent(); },
        onDetails: (): void => { this.openDetails(); }
      })
    } else {
    FrostedPage({
      pageBackgroundColor: '#F7FAFE',
      scrollers: [this.pageScroller],
      headerBuilder: (): void => { this.PageHeader(); },
      contentBuilder: (): void => { this.PageContent(); }
    })
    }
  }
}
