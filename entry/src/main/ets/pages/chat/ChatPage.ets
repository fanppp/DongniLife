import { AppTheme } from '../../utils/AppTheme';
import { APP_HEADER_CONTENT_GAP, APP_HEADER_HEIGHT } from '../../components/AppHeader';
import { FrostedPage } from '../../components/FrostedPage';
import { inputMethod } from '@kit.IMEKit';
import {
  CHAT_MODE_CLOUD_AGENT,
  chatComposerBarHeight,
  chatComposerTextAreaHeight,
  chatComposerPrimaryActionRole,
  chatComposerVoiceReleaseShouldStop,
  chatPageBackgroundColor,
  chatDeepThinkingToggleVisible,
  chatModeLabel,
  chatModePlaceholder,
  chatVoiceStatusBarVisible,
  chatVoiceStatusIsCapturing,
  chatVoiceStatusDetailText,
  chatTimeGreeting
} from './ChatPageTypes';
import {
  CHAT_IMAGE_ATTACHMENT_SOURCE_ALBUM,
  CHAT_IMAGE_ATTACHMENT_SOURCE_CAMERA,
  chatAttachmentComposerExtraHeightWithImages,
  chatAttachmentPreviewHeight,
  chatCanSendMessageWithImages,
  chatCanSubmitTaskWithImages,
  chatImageAttachmentSourceLabel,
  hasChatImageAttachments,
  normalizeChatImageAttachments
} from './ChatAttachmentPolicy';
import {
  ChatMessage,
  ChatSessionSummary,
  chatMessagesAutoScrollKey,
  chatMessagesStreamFollowKey
} from './ChatSessionTypes';
import { ChatMessageList } from './ChatMessageList';
import { ChatSessionDrawer } from './ChatSessionDrawer';
import { DigitalAvatarView } from './DigitalAvatarView';
import { digitalAvatarContainerWidth, digitalAvatarVisualStateForVoiceStatus } from './DigitalAvatarTypes';
import { VoiceInteractionStatus, voiceStatusLabel } from './VoiceInteractionTypes';
import { showToastSafely } from '../../utils/PromptSafe';
import { DEBUG_ENABLED_STORAGE_KEY } from '../../utils/DebugSettings';

@Component
export struct ChatPage {
  @Prop conversationTitle: string = 'MobiAgent';
  @Prop conversationLabel: string = '';
  @Prop standaloneAgent: boolean = false;
  onBack: () => void = (): void => {};
  onDetails: () => void = (): void => {};
  private pageScroller: Scroller = new Scroller();
  @StorageProp(DEBUG_ENABLED_STORAGE_KEY) private debugEnabled: boolean = false;
  // 桌面卡「+」：Index 切到聊天页后发信号，这里弹同一个来源菜单（复用「+」逻辑）。
  @StorageProp('desktopCardAttachRequest') @Watch('onDesktopCardAttachRequested') private desktopCardAttachRequest: string = '';
  // 桌面卡「问问懂你」：切到聊天页后聚焦输入框，用户直接打字。
  @StorageProp('desktopCardFocusRequest') @Watch('onDesktopCardFocusRequested') private desktopCardFocusRequest: string = '';
  @Prop chatMode: string = '';
  @Prop cloudUserInput: string = '';
  onInputChange: (value: string) => void = (_value: string): void => {};
  @Link chatDeepThinkingEnabled: boolean;
  @State previewImagePath: string = '';
  @State attachmentSourceMenuVisible: boolean = false;
  @Prop cloudOutput: string = '';
  @Prop navigationBottomInset: number = 0;
  @Prop cloudDebugImagePath: string = '';
  @Prop cloudThinking: boolean = false;
  @Prop sessions: ChatSessionSummary[] = [];
  @Prop activeSessionId: string = '';
  @Prop messages: ChatMessage[] = [];
  @Prop pendingImageAttachmentUris: string[] = [];
  @Prop sessionDrawerOpen: boolean = false;
  @Prop restoringLocalSession: boolean = false;
  @Prop voiceStatus: VoiceInteractionStatus = 'idle';
  @Prop voicePartialTranscript: string = '';
  @Prop voiceActiveMessageId: string = '';
  onSwitchMode: (mode: string) => Promise<void> = async () => {};
  onOpenSessionDrawer: () => void = () => {};
  onCloseSessionDrawer: () => void = () => {};
  onCreateSession: (mode: string) => void = () => {};
  onNewSession: () => void = () => {};
  onSelectSession: (id: string) => Promise<void> = async () => {};
  onDeleteSession: (id: string) => Promise<void> = async () => {};
  onRenameSession: (id: string, title: string) => Promise<boolean> = async () => false;
  onToggleSessionPinned: (id: string) => Promise<void> = async () => {};
  onToggleTaskTrace: (id: string) => void = () => {};
  onToggleThinking: (id: string) => void = () => {};
  onCardAction: (message: string, agentId: string) => void = () => {};
  onRunCloudPlanner: () => Promise<void> = async () => {};
  onCancelCloudChat: () => void = () => {};
  onSubmitCloudTask: () => Promise<void> = async () => {};
  onTakePhotoAttachment: () => Promise<void> = async () => {};
  onPickImageAttachment: () => Promise<void> = async () => {};
  onClearImageAttachment: () => void = () => {};
  onClearCloudDebugImage: () => void = () => {};
  onToggleVoiceInput: () => Promise<void> = async () => {};
  onStopVoiceInput: () => Promise<void> = async () => {};
  onPlayVoiceMessage: (messageId: string, text: string) => Promise<void> = async () => {};
  onReplayVoiceMessage: (messageId: string, text: string) => Promise<void> = async () => {};

