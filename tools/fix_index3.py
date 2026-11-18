# -*- coding: utf-8 -*-
# Index.ets 第三刀：删孤儿方法族 + 重写 MainTabContents/build/tabIconResource
import io, re

P = r"D:\000agent\DongniLife\entry\src\main\ets\pages\Index.ets"
t = io.open(P, encoding="utf-8").read()
lines = t.split("\n")

ORPHAN_FAMILIES = [
 # 本地聊天探针
 "clearLocalChatCompletionProbe","localChatCancellationRequestedFor","reconcileCompletedLocalChatInference",
 "scheduleLocalChatCompletionProbe","handleLocalAgentLog","approveLocalAgentResponse",
 "mobileGuiTaskConfigMissingMessage","cancelledLocalChatReply",
 # 本地模型/下载/HDC/PC
 "prepareAllCpuRuntimeConfig","blockModelFileMutationIfBusy","checkServer","modelScopeRootDir",
 "getCurrentModelFolderName","syncProfileModelConfigPath","modelDirectoryExists","modelLoadableStatus",
 "hasModelWeightFile","isModelWeightFile","modelScopeSha256Field","normalizeSha256Text","bytesToHex",
 "formatMegabytes","legacyModelId","migrateOneShotDefaultSetting","migrateSplitCloudApiKey",
 "disableModelThinkingByDefault","stringField","numberField","ensureDirectoryRecursive","parentDir",
 # HDC 家族
 "hdcServerApiUrl","normalizeHdcUrl","hdcApiUrl","addHdcCandidate","hdcDiscoveryCandidates","isAutoHdcUrl",
 "hdcHealthRetryCount","hdcHealthConnectTimeout","hdcHealthReadTimeout","manualHdcServerUrl",
 "addHdcCandidatesFromList","addHdcCandidatesFromHealth","firstNonAutoHdcUrl","firstNonAutoHealthUrl",
 "rememberHdcFallbackFromHealth","hdcTargetText","markHdcDisconnected","markHdcConnected","sleep",
 "requestHdcHealth","requestHdcHealthWithRetry","hdcHealthReady","hdcHealthMessage","hdcHealthDebugText",
 "requestManualHdcConnect","applyManualHdcSuccess","applyManualHdcFailure","ensureCloudAgentBackend",
 # 云端 GUI 任务
 "submitCurrentCloudTask","runHomeRecommendationAgentTask",
]

def method_span(name):
    sig = re.compile(r"^  (?:private |public |static |async )*(@\w+ )*" + re.escape(name) + r"\s*\(")
    start=None
    for i,l in enumerate(lines):
        if sig.match(l): start=i; break
    if start is None: return None
    depth=0; started=False
    for i in range(start, len(lines)):
        for ch in lines[i]:
            if ch=='{': depth+=1; started=True
            elif ch=='}':
                depth-=1
                if started and depth==0:
                    e=i
                    # 吞掉随后一个空行
                    if e+1<len(lines) and lines[e+1].strip()=="": e+=1
                    return (start,e)
        if started and depth==0: break
    return None

spans=[]
missing=[]
for name in ORPHAN_FAMILIES:
    s=method_span(name)
    if s is None: missing.append(name)
    else: spans.append(s)
# 从后往前删
for s,e in sorted(spans, reverse=True):
    del lines[s:e+1]
print("deleted orphan methods:", len(spans), "missing:", missing)
t="\n".join(lines)

# ---------- MainTabContents 重写 ----------
def replace_method_txt(text, name, newbody):
    ls = text.split("\n")
    sig = re.compile(r"^  (?:private |public |static |async )*(@\w+ )*" + re.escape(name) + r"\s*\(")
    start=None
    for i,l in enumerate(ls):
        if sig.match(l): start=i; break
    if start is None: raise SystemExit("method not found: "+name)
    depth=0; started=False; end=start
    for i in range(start, len(ls)):
        for ch in ls[i]:
            if ch=='{': depth+=1; started=True
            elif ch=='}':
                depth-=1
                if started and depth==0: end=i; break
        if started and depth==0: break
    ls[start:end+1]=newbody.rstrip("\n").split("\n")
    return "\n".join(ls)

