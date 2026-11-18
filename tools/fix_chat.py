# -*- coding: utf-8 -*-
# ChatPage / ChatSessionDrawer：彻底去掉本地模型模式与 PC Server
import io, re
B = r"D:\000agent\DongniLife\entry\src\main\ets"

def edit(path, subs):
    t = io.open(path, encoding="utf-8").read()
    for old, new, tag in subs:
        if old not in t: raise SystemExit(f"NOT FOUND [{tag}] in {path}: {old[:80]}")
        t = t.replace(old, new, 1)
    io.open(path, "w", encoding="utf-8", newline="\n").write(t)
    return t

# ---------------- ChatPage ----------------
P = B + r"\pages\chat\ChatPage.ets"
subs = [
# import 去 LOCAL 模式常量
("""import {
  CHAT_MODE_CLOUD_AGENT,
  CHAT_MODE_LOCAL_INFERENCE,
  chatComposerBarHeight,""",
 """import {
  CHAT_MODE_CLOUD_AGENT,
  chatComposerBarHeight,""", "imp"),
# props
("""  @Link chatMode: string;
  @Link cloudUserInput: string;
  @Link userInput: string;
  @Link chatDeepThinkingEnabled: boolean;""",
 """  @Link chatMode: string;
  @Link cloudUserInput: string;
  @Link chatDeepThinkingEnabled: boolean;""", "props1"),
("""  @Prop localOutput: string = '';
  @Prop localDebugImagePath: string = '';
  @Prop chatHistory: string = '';
  @Prop localThinking: boolean = false;
  @Prop localChatCancelable: boolean = false;
  @Prop modelLoaded: boolean = false;
  @Prop sessions: ChatSessionSummary[] = [];""",
 """  @Prop sessions: ChatSessionSummary[] = [];""", "props2"),
("""  @Prop sessionDrawerOpen: boolean = false;
  @Prop restoringLocalSession: boolean = false;
  @Prop pcServerConnected: boolean = false;
  @Prop pcServerCloudEnabled: boolean = false;
  @Prop voiceStatus: VoiceInteractionStatus = 'idle';""",
 """  @Prop sessionDrawerOpen: boolean = false;
  @Prop restoringLocalSession: boolean = false;
  @Prop voiceStatus: VoiceInteractionStatus = 'idle';""", "props3"),
# callbacks
("""  onCancelCloudChat: () => void = () => {};
  onCancelLocalChat: () => void = () => {};
  onSubmitCloudTask: () => Promise<void> = async () => {};
  onSendLocalMessage: () => Promise<void> = async () => {};
  onSubmitLocalTask: () => Promise<void> = async () => {};""",
 """  onCancelCloudChat: () => void = () => {};
  onSubmitCloudTask: () => Promise<void> = async () => {};""", "cb1"),
("""  onClearCloudDebugImage: () => void = () => {};
  onClearLocalDebugImage: () => void = () => {};
  onOpenRuntimeLogs: () => void = () => {};
  onUsePcServerCloud: () => void = () => {};""",
 """  onClearCloudDebugImage: () => void = () => {};""", "cb2"),
# isCloudMode 等
("""  private isCloudMode(): boolean {
    return this.chatMode !== CHAT_MODE_LOCAL_INFERENCE;
  }

  private activeInput(): string {
    return this.isCloudMode() ? this.cloudUserInput : this.userInput;
  }""",
 """  private activeInput(): string {
    return this.cloudUserInput;
  }""", "mode1"),
("""  private setActiveInput(value: string): void {
    if (this.isCloudMode()) {
      this.cloudUserInput = value;
      return;
    }
    this.userInput = value;
  }

  private isBusy(): boolean {
    return this.isCloudMode() ? this.cloudThinking : this.localThinking;
  }""",
 """  private setActiveInput(value: string): void {
    this.cloudUserInput = value;
  }

  private isBusy(): boolean {
    return this.cloudThinking;
  }""", "mode2"),
("""  private showConversationThinkingRow(): boolean {
    // 本地流式会先插入 assistant 占位消息，已有消息时不再额外显示底部处理中行。
    if (this.isCloudMode()) {
      return this.cloudThinking;
    }
    return this.localThinking && this.messages.length === 0;
  }

  private showPcServerCloudButton(): boolean {
    return this.isCloudMode() && this.pcServerConnected;
  }

  private primaryButtonText(): string {
    if (this.isCloudMode() && this.cloudThinking) {
      return '停止';
    }
    if (!this.isCloudMode() && this.localChatCancelable) {
      return '终止';
    }
    return this.isBusy() ? '...' : '发送';
  }

  private canCancelPrimaryInference(): boolean {
    return (this.isCloudMode() && this.cloudThinking) ||
      (!this.isCloudMode() && this.localChatCancelable);
  }""",
 """  private showConversationThinkingRow(): boolean {
    return this.cloudThinking;
  }

  private primaryButtonText(): string {
    if (this.cloudThinking) {
      return '停止';
    }
    return this.isBusy() ? '...' : '发送';
  }

  private canCancelPrimaryInference(): boolean {
    return this.cloudThinking;
  }""", "mode3"),
("""  private activeConversationText(): string {
    if (this.isCloudMode()) {
      return this.cloudThinking ? '云端智能体正在处理...' : '';
    }
    if (!this.modelLoaded) {
      return '本地模型未加载';
    }
    return this.localThinking ? '本地模型正在生成...' : '';
  }

  private compactModeLabel(mode: string): string {
    if (mode === CHAT_MODE_LOCAL_INFERENCE) {
      return '本地';
    }
    return '云端';
  }

  @Builder ModeTopTab(mode: string) {
    Text(this.compactModeLabel(mode))
      .fontSize(12)
      .fontWeight(this.chatMode === mode ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(AppTheme.text(this.chatMode === mode ? Color.White : '#5D6472'))
      .width(46)
      .height(28)
      .textAlign(TextAlign.Center)
      .backgroundColor(AppTheme.background(this.chatMode === mode ? '#111827' : '#F4F6FA'))
      .borderRadius(14)
      .onClick(async () => {
        await this.onSwitchMode(mode);
      })
  }

  @Builder ModeTopTabs() {
    Row() {
      this.ModeTopTab(CHAT_MODE_CLOUD_AGENT)
      Blank()
        .width(4)
      this.ModeTopTab(CHAT_MODE_LOCAL_INFERENCE)
    }
    .height(32)
    .padding({ left: 2, right: 2 })
    .backgroundColor(AppTheme.background('#F4F6FA'))
    .borderRadius(16)
  }
""",
 """  private activeConversationText(): string {
    return this.cloudThinking ? '助手正在处理...' : '';
  }
""", "mode4"),
# runPrimaryAction / runTaskAction
("""  private async runPrimaryAction(): Promise<void> {
    if (this.isBusy()) {
      if (this.isCloudMode()) {
        this.onCancelCloudChat();
      } else if (this.localChatCancelable) {
        this.onCancelLocalChat();
      }
      return;
    }
    if (!chatCanSendMessageWithImages(this.activeInput(), this.pendingImageAttachmentList())) {
      return;
    }
    if (!this.isBusy()) {
      this.dismissChatInput();
    }
    if (this.isCloudMode()) {
      await this.onRunCloudPlanner();
      return;
    }
    await this.onSendLocalMessage();
  }""",
 """  private async runPrimaryAction(): Promise<void> {
    if (this.isBusy()) {
      this.onCancelCloudChat();
      return;
    }
    if (!chatCanSendMessageWithImages(this.activeInput(), this.pendingImageAttachmentList())) {
      return;
    }
    this.dismissChatInput();
    await this.onRunCloudPlanner();
  }""", "run1"),
("""    if (this.activeInput().trim().length > 0 && !this.isBusy()) {
      this.dismissChatInput();
    }
    if (this.isCloudMode()) {
      await this.onSubmitCloudTask();
      return;
    }
    await this.onSubmitLocalTask();
  }""",
 """    if (this.activeInput().trim().length > 0 && !this.isBusy()) {
      this.dismissChatInput();
    }
    await this.onSubmitCloudTask();
  }""", "run2"),
# ConversationPanel modeLabel/modeMark
("""        modeLabel: chatModeLabel(this.chatMode),
        modeMark: this.isCloudMode() ? '云' : '本',""",
 """        modeLabel: chatModeLabel(this.chatMode),
        modeMark: '云',""", "conv"),
# header：去 ModeTopTabs 和 日志入口
("""        Row() {
          this.ModeTopTabs()
        }
        .margin({ left: 6 })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .layoutWeight(1)
      if (this.debugEnabled) {
        Text('日志')
          .fontSize(14)
          .fontColor(AppTheme.text('#111827'))
          .width(52)
          .height(36)
          .textAlign(TextAlign.Center)
          .onClick(() => { this.onOpenRuntimeLogs(); })
      }
    }""",
 """      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .layoutWeight(1)
    }""", "header"),
# PC Server 按钮
("""          if (this.showPcServerCloudButton()) {
            Text('PC Server')
              .fontSize(12)
              .fontColor(AppTheme.text(this.pcServerCloudEnabled ? '#FFFFFF' : '#222222'))
              .height(34)
              .padding({ left: 13, right: 13 })
              .backgroundColor(AppTheme.background(this.pcServerCloudEnabled ? '#167456' : Color.White))
              .borderRadius(17)
              .border({ width: 1, color: AppTheme.border(this.pcServerCloudEnabled ? '#167456' : '#E2E5EA') })
              .margin({ left: chatDeepThinkingToggleVisible(this.chatMode) ? 10 : 0 })
              .onClick(() => { this.onUsePcServerCloud(); })
          }
          Text('下发任务')""",
 """          Text('下发任务')""", "pcbtn"),
("""            .margin({ left: (chatDeepThinkingToggleVisible(this.chatMode) || this.showPcServerCloudButton()) ? 10 : 0 })""",
 """            .margin({ left: chatDeepThinkingToggleVisible(this.chatMode) ? 10 : 0 })""", "pcbtn2"),
]
edit(P, subs)
print("ChatPage cleaned")

# ---------------- ChatSessionDrawer ----------------
D = B + r"\pages\chat\ChatSessionDrawer.ets"
t = io.open(D, encoding="utf-8").read()
t = t.replace("""        Flex({ wrap: FlexWrap.Wrap }) {
          this.NewSessionButton(CHAT_MODE_CLOUD_AGENT)
          this.NewSessionButton(CHAT_MODE_LOCAL_INFERENCE)
        }""", """        Flex({ wrap: FlexWrap.Wrap }) {
          this.NewSessionButton(CHAT_MODE_CLOUD_AGENT)
        }""")
t = t.replace("""            this.SessionSection(CHAT_MODE_CLOUD_AGENT)
            this.SessionSection(CHAT_MODE_LOCAL_INFERENCE)""", """            this.SessionSection(CHAT_MODE_CLOUD_AGENT)""")
io.open(D, "w", encoding="utf-8", newline="\n").write(t)
print("Drawer cleaned; local refs:", len(re.findall(r"LOCAL_INFERENCE", t)))