  private activeInput(): string {
    return this.cloudUserInput;
  }

  private composerBarHeight(): number {
    return chatComposerBarHeight(this.activeInput());
  }

  private composerTextAreaHeight(): number {
    return chatComposerTextAreaHeight(this.activeInput());
  }

  private attachmentComposerExtraHeight(): number {
    return chatAttachmentComposerExtraHeightWithImages(this.composerTextAreaHeight(), this.pendingImageAttachmentList());
  }

  private attachmentPreviewHeight(): number {
    return chatAttachmentPreviewHeight(this.composerTextAreaHeight());
  }

  private bottomOverlayInset(): number {
    return this.composerBarHeight() + this.attachmentComposerExtraHeight() + this.voiceStatusExtraHeight() + 52 +
      this.navigationBottomInset;
  }

  private welcomeGreeting(): string {
    return chatTimeGreeting(new Date().getHours());
  }

  private setActiveInput(value: string): void {
    this.onInputChange(value);
  }

  private isBusy(): boolean {
    return this.cloudThinking;
  }

  private isVoiceCapturing(): boolean {
    return chatVoiceStatusIsCapturing(this.voiceStatus);
  }

  private voiceStatusVisible(): boolean {
    return chatVoiceStatusBarVisible(this.voiceStatus, this.voicePartialTranscript);
  }

  private voiceStatusExtraHeight(): number {
    return this.voiceStatusVisible() ? 34 : 0;
  }

  private voiceStatusText(): string {
    return chatVoiceStatusDetailText(this.voiceStatus, this.voicePartialTranscript);
  }

  private showConversationThinkingRow(): boolean {
    return this.cloudThinking;
  }

  private primaryButtonText(): string {
    if (this.standaloneAgent && this.cloudThinking) return '处理中';
    if (this.cloudThinking) {
      return '停止';
    }
    return this.isBusy() ? '...' : '发送';
  }

  private canCancelPrimaryInference(): boolean {
    return this.cloudThinking && !this.standaloneAgent;
  }

  private primaryActionRole(): string {
    return chatComposerPrimaryActionRole(this.isBusy(), this.isVoiceCapturing());
  }

  private primaryButtonBackgroundColor(): string {
    if (this.primaryActionRole() === 'voice_capture') {
      return '#5968FF';
    }
    if (this.canCancelPrimaryInference()) {
      return '#D14343';
    }
    return this.isBusy() ? '#AEB7C8' : '#111827';
  }