MAIN_TAB = """  @Builder MainTabContents() {
    TabContent() {
      HomePage({
        onOpenMailSettings: (): void => {
          this.openSettingsFromTab(SettingsSectionId.MailAnalysis, MainTabIndex.Home);
        },
        onMailChanged: (): void => { this.reloadDataManagerViewModels(); },
        onOpenCalendarSettings: (): void => {
          this.openSettingsFromTab(SettingsSectionId.CalendarAnalysis, MainTabIndex.Home);
        },
        navigationBottomInset: this.mainTabBottomInset(),
        comfortChatStore: this.homeComfortChatStore,
        profile: this.homeProfile,
        taskSuggestions: this.homeTaskSuggestions,
        taskSuggestionsLoading: this.homeTaskSuggestionsLoading,
        taskSuggestionError: this.homeTaskSuggestionError,
        onRefreshTaskSuggestions: async (): Promise<void> => {
          await this.refreshHomeTaskSuggestions(true);
        },
        onOpenTasks: (): void => {
          this.currentTab = MainTabIndex.Summary;
        },
        comfortConcerns: this.homeComfortConcerns,
        comfortConcernsLoading: this.homeComfortConcernsLoading,
        comfortConcernError: this.homeComfortConcernError,
        onRefreshComfortConcerns: async (): Promise<void> => {
          await this.refreshHomeComfortConcerns(true);
        },
        onSendComfortMessage: async (concern: HomeComfortConcern,
          history: HomeComfortChatMessage[]): Promise<string> => {
          return await this.sendHomeComfortMessage(concern, history);
        },
        onSetRecommendationCompleted: (id: string, completed: boolean) => {
          this.setHomeRecommendationCompleted(id, completed);
        },
        avatarVersions: this.avatarVersions,
        onGenerateAvatar: async (mode: AvatarGenerationMode, sourceImage: string) => {
          await this.generateHomeAvatar(mode, sourceImage);
        },
        onSaveAvatarReferencePhoto: async (sourceImage: string): Promise<string> => {
          return await this.saveHomeAvatarReferencePhoto(sourceImage);
        }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabBarStyle(MainTabIndex.Home))
    TabContent() {
      CollectionPage({
        collectionModule: $collectionModule,
        viewModels: this.collectionViews,
        refreshing: this.dataManagerRefreshing,
        calendarSourceSyncReady: this.calendarSourceSyncReady,
        mailSourceSyncReady: this.mailSourceSyncReady,
        sourceSyncPending: this.sourceSyncPending,
        onQuickSyncCalendar: (): void => { this.syncCollectionSource('calendar'); },
        onQuickSyncMail: (): void => { this.syncCollectionSource('mail'); },
        onRefresh: () => { this.refreshDataManager(); },
        onFullCheck: () => { this.refreshDataManager(true, false, true); },
        onOpenDataCollectionSettings: () => {
          this.openSettingsFromTab(SettingsSectionId.DataCollection, MainTabIndex.Summary);
        },
        onOpenCalendarAnalysis: (): void => {
          this.openSettingsFromTab(SettingsSectionId.CalendarAnalysis, MainTabIndex.Summary);
        },
        onOpenMailAnalysis: (): void => {
          this.openSettingsFromTab(SettingsSectionId.MailAnalysis, MainTabIndex.Summary);
        }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabBarStyle(MainTabIndex.Summary))
    TabContent() {
      ChatPage({
        navigationBottomInset: this.mainTabBottomInset(),
        chatMode: $chatMode,
        cloudUserInput: $cloudUserInput,
        userInput: $userInput,
        chatDeepThinkingEnabled: $chatDeepThinkingEnabled,
        cloudOutput: this.cloudOutput,
        cloudDebugImagePath: this.cloudDebugImagePath,
        cloudThinking: this.cloudThinking,
        localOutput: '',
        localDebugImagePath: '',
        chatHistory: '',
        localThinking: this.isThinking,
        localChatCancelable: false,
        modelLoaded: false,
        sessions: this.chatSessions,
        activeSessionId: this.activeChatSessionId,
        messages: this.chatMessagesForDisplay(),
        pendingImageAttachmentUris: this.activePendingChatImageUris(),
        sessionDrawerOpen: this.chatSessionDrawerOpen,
        restoringLocalSession: this.restoringLocalSession,
        pcServerConnected: false,
        pcServerCloudEnabled: false,
        voiceStatus: this.voiceStatus,
        voicePartialTranscript: this.voicePartialTranscript,
        voiceActiveMessageId: this.voiceActiveMessageId,
        onSwitchMode: async (mode: string) => { await this.switchChatMode(mode); },
        onOpenSessionDrawer: () => { this.chatSessionDrawerOpen = true; },
        onCloseSessionDrawer: () => { this.chatSessionDrawerOpen = false; },
        onCreateSession: (mode: string) => { this.createChatSession(mode); },
        onSelectSession: async (id: string) => { await this.selectChatSession(id); },
        onDeleteSession: async (id: string) => { await this.deleteChatSession(id); },
        onRenameSession: async (id: string, title: string) => {
          return await this.renameChatSession(id, title);
        },
        onToggleSessionPinned: async (id: string) => { await this.toggleChatSessionPinned(id); },
        onToggleTaskTrace: (id: string) => { this.toggleActiveTaskTrace(id); },
        onToggleThinking: (id: string) => { this.toggleActiveThinking(id); },
        onRunCloudPlanner: async () => { await this.runCloudPlannerOnce(); },
        onCancelCloudChat: () => { this.cancelCurrentCloudChat(); },
        onCancelLocalChat: () => {},
        onSubmitCloudTask: async () => { await this.runCloudPlannerOnce(); },
        onSendLocalMessage: async () => {},
        onSubmitLocalTask: async () => {},
        onTakePhotoAttachment: async () => { await this.takeChatImageAttachment(); },
        onPickImageAttachment: async () => { await this.pickChatAlbumImageAttachment(); },
        onClearImageAttachment: () => { this.clearActivePendingChatImageUris(); },
        onClearCloudDebugImage: () => { this.clearCloudDebugImage(); },
        onClearLocalDebugImage: () => {},
        onToggleVoiceInput: async () => { await this.toggleVoiceInput(); },
        onStopVoiceInput: async () => { await this.stopVoiceInput(); },
        onPlayVoiceMessage: async (messageId: string, text: string) => {
          await this.playAssistantMessageVoice(messageId, text);
        },
        onReplayVoiceMessage: async (messageId: string, text: string) => {
          await this.replayAssistantMessageVoice(messageId, text);
        }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabBarStyle(MainTabIndex.Chat))
    TabContent() {
      SettingsCenterPage({
        calendarSourceSyncReady: this.calendarSourceSyncReady,
        mailSourceSyncReady: this.mailSourceSyncReady,
        sourceSyncPending: this.sourceSyncPending,
        onQuickSyncCalendar: (): void => { this.syncCollectionSource('calendar'); },
        onQuickSyncMail: (): void => { this.syncCollectionSource('mail'); },
        onBackRequest: (): boolean => { return this.navigateSettingsBack(); },
        onMailChanged: (): void => { this.reloadDataManagerViewModels(); },
        onSyncMail: async (): Promise<void> => { await this.syncMailReminders(); },
        calendarMemoryRefreshing: this.dataManagerRefreshing,
        onReadCalendarMemory: async (): Promise<void> => { await this.syncCalendarMemory(true); },
        onSyncCalendarMemory: async (): Promise<void> => {
          this.reloadDataManagerViewModels();
          await this.syncCalendarMemory();
        },
        autoConfirm: $autoConfirm,
        cloudAutoConfirm: $cloudAutoConfirm,
        selectedSectionId: $settingsSectionId,
        scrollTarget: $settingsScrollTarget,
        cloudOutput: $cloudOutput,
        onTestCloudPlanner: async () => { await this.testCloudPlanner(); }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabBarStyle(MainTabIndex.Mine))
  }"""
t = replace_method_txt(t, "MainTabContents", MAIN_TAB)

BUILD = """  build() {
    Stack() {
      if (this.shouldDisplayFirstLaunchOnboarding()) {
        FirstLaunchOnboarding({
          onComplete: () => {
            this.completeFirstLaunchOnboarding();
          }
        })
      } else {
        FloatingMainTabs({
          selectedIndex: $currentTab,
          floating: this.floatingMainTabsEnabled,
          pageBackgroundColor: this.currentPageBackgroundColor(),
          contentBuilder: () => { this.MainTabContents(); }
        })

        this.DataManagerProgressOverlay()
        this.SyncReminderOverlay()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.pageBackground(this.currentPageBackgroundColor()))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }"""
t = replace_method_txt(t, "build", BUILD)

# tabIconResource：去 codex/task 图标分支，task 复用 gallery 图标名
t = t.replace("""    if (icon === 'tab_codex') {
      return $r('app.media.tab_codex');
    }
    if (icon === 'tab_task') {
      return $r('app.media.tab_task');
    }
""", """    if (icon === 'tab_task') {
      return $r('app.media.tab_task');
    }
""")

io.open(P,"w",encoding="utf-8",newline="\n").write(t)
print("pass3 done. lines:", t.count("\n")+1)