  private startPrimaryButtonVoiceInput(): void {
    if (this.isBusy() || this.standaloneAgent) {
      return;
    }
    this.onToggleVoiceInput().catch((e: Error) => {
      let err = e as Error;
      showToastSafely(err.message, 1600);
    });
  }

  private stopPrimaryButtonVoiceInput(): void {
    if (!chatComposerVoiceReleaseShouldStop(this.voiceStatus)) {
      return;
    }
    this.onStopVoiceInput().catch((e: Error) => {
      let err = e as Error;
      showToastSafely(err.message, 1600);
    });
  }

  private toggleDeepThinking(): void {
    // Think 开关只影响下一次默认云端模型聊天请求；处理中保持当前请求参数不变。
    if (this.isBusy()) {
      return;
    }
    this.chatDeepThinkingEnabled = !this.chatDeepThinkingEnabled;
  }

  private hasConversationContent(): boolean {
    return this.messages.length > 0 || this.isBusy();
  }

  private hasPendingImageAttachment(): boolean {
    return hasChatImageAttachments(this.pendingImageAttachmentList());
  }

  private pendingImageAttachmentList(): string[] {
    return normalizeChatImageAttachments(this.pendingImageAttachmentUris);
  }

  private pendingImageAttachmentCount(): number {
    return this.pendingImageAttachmentList().length;
  }

  private openDebugImagePreview(path: string): void {
    if (path.length > 0) {
      this.previewImagePath = path;
    }
  }

  private closeDebugImagePreview(): void {
    this.previewImagePath = '';
  }

  private onDesktopCardFocusRequested(): void { this.focusComposerIfRequested(); }

  /** 桌面卡「问问懂你」聚焦输入框。热启动由 @Watch 触发；冷启动时信号早于本页挂载、@Watch 不触发，
   *  所以 TextArea.onAppear 也调一次。清标记后再聚焦，避免重复。 */
  private focusComposerIfRequested(): void {
    const pending = AppStorage.get<string>('desktopCardFocusRequest') ?? '';
    if (pending.length === 0) return;
    AppStorage.setOrCreate('desktopCardFocusRequest', '');
    setTimeout((): void => {
      try { this.getUIContext().getFocusController().requestFocus('chatComposer'); } catch (_) { /* 未挂载时忽略 */ }
    }, 160);
  }

  private onDesktopCardAttachRequested(): void {
    if (this.desktopCardAttachRequest.length === 0) return;
    AppStorage.setOrCreate('desktopCardAttachRequest', '');
    this.openAttachmentSourceMenu();
  }

  private openAttachmentSourceMenu(): void {
    this.dismissChatInput();
    this.attachmentSourceMenuVisible = true;
  }

  private closeAttachmentSourceMenu(): void {
    this.attachmentSourceMenuVisible = false;
  }

  // 来源菜单只负责分发用户选择，真正的相机/相册调用仍在页面宿主中完成，避免 UI 组件持有系统能力细节。
  private async selectImageAttachmentSource(source: string): Promise<void> {
    this.closeAttachmentSourceMenu();
    if (source === CHAT_IMAGE_ATTACHMENT_SOURCE_CAMERA) {
      await this.onTakePhotoAttachment();
      return;
    }
    if (source === CHAT_IMAGE_ATTACHMENT_SOURCE_ALBUM) {
      await this.onPickImageAttachment();
    }
  }

  private activeConversationText(): string {
    return this.cloudThinking ? '助手正在处理...' : '';
  }

  @Builder WelcomeActionIcon(kind: string) {
    // 欢迎态功能卡使用 ASCII 命名资源，避免在 ArkTS 中直接引用中文资源名。
    Stack({ alignContent: Alignment.Center }) {
      if (kind === 'image') {
        Image($r('app.media.chat_card_image'))
          .width(22)
          .height(22)
          .objectFit(ImageFit.Contain)
      } else if (kind === 'flow') {
        Image($r('app.media.chat_card_flow'))
          .width(22)
          .height(22)
          .objectFit(ImageFit.Contain)
      } else {
        Image($r('app.media.chat_card_search'))
          .width(22)
          .height(22)
          .objectFit(ImageFit.Contain)
      }
    }
    .width(38)
    .height(38)
    .backgroundColor(AppTheme.background('#F2F5FF'))
    .borderRadius(14)
  }

  @Builder WelcomeActionCard(kind: string, title: string, desc: string, task: string) {
    Row() {
      this.WelcomeActionIcon(kind)
      Column() {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text('#111827'))
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(desc)
          .fontSize(11)
          .fontColor(AppTheme.text('#7B8392'))
          .width('100%')
          .margin({ top: 2 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })
    }
    .width('100%')
    .height(58)
    .padding({ left: 14, right: 14 })
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(16)
    .shadow({ radius: 8, color: AppTheme.shadow('#10000000'), offsetX: 0, offsetY: 3 })
    .margin({ bottom: 8 })
    .onClick(() => {
      this.setActiveInput(task);
    })
  }

  @Builder WelcomeAvatarHero() {
    Row() {
      DigitalAvatarView({
        useAssistantMascot: true,
        visualState: digitalAvatarVisualStateForVoiceStatus(this.voiceStatus),
        avatarSize: 'hero',
        debugSource: 'welcome-hero mode=' + this.chatMode
      })
      .margin({ left: 8 })
      Blank()
        .layoutWeight(1)
    }
    .width('100%')
    .height(digitalAvatarContainerWidth('hero', true) + 8)
    .alignItems(VerticalAlign.Bottom)
    .margin({ top: 0 })
  }

  @Builder EmptyWelcome() {
    Scroll(this.pageScroller) {
      Column() {
        this.WelcomeAvatarHero()

        Text(this.welcomeGreeting())
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text('#111827'))
          .width('100%')
          .margin({ top: 8 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text('我可以帮你整理信息、执行任务')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.text('#6F7787'))
          .width('100%')
          .margin({ top: 8 })
          .maxLines(2)
          .lineHeight(22)

        Column() {
          this.WelcomeActionCard('flow', '总结上周做过的事', '回顾上周的记录与进展', '帮我总结一下上周我做了哪些事情。')
          this.WelcomeActionCard('search', '淘宝搜索华为 Mate 80 Pro', '在淘宝查找这款手机', '淘宝上搜索华为Mate 80 Pro手机')
          this.WelcomeActionCard('image', '手机碰一碰，找到同频爱好', '发现共同兴趣与话题', '手机碰一碰，找到同频爱好')
        }
        .width('100%')
        .margin({ top: 14 })

        Blank()
          .height(this.bottomOverlayInset())
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ top: APP_HEADER_CONTENT_GAP })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .clip(false)
  }

  @Builder ConversationPanel() {
    if (this.messages.length > 0) {
      ChatMessageList({
        messageScroller: this.pageScroller,
        topOverlayInset: APP_HEADER_CONTENT_GAP,
        messages: this.messages,
        thinking: this.showConversationThinkingRow(),
        autoScrollKey: chatMessagesAutoScrollKey(this.activeSessionId, this.messages, this.showConversationThinkingRow()),
        streamFollowKey: chatMessagesStreamFollowKey(this.activeSessionId, this.messages, this.showConversationThinkingRow()),
        modeLabel: this.conversationLabel || chatModeLabel(this.chatMode),
        modeMark: '云',
        bottomOverlayInset: this.bottomOverlayInset(),
        onToggleTaskTrace: (id: string) => { this.onToggleTaskTrace(id); },
        onToggleThinking: (id: string) => { this.onToggleThinking(id); },
        onCardAction: (message: string, agentId: string) => { this.onCardAction(message, agentId); },
        onPreviewDebugImage: (path: string) => { this.openDebugImagePreview(path); },
        onPlayVoiceMessage: async (id: string, text: string) => { await this.onPlayVoiceMessage(id, text); },
        onReplayVoiceMessage: async (id: string, text: string) => { await this.onReplayVoiceMessage(id, text); },
        voiceActiveMessageId: this.voiceActiveMessageId,
        voiceStatus: this.voiceStatus,
        onScrollContent: (_yOffset: number) => {}
      })
    } else {
      Scroll(this.pageScroller) {
        Column() {
          Row() {
            DigitalAvatarView({
              useAssistantMascot: true,
              visualState: digitalAvatarVisualStateForVoiceStatus(this.voiceStatus),
              avatarSize: 'message',
              debugSource: 'empty-conversation mode=' + this.chatMode
            })
            Column() {
              Text(this.conversationLabel || chatModeLabel(this.chatMode))
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(AppTheme.text('#111827'))
              Text(this.activeConversationText())
                .fontSize(15)
                .fontColor(AppTheme.text('#1F2937'))
                .lineHeight(22)
                .width('100%')
                .margin({ top: 8 })
            }
            .layoutWeight(1)
            .padding({ left: 14, right: 14, top: 14, bottom: 14 })
            .backgroundColor(AppTheme.background('#F8FAFD'))
            .borderRadius(18)
            .border({ width: 1, color: AppTheme.border('#E8ECF3') })
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .margin({ top: 28 })

          if (this.isBusy()) {
            Text('处理中...')
              .fontSize(13)
              .fontColor(AppTheme.text('#6B7280'))
              .margin({ left: 56, top: 12 })
          }

          Blank()
            .height(this.bottomOverlayInset())
        }
        .width('100%')
        .padding({ top: APP_HEADER_CONTENT_GAP })
      }
      .layoutWeight(1)
      .width('100%')
      .clip(false)
    }
  }

  private async runPrimaryAction(): Promise<void> {
    if (this.isBusy()) {
      if (!this.standaloneAgent) this.onCancelCloudChat();
      return;
    }
    if (!chatCanSendMessageWithImages(this.activeInput(), this.pendingImageAttachmentList())) {
      return;
    }
    this.dismissChatInput();
    await this.onRunCloudPlanner();
  }

  private async runTaskAction(): Promise<void> {
    if (!chatCanSubmitTaskWithImages(this.pendingImageAttachmentList())) {
      showToastSafely('图片附件仅支持普通聊天发送，请先发送或清除附件', 1800);
      return;
    }
    if (this.activeInput().trim().length > 0 && !this.isBusy()) {
      this.dismissChatInput();
    }
    await this.onSubmitCloudTask();
  }

  private dismissChatInput(): void {
    try {
      inputMethod.getController().stopInputSession().catch(() => {});
    } catch (e) {
    }

    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (e) {
    }
  }

  @Builder PendingImageAttachmentPreview() {
    if (this.hasPendingImageAttachment()) {
      Row() {
        Scroll() {
          Row() {
            ForEach(this.pendingImageAttachmentList(), (uri: string, index?: number) => {
              Image(uri)
                .width(this.attachmentPreviewHeight() * 0.78)
                .height(this.attachmentPreviewHeight() * 0.86)
                .objectFit(ImageFit.Cover)
                .borderRadius(9)
                .backgroundColor(AppTheme.background('#F3F4F6'))
                .margin({ right: 6 })
            }, (uri: string, index?: number) => uri + ':' + String(index === undefined ? 0 : index))
          }
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .height(this.attachmentPreviewHeight())
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        Column() {
          Text('图片附件 x' + String(this.pendingImageAttachmentCount()))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppTheme.text('#111827'))
            .maxLines(1)
          Text('将随下一条消息发送')
            .fontSize(10)
            .fontColor(AppTheme.text('#7B8392'))
            .margin({ top: 2 })
            .maxLines(1)
        }
        .margin({ left: 10 })
        .alignItems(HorizontalAlign.Start)
        Text('×')
          .fontSize(18)
          .fontColor(AppTheme.text('#6B7280'))
          .width(this.attachmentPreviewHeight() * 0.72)
          .height(this.attachmentPreviewHeight() * 0.72)
          .textAlign(TextAlign.Center)
          .backgroundColor(AppTheme.background('#F3F4F6'))
          .borderRadius(this.attachmentPreviewHeight() * 0.36)
          .onClick(() => {
            this.onClearImageAttachment();
          })
      }
      .width('100%')
      .height(this.attachmentPreviewHeight())
      .alignItems(VerticalAlign.Center)
      .padding({ left: 8, right: 8 })
      .margin({ left: 22, right: 22, bottom: Math.round(this.composerTextAreaHeight() * 0.18) })
      .backgroundColor(AppTheme.background(Color.White))
      .borderRadius(18)
      .shadow({ radius: 10, color: AppTheme.shadow('#12000000'), offsetX: 0, offsetY: 3 })
    }
  }

  @Builder AttachmentSourceAction(source: string) {
    Column() {
      Text(chatImageAttachmentSourceLabel(source))
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.text('#111827'))
        .maxLines(1)
      Text(source === CHAT_IMAGE_ATTACHMENT_SOURCE_CAMERA ? '调用相机' : '选择图片')
        .fontSize(11)
        .fontColor(AppTheme.text('#7B8392'))
        .margin({ top: 4 })
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(64)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(AppTheme.background('#F8FAFD'))
    .borderRadius(18)
    .border({ width: 1, color: AppTheme.border('#E8ECF3') })
    .onClick(async () => {
      await this.selectImageAttachmentSource(source);
    })
  }

  @Builder AttachmentSourceMenuOverlay() {
    if (this.attachmentSourceMenuVisible) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column() {
        }
          .width('100%')
          .height('100%')
          .backgroundColor(AppTheme.background('#33000000'))
          .onClick(() => {
            this.closeAttachmentSourceMenu();
          })

        Column() {
          Row() {
            Text('添加附件')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.text('#111827'))
            Blank()
              .layoutWeight(1)
            Text('取消')
              .fontSize(14)
              .fontColor(AppTheme.text('#6B7280'))
              .height(32)
              .padding({ left: 12, right: 12 })
              .onClick(() => {
                this.closeAttachmentSourceMenu();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row() {
            this.AttachmentSourceAction(CHAT_IMAGE_ATTACHMENT_SOURCE_CAMERA)
            Blank().width(12)
            this.AttachmentSourceAction(CHAT_IMAGE_ATTACHMENT_SOURCE_ALBUM)
          }
          .width('100%')
          .margin({ top: 12 })
        }
        .width('100%')
        .padding({
          left: 20,
          right: 20,
          top: 16,
          bottom: Math.max(22, Math.round((this.bottomOverlayInset() - this.navigationBottomInset) * 0.18)) +
            this.navigationBottomInset
        })
        .backgroundColor(AppTheme.background(Color.White))
        .borderRadius(24)
      }
      .width('100%')
      .height('100%')
      .zIndex(70)
    }
  }

  @Builder VoiceStatusBar() {
    if (this.voiceStatusVisible()) {
      Row() {
        Text(voiceStatusLabel(this.voiceStatus))
          .fontSize(11)
          .fontColor(AppTheme.text('#5968FF'))
          .maxLines(1)
        if (this.voiceStatusText().length > 0) {
          Text(this.voiceStatusText())
            .fontSize(12)
            .fontColor(AppTheme.text('#4B5563'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ left: 8 })
        } else {
          Blank()
            .layoutWeight(1)
        }
      }
      .width('100%')
      .height(26)
      .padding({ left: 24, right: 24 })
      .margin({ bottom: 6 })
    }
  }

  @Builder ImagePreviewOverlay() {
    if (this.previewImagePath.length > 0) {
      Stack({ alignContent: Alignment.Center }) {
        Column() {
          Row() {
            Blank()
              .layoutWeight(1)
            Text('关闭')
              .fontSize(14)
              .fontColor(AppTheme.text(Color.White))
              .height(36)
              .padding({ left: 16, right: 16 })
              .backgroundColor(AppTheme.filledBackground('#33000000'))
              .borderRadius(18)
              .onClick(() => {
                this.closeDebugImagePreview();
              })
          }
          .width('100%')
          .padding({ left: 20, right: 20, top: 28 })

          Image(this.previewImagePath)
            .width('92%')
            .height('78%')
            .objectFit(ImageFit.Contain)
            .borderRadius(18)
            .margin({ top: 24 })
            .backgroundColor(AppTheme.background(Color.Black))

          Text('图片预览')
            .fontSize(13)
            .fontColor(AppTheme.text('#E5E7EB'))
            .margin({ top: 12 })
            .maxLines(1)
        }
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.background('#D9000000'))
      .zIndex(90)
    }
  }

  @Builder PageHeader() {
    Row() {
      Text(this.standaloneAgent ? '‹' : '☰')
        .fontSize(28)
        .fontColor(AppTheme.text('#111827'))
        .width(44)
        .height(40)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          if (this.standaloneAgent) this.onBack();
          else this.onOpenSessionDrawer();
        })
      Row() {
        Text(this.conversationTitle)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text('#111827'))
          .lineHeight(28)
          .maxLines(1)
          .layoutWeight(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .layoutWeight(1)
      if (this.standaloneAgent) {
        Text('详情').fontSize(14).fontColor(AppTheme.text('#5B6472'))
          .padding(10).onClick((): void => this.onDetails())
      } else {
        Text('＋新会话').fontSize(14).fontColor(AppTheme.text('#5968FF'))
          .padding(10).onClick((): void => this.onNewSession())
      }
    }
    .width('100%')
    .height(APP_HEADER_HEIGHT)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 18, right: 18, top: 8, bottom: 8 })
  }

  @Builder PageContent() {
    Column() {
      Column() {
        if (this.hasConversationContent()) {
          this.ConversationPanel()
        } else {
          this.EmptyWelcome()
        }
      }
      .width('100%')
      .padding({ left: 28, right: 28 })
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.background(chatPageBackgroundColor(this.hasConversationContent())))
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      FrostedPage({
        pageBackgroundColor: chatPageBackgroundColor(this.hasConversationContent()),
        scrollers: [this.pageScroller],
        headerBuilder: (): void => { this.PageHeader(); },
        contentBuilder: (): void => { this.PageContent(); }
      })

      Column() {
        this.PendingImageAttachmentPreview()

        if (!this.standaloneAgent) {
        Row() {
          if (chatDeepThinkingToggleVisible(this.chatMode)) {
            Text(this.chatDeepThinkingEnabled ? '深度思考 开' : '深度思考 关')
              .fontSize(12)
              .fontColor(AppTheme.text(this.chatDeepThinkingEnabled ? '#FFFFFF' : '#222222'))
              .height(34)
              .padding({ left: 13, right: 13 })
              .backgroundColor(AppTheme.background(this.chatDeepThinkingEnabled ? '#111827' : Color.White))
              .borderRadius(17)
              .border({ width: 1, color: AppTheme.border(this.chatDeepThinkingEnabled ? '#111827' : '#E2E5EA') })
              .opacity(this.isBusy() ? 0.6 : 1)
              .onClick(() => { this.toggleDeepThinking(); })
          }
          Text('下发任务')
            .fontSize(12)
            .fontColor(AppTheme.text('#222222'))
            .height(34)
            .padding({ left: 13, right: 13 })
            .backgroundColor(AppTheme.background(Color.White))
            .borderRadius(17)
            .border({ width: 1, color: AppTheme.border('#E2E5EA') })
            .margin({ left: chatDeepThinkingToggleVisible(this.chatMode) ? 10 : 0 })
            .onClick(async () => { await this.runTaskAction(); })
        }
        .width('100%')
        .padding({ left: 24, right: 24 })
        .margin({ bottom: 8 })
        }

        this.VoiceStatusBar()

        Row() {
          Text('+')
            .fontSize(30)
            .fontColor(AppTheme.text('#111827'))
            .width(40)
            .height(40)
            .textAlign(TextAlign.Center)
            .backgroundColor(AppTheme.background(Color.White))
            .borderRadius(20)
            .shadow({ radius: 6, color: AppTheme.shadow('#12000000'), offsetX: 0, offsetY: 2 })
            .onClick(() => { this.openAttachmentSourceMenu(); })
          TextArea({ placeholder: chatModePlaceholder(this.chatMode), text: this.activeInput() })
            .key('chatComposer')
            .onAppear((): void => { this.focusComposerIfRequested(); })
            .placeholderColor($r('app.color.ui_text_placeholder'))
            .caretColor($r('app.color.ui_accent_blue'))
            .layoutWeight(1)
            .height(this.composerTextAreaHeight())
            .barState(BarState.Auto)
            .fontSize(15)
            .lineHeight(20)
            .fontColor(AppTheme.text('#4B5563'))
            .backgroundColor(AppTheme.background('#00FFFFFF'))
            .padding({ left: 14, right: 12, top: 8, bottom: 8 })
            .margin({ left: 8 })
            .onChange((value: string) => { this.setActiveInput(value); })
          Button() {
            Row() {
              if (this.primaryActionRole() === 'voice_capture') {
                Image($r('app.media.voice_microphone_light'))
                  .width(20)
                  .height(20)
              } else if (this.primaryActionRole() === 'busy') {
                Text(this.primaryButtonText())
                  .fontSize(14)
                  .fontColor(AppTheme.text(Color.White))
                  .fontWeight(FontWeight.Bold)
              } else {
                if (!this.standaloneAgent) {
                Image($r('app.media.voice_microphone_light'))
                  .width(15)
                  .height(15)
                  .margin({ right: 5 })
                }
                Text(this.primaryButtonText())
                  .fontSize(14)
                  .fontColor(AppTheme.text(Color.White))
                  .fontWeight(FontWeight.Bold)
              }
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
          }
            .width(82)
            .height(40)
            .backgroundColor(AppTheme.background(this.primaryButtonBackgroundColor()))
            .borderRadius(20)
            .gesture(
              GestureGroup(GestureMode.Exclusive,
                LongPressGesture({ duration: 450, repeat: false })
                  .onAction(() => { this.startPrimaryButtonVoiceInput(); })
                  .onActionEnd(() => { this.stopPrimaryButtonVoiceInput(); }),
                TapGesture()
                  .onAction(() => {
                    this.runPrimaryAction().catch((e: Error) => {
                      let err = e as Error;
                      showToastSafely(err.message, 1600);
                    });
                  })
              )
                .onCancel(() => { this.stopPrimaryButtonVoiceInput(); })
            )
        }
        .width('100%')
        .height(this.composerBarHeight())
        .alignItems(VerticalAlign.Center)
        .padding({ left: 12, right: 12 })
        .backgroundColor(AppTheme.background(Color.White))
        .borderRadius(26)
        .shadow({ radius: 14, color: AppTheme.shadow('#20000000'), offsetX: 0, offsetY: 5 })
        .margin({ left: 20, right: 20, bottom: 10 })
      }
      .width('100%')
      .padding({ bottom: this.navigationBottomInset })

      this.AttachmentSourceMenuOverlay()

      if (this.sessionDrawerOpen) {
        Row() {
          ChatSessionDrawer({
            sessions: this.sessions,
            activeSessionId: this.activeSessionId,
            restoringLocalSession: this.restoringLocalSession,
            onClose: () => { this.onCloseSessionDrawer(); },
            onCreateSession: (mode: string) => { this.onCreateSession(mode); },
            onSelectSession: async (id: string) => { await this.onSelectSession(id); },
            onDeleteSession: async (id: string) => { await this.onDeleteSession(id); },
            onRenameSession: async (id: string, title: string) => {
              return await this.onRenameSession(id, title);
            },
            onToggleSessionPinned: async (id: string) => { await this.onToggleSessionPinned(id); }
          })
          Blank()
            .layoutWeight(1)
            .height('100%')
            .backgroundColor(AppTheme.background('#66000000'))
            .onClick(() => {
              this.onCloseSessionDrawer();
            })
        }
        .width('100%')
        .height('100%')
        .alignItems(VerticalAlign.Top)
        .padding({ bottom: this.navigationBottomInset })
      }

      this.ImagePreviewOverlay()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.background(chatPageBackgroundColor(this.hasConversationContent())))
  }
}
