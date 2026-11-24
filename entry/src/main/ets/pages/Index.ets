import { AppTheme } from '../utils/AppTheme';
import { PageBootstrapPort } from '../ports/home/PageBootstrapPort';
import { SYNC_REMINDER_SUPPRESSED_KEY, SYNC_REMINDER_FIRST_OPENED_AT_KEY } from '../ports/platform/MainPageStorageKeys';
import { ModelStreamActivity } from '../domain/data/ModelStreamActivity';
import { ModelStreamActivityPanel } from '../components/ModelStreamActivityPanel';
import { SyncCancelledError } from '../domain/data/SyncCancelledError';
import { StartupSyncProgress,
  STARTUP_SOURCE_SYNC_ENABLED_KEY } from '../ports/data/StartupSyncPort';
import { SourceReadinessSnapshot } from '../ports/data/SourceReadinessPort';
import { showCalendarConsentDialog } from '../components/CalendarConsentDialog';
import { COLLECTION_REMINDER_REQUEST_KEY, CollectionReminderPort } from '../ports/data/CollectionReminderPort';
import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { CloudLogViewModel } from '../services/chat/CloudLogViewModel';
import { chatSnapshotImageFromLog } from '../services/chat/ChatRunProjection';
import { ImageEncodingPort } from '../ports/platform/ImageEncodingPort';
import { CollectionPage } from './collection/CollectionPage';
import { ChatPage } from './chat/ChatPage';
import { VoiceHostPort } from '../ports/voice/VoiceHostPort';
import { MainVoiceViewModel } from '../services/voice/MainVoiceViewModel';
import {
  CHAT_MODE_CLOUD_AGENT,
  chatInputAfterAcceptedSend
} from './chat/ChatPageTypes';
import {
  ChatMessage,
  ChatSessionRecord,
  ChatSessionSummary
} from './chat/ChatSessionTypes';
import { ChatDisplayViewModel } from '../services/chat/ChatMessageProjection';
import { HomeStartupCallbacks, HomeStartupViewModel } from '../services/home/HomeStartupViewModel';
import { MainPageViewModel } from '../services/home/MainPageViewModel';
import { MainPageLifecycleSnapshot } from '../services/home/MainPageLifecycleViewModel';
import { PageResourcePort } from '../ports/home/PageResourcePort';
import { MainSettingsNavigationViewModel, SettingsSelectionSnapshot } from '../services/settings/MainSettingsNavigationViewModel';
import { ChatVoiceMetadata } from './chat/VoiceInteractionTypes';
import { VoiceViewSnapshot } from '../ports/voice/MainVoicePort';
import {
  ChatStreamDisplaySnapshot
} from './chat/ChatStreamDisplayPacer';
import {
  ChatContextBudgetSettings
} from './chat/ChatContextBudget';
import { ChatSessionViewState } from '../domain/chat/ChatSessionViewState';
import { chatSessionMutationIsBusy } from '../domain/chat/ChatSessionMutationPolicy';
import { HomePage } from './home/HomePage';
import {
  HomeTaskSuggestion
} from './home/HomeTaskSuggestion';
import {
  HomeComfortChatMessage,
  HomeComfortConcern,
  HomeComfortReadError,
} from './home/HomeEmotionalSupport';
import { HomeComfortChatStore } from './home/HomeComfortChatStore';
import { mainTabBackgroundColor, mainTabIcon, mainTabLabel, MainTabIndex } from './main/MainTabConfig';
import { FLOATING_MAIN_TABS_INSET, FloatingMainTabs, supportsFloatingMainTabs } from './main/FloatingMainTabs';
import { PageWindowViewModel } from '../services/home/PageWindowViewModel';
import { FirstLaunchOnboarding } from './onboarding/FirstLaunchOnboarding';
import {
  FIRST_LAUNCH_ONBOARDING_STORAGE_KEY,
  FIRST_LAUNCH_ONBOARDING_VERSION,
  shouldShowFirstLaunchOnboarding
} from './onboarding/OnboardingTypes';
import { SettingsCenterPage } from './settings/SettingsCenterPage';
import {
  SETTINGS_SECTION_NONE, SettingsSectionId, SettingsScrollTarget
} from './settings/SettingsCenterTypes';
import { AiAccessPort, AI_LOGIN_REQUIRED_MESSAGE, HUAWEI_ACCOUNT_SESSION_KEY } from '../ports/platform/AiAccessPort';
import { createEmptyCollectionViewModels } from '../domain/collection/CollectionInitialState';
import { createEmptyHomeProfileViewModel } from '../domain/home/HomeInitialState';
import { HomeDataProjection } from '../ports/data/HomeDataQueryPort';
import { DataManagerModelConfig, DataManagerProgress } from '../domain/data/SyncTypes';
import { HomeDomainViewModel } from '../domain/home/HomeModels';
import { MainAgentViewModel } from '../services/agent/MainAgentViewModel';
import { HomeComfortChatResult } from '../usecases/home/HomeComfortChatUseCase';
import { PlannerTestViewModel } from '../services/chat/PlannerTestViewModel';
import { MainChatViewModel } from '../services/chat/MainChatViewModel';
import { MainAvatarViewModel } from '../services/avatar/MainAvatarViewModel';
import { ChatAttachmentAddResult, ChatAttachmentViewModel } from '../services/chat/ChatAttachmentViewModel';
import { ChatRunStatePort } from '../ports/chat/ChatRunStatePort';
import { ChatStreamPersistencePort } from '../ports/chat/ChatStreamPersistencePort';
import { MainDataLifecyclePort } from '../ports/data/MainDataLifecyclePort';
import { SourceSyncPort } from '../ports/data/SourceSyncPort';
import { DataSyncOperationKind } from '../ports/data/DataSyncCommandPort';
import { DataSyncProgressSnapshot } from '../ports/data/DataSyncProgressPort';
import { DataSyncLifecycleCallbacks } from '../ports/data/DataSyncLifecyclePort';
import { AvatarForegroundViewModel } from '../services/avatar/AvatarForegroundViewModel';
import { HomeAiSnapshot, HomeComfortRefreshResult, HomeComfortRefreshState, MainHomeViewModel } from '../services/home/MainHomeViewModel';
import { MainChatBundle, MainCompositionRoot, MainDataBundle, MainModelBundle, MainPageBundle, MainPageDependencies } from '../composition/MainCompositionRoot';
import { SyncProgressTimer } from '../services/data/SyncProgressTimer';
import { DataSyncViewSnapshot, MainDataSyncViewModel, SyncProgressUpdate } from '../services/home/MainDataSyncViewModel';
import { StartupSyncSettingViewModel } from '../services/data/StartupSyncSettingViewModel';
import { SyncReminderViewModel, SyncReminderViewSnapshot } from '../services/data/SyncReminderViewModel';
import { ProfileShareSnapshotInput } from '../ports/share/ProfileShareSnapshotPort';
import { ProfileShareReceiveActions, ProfileShareViewModel } from '../services/share/ProfileShareViewModel';
import { ShareImageNavigationPort, PENDING_SHARE_IMAGE_REQUEST_KEY,
  SHARE_MEMORY_SAVE_REQUEST_KEY } from '../ports/share/ShareImageNavigationPort';
import { AGENT_ROUTE_REQUEST_KEY } from '../ports/agent/AgentRoutePort';
import { AgentRouteViewModel } from '../services/agent/AgentRouteViewModel';
import {
  AgentChatTurn,
  AgentDetail,
  AgentOverview
} from '../services/agent/AgentTypes';
import { AgentsPage } from './agents/AgentsPage';
import { MainRecommendationViewModel } from '../services/recommend/MainRecommendationViewModel';
import { RecPoolItem } from '../recommend/RecTypes';
import { DEFAULT_GALLERY_AMAP_WEB_KEY } from '../utils/gallery/GallerySettingsDefaults';
import {
  AvatarGenerationMode,
  AvatarHomeViewModel,
  AvatarProviderConfig,
  AvatarVersionViewModel,
  avatarErrorMessage
} from '../domain/avatar/AvatarTypes';
import { dataManagerError, dataManagerInfo, dataManagerWarn } from '../datamanager/DataManagerLog';
import { AppLogger, appLogOperation } from '../utils/AppLogger';
import { DEBUG_ENABLED_STORAGE_KEY, DebugSettings } from '../utils/DebugSettings';
import { MainSettingsPort } from '../ports/data/MainSettingsPort';
import { showToastSafely } from '../utils/PromptSafe';
import { configuredEndpointSecretOrDefault } from '../config/DefaultEndpointConfig';
import {
  ensureAiGeneratedTextNotice
} from '../utils/AiGeneratedContent';
import { ProfileShareEnvelope } from '../domain/share/ProfileShareTypes';
import { ProfileKnockSharePort, ProfileShareReceivedEvent } from '../ports/share/ProfileKnockSharePort';

MainCompositionRoot.initializeMainSettingsStorage();

@Entry
@Component
struct Index {
  @StorageProp(AGENT_ROUTE_REQUEST_KEY) @Watch('onAgentRouteRequestChanged')
  private agentRouteRequest: string = '';
  @State autoConfirm: boolean = true;
  @StorageLink(FIRST_LAUNCH_ONBOARDING_STORAGE_KEY) firstLaunchOnboardingVersion: string = '';
  @StorageLink(SYNC_REMINDER_SUPPRESSED_KEY) syncReminderSuppressed: boolean = false;
  @StorageLink(SYNC_REMINDER_FIRST_OPENED_AT_KEY) syncReminderFirstOpenedAt: string = '';
  @State syncReminderState: SyncReminderViewSnapshot = { visible: false, dontRemindAgain: false };
  @State @Watch('onCurrentTabChanged') currentTab: number = 0;
  private readonly floatingMainTabsEnabled: boolean = supportsFloatingMainTabs();
  @State private pageLifecycleState: MainPageLifecycleSnapshot = { visible: false };
  @StorageProp(DEBUG_ENABLED_STORAGE_KEY) @Watch('onDebugEnabledChanged') private debugEnabled: boolean = false;
  @StorageProp(PENDING_SHARE_IMAGE_REQUEST_KEY) @Watch('onPendingShareImageChanged')
  private pendingShareImageRequest: string = '';
  @State private agentRouteTargetId: string = '';
  @StorageLink(SHARE_MEMORY_SAVE_REQUEST_KEY) @Watch('onShareMemorySaveRequested')
  private shareMemorySaveToken: string = '';
  @StorageProp(HUAWEI_ACCOUNT_SESSION_KEY) @Watch('onAiAccountSessionChanged')
  huaweiAccountSessionActive: boolean = false;
  @State @Watch('onChatAppearanceChanged') chatSessionState: ChatSessionViewState = {
    sessions: [], activeSessionId: '', activeMessages: [], mode: CHAT_MODE_CLOUD_AGENT, activeSession: null
  };
  @State collectionModule: number = 0;
  @State settingsSelection: SettingsSelectionSnapshot = { section: SETTINGS_SECTION_NONE, scrollTarget: SettingsScrollTarget.None };
  @StorageLink('chatDeepThinkingEnabled') chatDeepThinkingEnabled: boolean = false;
  @State @Watch('onChatAppearanceChanged') isThinking: boolean = false;
  @State cloudOutput: string = '请先配置 Planner 和 Decider 云端服务';
  @State cloudUserInput: string = '';
  @State cloudPendingChatImageUris: string[] = [];
  @State cloudDebugImagePath: string = '';
  private cloudTaskSessionId: string = '';
  @State cloudAutoConfirm: boolean = true;
  @State @Watch('onChatAppearanceChanged') cloudThinking: boolean = false;
  @State voiceSnapshot: VoiceViewSnapshot = { status: 'idle', transcript: '', activeMessageId: '' };
  @State chatSessionDrawerOpen: boolean = false;
  @State restoringLocalSession: boolean = false;
  @State private memoryElapsedSeconds: number = 0;
  @State private memoryModelActivities: ModelStreamActivity[] = [];
  @StorageProp(STARTUP_SOURCE_SYNC_ENABLED_KEY) private startupSourceSyncEnabled: boolean = true;
  @State dataSyncState: DataSyncViewSnapshot = { running: false, startupRunning: false, failed: false,
    kind: 'manual', startupCompleted: 0, startupTotal: 0,
    calendarReady: false, mailReady: false, sourcePending: '',
    progress: { operationId: '', stage: '准备', message: '准备整理数据', percent: 0, current: 0, total: 0 } };
  @State homeData: HomeDataProjection = { home: createEmptyHomeProfileViewModel(),
    collections: createEmptyCollectionViewModels(), avatarVersions: [] };
  @State homeAi: HomeAiSnapshot = { suggestions: [], suggestionsLoading: false, suggestionError: '',
    concerns: [], concernsLoading: false, concernError: '' };
  private filesDir: string = '';
  private readonly pageBundle: MainPageBundle = MainCompositionRoot.createMainPageBundle(
    (): common.UIAbilityContext => this.getUIContext().getHostContext() as common.UIAbilityContext,
    (): common.UIAbilityContext => getContext(this) as common.UIAbilityContext,
    (): UIContext => this.getUIContext(), (): common.Context => {
      let context = this.getUIContext().getHostContext();
      if (context === undefined) throw new Error('无法获取页面上下文');
      return context;
    }, (): VoiceHostPort => this.createVoiceHost(), (): PageResourcePort => this.resources());
  @State homeComfortChatStore: HomeComfortChatStore = this.pageBundle.homeComfortChatStore;
  private readonly settingsNavigation: MainSettingsNavigationViewModel = this.pageBundle.settingsNavigation;
  private readonly syncProgressTimer: SyncProgressTimer = this.pageBundle.syncProgressTimer;
  private readonly imageEncoder: ImageEncodingPort = this.pageBundle.imageEncoder;
  private readonly shareImageNavigation: ShareImageNavigationPort = this.pageBundle.shareImageNavigation;
  private readonly modelBundle: MainModelBundle = this.pageBundle.model;
  private readonly plannerTest: PlannerTestViewModel = this.pageBundle.plannerTest;
  private readonly dataBundle: MainDataBundle = this.pageBundle.data;
  private readonly mainDataManagerService: MainDataLifecyclePort = this.dataBundle.dataManager;
  private readonly mainHomeViewModel: MainHomeViewModel = this.dataBundle.home;
  private readonly mainDataSyncViewModel: MainDataSyncViewModel = this.dataBundle.syncViewModel;
  private readonly mainSourceSyncService: SourceSyncPort = this.dataBundle.sourceSync;
  private readonly startupSyncSetting: StartupSyncSettingViewModel = this.pageBundle.startupSyncSetting;
  private readonly pageDependencies: MainPageDependencies = this.pageBundle.dependencies;
  private readonly pageBootstrap: PageBootstrapPort = this.pageBundle.pageBootstrap;
  private readonly pageWindow: PageWindowViewModel = this.pageBundle.pageWindow;
  private readonly mainSettings: MainSettingsPort = this.pageBundle.mainSettings;
  private readonly aiAccess: AiAccessPort = this.pageBundle.aiAccess;
  private readonly collectionReminder: CollectionReminderPort = this.pageBundle.collectionReminder;
  private readonly mainAgentViewModel: MainAgentViewModel = this.pageBundle.agent;
  private readonly agentRoute: AgentRouteViewModel = this.pageBundle.agentRoute;
  // 执行层：扩展 Agent adapter 实例注册表（Agent 间转发 + AgentsPage 直聊）。
  // 模块注册表是新接入入口；旧 adapter registry 暂时保留为执行兼容层。
  @State agentOverviews: AgentOverview[] = [];
  private readonly recommendation: MainRecommendationViewModel = this.pageBundle.createRecommendation(
    (): string => configuredEndpointSecretOrDefault(this.galleryAmapWebKeyForRec, DEFAULT_GALLERY_AMAP_WEB_KEY),
    (value: RecPoolItem[]): void => { this.momentRecommendations = value; },
    (scope: string, error: Error): void => AppLogger.warnCause('RecService', scope, error));
  @State momentRecommendations: RecPoolItem[] = [];
  @StorageLink('galleryAmapWebKey') galleryAmapWebKeyForRec: string = DEFAULT_GALLERY_AMAP_WEB_KEY;
  private readonly homeStartup: HomeStartupViewModel = this.pageBundle.homeStartup;
  private readonly avatarForeground: AvatarForegroundViewModel = this.pageBundle.avatarForeground;
  private readonly syncReminder: SyncReminderViewModel = this.pageBundle.syncReminder;
  private readonly pageLifecycle: MainPageViewModel = this.pageBundle.lifecycle;
  private readonly chatDisplay: ChatDisplayViewModel = this.pageBundle.chatDisplay;
  private readonly cloudLog: CloudLogViewModel = this.pageBundle.cloudLog;
  private readonly chatAttachments: ChatAttachmentViewModel = this.pageBundle.chatAttachments;
  @State private chatDisplayRevision: number = 0;
  private readonly chatBundle: MainChatBundle = this.pageBundle.createChatBundle({
    filesDir: (): string => this.filesDir,
    initialMode: CHAT_MODE_CLOUD_AGENT,
    settings: (): ChatContextBudgetSettings => this.currentChatContextBudgetSettings(),
    onFlush: (sessionId: string, messageId: string, content: string, trace: string[]): void => {
      this.updateChatMessageContentForSession(sessionId, messageId, content, trace);
    },
    onDisplay: (snapshot: ChatStreamDisplaySnapshot): void => { this.publishCloudStreamDisplaySnapshot(snapshot); }
  });
  private readonly mainChatRunState: ChatRunStatePort = this.chatBundle.runState;
  private readonly mainChatStreamService: ChatStreamPersistencePort = this.chatBundle.persistence;
  private readonly mainChat: MainChatViewModel = this.chatBundle.chat;

  @StorageProp('appForegroundEpoch') @Watch('maybeShowCalendarConsent')
  private appForegroundEpoch: number = 0;
  @StorageProp(COLLECTION_REMINDER_REQUEST_KEY) @Watch('openCollectionReminderTask')
  private collectionReminderRequest: string = '';
  private readonly profileShareViewModel: ProfileShareViewModel = this.modelBundle.createProfileShareViewModel(
    (sessionId: string, messageId: string, content: string): void =>
      this.updateChatMessageContentForSession(sessionId, messageId, content),
    (snapshot: ChatStreamDisplaySnapshot): void => this.publishProfileShareStreamDisplaySnapshot(snapshot),
    (active: boolean): void => { this.chatDisplay.setShareRequestActive(active); this.chatDisplayRevision += 1; });
  private profileKnockShareService: ProfileKnockSharePort = this.pageBundle.profileKnockShare;
  private readonly mainVoice: MainVoiceViewModel = this.pageBundle.voice;
  private readonly mainAvatar: MainAvatarViewModel = this.pageBundle.avatar;

  private shouldDisplayFirstLaunchOnboarding(): boolean {
    return shouldShowFirstLaunchOnboarding(this.firstLaunchOnboardingVersion);
  }

  private completeFirstLaunchOnboarding(): void {
    this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Home).tab;
    this.firstLaunchOnboardingVersion = FIRST_LAUNCH_ONBOARDING_VERSION;
    this.maybeShowCalendarConsent();
  }

  private chatMessagesForDisplay(): ChatMessage[] {
    return this.chatDisplay.messages(this.chatSessionState.activeMessages, this.chatSessionState.activeSessionId, this.chatDisplayRevision);
  }

  private applyChatSessionViewState(state: ChatSessionViewState): void {
    if (this.chatSessionState.activeSessionId !== state.activeSessionId || this.chatSessionState.mode !== state.mode) {
      this.chatAttachments.invalidateSelection();
    }
    if (this.chatSessionState.activeSessionId.length > 0 && this.chatSessionState.activeSessionId !== state.activeSessionId) {
      this.mainVoice.release();
    }
    this.chatSessionState = state;
  }

  private showChatSessionBusy(action: string): void {
    let message = '当前会话正在处理，暂不能' + action + '。请等待任务结束后再试。';
    showToastSafely(message, 1800);
  }

  private chatSessionIsBusy(): boolean {
    return chatSessionMutationIsBusy(this.cloudThinking, this.isThinking, this.restoringLocalSession);
  }

  private initChatSessions(): void {
    this.applyChatSessionViewState(this.chatBundle.initializeSessions(this.filesDir, this.chatSessionState.mode));
  }

  private updateChatMessageContentForSession(sessionId: string, messageId: string, content: string,
    trace: string[] = []): void {
    let state = this.chatBundle.sessions.updateMessageInSession(sessionId, messageId, content, trace);
    this.applyChatSessionViewState(state);
  }

  private publishCloudStreamDisplaySnapshot(snapshot: ChatStreamDisplaySnapshot): void {
    this.chatDisplay.updateCloud(snapshot);
    this.chatDisplayRevision += 1;
  }

  private publishProfileShareStreamDisplaySnapshot(snapshot: ChatStreamDisplaySnapshot): void {
    this.chatDisplay.updateShare(snapshot);
    this.chatDisplayRevision += 1;
  }

  private appendChatMessageToExactSession(sessionId: string, message: ChatMessage): void {
    let state = this.chatBundle.sessions.appendToSession(sessionId, message);
    this.applyChatSessionViewState(state);
  }

  private applyVoiceSnapshotFromOrchestrator(): void {
    let snapshot = this.mainVoice.snapshot();
    if (snapshot === null) { return; }
    this.voiceSnapshot = snapshot;
  }

  private createVoiceHost(): VoiceHostPort {
    return this.pageBundle.createPageVoiceHost((): MainChatBundle => this.chatBundle,
      (): common.UIAbilityContext => this.getUIContext().getHostContext() as common.UIAbilityContext, {
      filesDir: (): string => this.filesDir,
      isBusy: (): boolean => this.cloudThinking,
      inputDraft: (): string => this.cloudUserInput,
      setInputDraft: (text: string): void => { this.cloudUserInput = text; },
      publishSession: (state: ChatSessionViewState): void => this.applyChatSessionViewState(state),
      onSnapshot: (): void => { this.applyVoiceSnapshotFromOrchestrator(); },
      showMessage: (message: string, duration: number): void => showToastSafely(message, duration),
      onOperationEvent: (operationId: string, status: string): void => {
        appLogOperation('Voice.Operation', operationId, status);
      }
    });
  }

  private async toggleVoiceInput(): Promise<void> {
    if (!this.ensureAiServiceLogin()) {
      return;
    }
    await this.mainVoice.toggleInput();
  }

  private async stopVoiceInput(): Promise<void> {
    await this.mainVoice.stopInput();
  }

  private async playAssistantMessageVoice(messageId: string, text: string): Promise<void> {
    if (!this.ensureAiServiceLogin()) {
      return;
    }
    await this.mainVoice.play(messageId, text);
  }

  private async replayAssistantMessageVoice(messageId: string, text: string): Promise<void> {
    if (!this.ensureAiServiceLogin()) {
      return;
    }
    await this.mainVoice.replay(messageId, text);
  }

  private taskSessionId(fallbackId: string): string {
    return fallbackId.length > 0 ? fallbackId : this.chatSessionState.activeSessionId;
  }

  private onDebugEnabledChanged(): void {
    if (!this.debugEnabled) {
      this.cloudOutput = '';
      this.refreshModelActivities();
    }
  }

  private appendTaskTraceLineForSession(sessionId: string, line: string, messageId: string = ''): void {
    if (!DebugSettings.isEnabled()) { return; }
    let state = this.chatBundle.sessions.applyTaskTrace(this.taskSessionId(sessionId), line, messageId);
    this.applyChatSessionViewState(state);
  }

  private handleCloudAgentLog(message: string): void {
    this.appendCloudLog(message);
    let imagePath = chatSnapshotImageFromLog(message, this.filesDir);
    if (imagePath.length > 0) {
      this.cloudDebugImagePath = imagePath;
    }
  }

  private createChatSession(mode: string): void {
    let result = this.chatBundle.sessions.createChecked(mode, (): boolean => this.chatSessionIsBusy());
    if (result.status === 'busy') { this.showChatSessionBusy('新建会话'); return; }
    this.applyChatSessionViewState(result.state);
    this.chatSessionDrawerOpen = false;
  }

  private async selectChatSession(sessionId: string): Promise<void> {
    let result = this.chatBundle.sessions.selectChecked(sessionId, (): boolean => this.chatSessionIsBusy());
    if (result.status === 'busy') { this.showChatSessionBusy('切换会话'); return; }
    this.applyChatSessionViewState(result.state);
    if (result.status !== 'selected') {
      showToastSafely('会话文件不存在，已从列表移除', 1500);
      return;
    }
    this.chatSessionDrawerOpen = false;
  }

  private async switchChatMode(mode: string): Promise<void> {
    let result = this.chatBundle.sessions.switchModeChecked(mode, (): boolean => this.chatSessionIsBusy());
    if (result.status === 'busy') { this.showChatSessionBusy('切换模式'); return; }
    if (result.status === 'unchanged') return;
    this.applyChatSessionViewState(result.state);
    this.chatSessionDrawerOpen = false;
  }

  private async confirmDeleteChatSession(session: ChatSessionSummary): Promise<boolean> {
    return new Promise<boolean>((resolve) => {
      promptAction.showDialog({
        title: '删除会话',
        message: '将删除“' + session.title + '”及其对应文件，此操作不可恢复。',
        buttons: [
          { text: '取消', color: AppTheme.dialogText('#666666') },
          { text: '删除', color: AppTheme.dialogText('#FF4D4F') }
        ]
      }).then((data: promptAction.ShowDialogSuccessResponse) => {
        resolve(data.index === 1);
      }).catch(() => {
        resolve(false);
      });
    });
  }

  private async deleteChatSession(sessionId: string): Promise<void> {
    let pageInstance = this.pageLifecycle.instance;
    let sessionModel = this.chatBundle.sessions;
    let result = await sessionModel.deleteWithConfirmation(sessionId,
      (session: ChatSessionSummary): Promise<boolean> => this.confirmDeleteChatSession(session),
      (): boolean => !this.pageLifecycle.disposed && pageInstance === this.pageLifecycle.instance &&
        sessionModel === this.chatBundle.sessions,
      (): boolean => this.chatSessionIsBusy());
    if (this.pageLifecycle.disposed || pageInstance !== this.pageLifecycle.instance ||
      sessionModel !== this.chatBundle.sessions) return;
    if (result.status === 'cancelled') return;
    if (result.status === 'busy') { this.showChatSessionBusy('删除会话'); return; }
    this.applyChatSessionViewState(result.state);
    if (result.status !== 'deleted') {
      showToastSafely('删除会话失败', 1500);
      return;
    }
    showToastSafely('会话已删除', 1500);
  }

  private async renameChatSession(sessionId: string, title: string): Promise<boolean> {
    let result = this.chatBundle.sessions.renameChecked(sessionId, title, (): boolean => this.chatSessionIsBusy());
    if (result.status === 'busy') { this.showChatSessionBusy('重命名会话'); return false; }
    this.applyChatSessionViewState(result.state);
    if (result.status === 'empty') {
      showToastSafely('名称不能为空', 1400);
      return false;
    }
    if (result.status !== 'renamed') {
      showToastSafely('重命名会话失败', 1500);
      return false;
    }
    showToastSafely('会话已重命名', 1500);
    return true;
  }

  private async toggleChatSessionPinned(sessionId: string): Promise<void> {
    let result = this.chatBundle.sessions.togglePinnedChecked(sessionId, (): boolean => this.chatSessionIsBusy());
    if (result.status === 'busy') { this.showChatSessionBusy('置顶会话'); return; }
    this.applyChatSessionViewState(result.state);
    if (result.status !== 'pinned' && result.status !== 'unpinned') {
      showToastSafely('会话置顶状态更新失败', 1500);
      return;
    }
    showToastSafely(result.status === 'unpinned' ? '已取消置顶' : '已置顶', 1500);
  }

  private toggleActiveTaskTrace(messageId: string): void {
    let state = this.chatBundle.sessions.toggleTrace(messageId);
    this.applyChatSessionViewState(state);
  }

  private toggleActiveThinking(messageId: string): void {
    let state = this.chatBundle.sessions.toggleThinking(messageId);
    this.applyChatSessionViewState(state);
  }

  // 云端 Agent 日志会同步写入 AppStorage，便于日志页/浮窗读取最近状态。
  private appendCloudLogToSession(sessionId: string, message: string, replaceExisting: boolean = false): void {
    let completion = this.chatBundle.sessions.recordTaskCompletion(sessionId, message);
    if (completion !== null) this.applyChatSessionViewState(completion);
    let projection = this.cloudLog.append(this.cloudOutput, message, replaceExisting);
    if (projection !== null) {
      this.cloudOutput = projection.output;
      if (projection.trace.length > 0) this.appendTaskTraceLineForSession(sessionId, projection.trace);
    }
  }

  private appendCloudLog(message: string, replaceExisting: boolean = false): void {
    this.appendCloudLogToSession(this.cloudTaskSessionId, message, replaceExisting);
  }

  private async approveCloudAgentResponse(response: string): Promise<boolean> {
    if (this.cloudAutoConfirm) {
      this.appendCloudLog('自动同意已开启，模型动作已放行给 App 内 Agent loop 执行。');
      return true;
    }
    this.appendCloudLog('等待用户确认模型动作。确认后 App 会通过 PC HDC bridge 执行动作。');
    return new Promise<boolean>((resolve) => {
      promptAction.showDialog({
        title: '云端模型返回确认',
        message: ensureAiGeneratedTextNotice('模型推理结果:\n' + response + '\n\n是否同意执行？'),
        buttons: [
          { text: '拒绝', color: AppTheme.dialogText('#ff0000') },
          { text: '同意', color: AppTheme.dialogText('#00cc00') }
        ]
      }).then((data: promptAction.ShowDialogSuccessResponse) => {
        let approved = data.index === 1;
        this.appendCloudLog(approved ? '用户已同意，动作交给 HDC bridge 执行。' : '用户已拒绝，任务终止。');
        resolve(approved);
      }).catch(() => {
        this.appendCloudLog('确认弹窗关闭或失败，动作按拒绝处理。');
        resolve(false);
      });
    });
  }

  private getDataManagerModelConfig(): DataManagerModelConfig {
    return this.modelBundle.syncModelConfig();
  }

  private getAvatarProviderConfig(): AvatarProviderConfig {
    return this.mainSettings.avatar();
  }

  private ensureCurrentAvatarForegroundCache(): void {
    let versionId = this.homeData.home.avatarVersionId;
    this.avatarForeground.ensure(versionId, this.homeData.home.avatarForegroundUri, this.homeData.home.avatarMessageForegroundUri,
      (): boolean => this.homeData.home.avatarVersionId === versionId,
      (avatar: AvatarHomeViewModel, versions: AvatarVersionViewModel[]): void => {
        this.mainHomeViewModel.applyAvatar(avatar, this.homeData.home);
        let snapshot = this.mainHomeViewModel.setAvatarVersions(versions);
        if (snapshot !== null) this.homeData = snapshot;
      },
      (error: Error): void => { dataManagerWarn('ensureCurrentAvatarForegroundCache failed: ' +
        avatarErrorMessage(error, 'unknown foreground error')); });
  }

  private async confirmUnchangedAvatarRegeneration(): Promise<boolean> {
    return new Promise<boolean>((resolve) => {
      promptAction.showDialog({
        title: '画像未变化',
        message: '当前画像内容与上次生成数字分身时一致，继续生成可能会得到相似结果。是否仍要重新生成？',
        buttons: [
          { text: '取消', color: AppTheme.dialogText('#666666') },
          { text: '继续生成', color: AppTheme.dialogText('#8066FF') }
        ]
      }).then((data: promptAction.ShowDialogSuccessResponse) => {
        resolve(data.index === 1);
      }).catch(() => {
        resolve(false);
      });
    });
  }

  private activePendingChatImageUris(): string[] {
    return this.cloudPendingChatImageUris;
  }

  private clearActivePendingChatImageUris(): void {
    this.cloudPendingChatImageUris = this.chatAttachments.clear();
  }

  private activeChatImageAttachmentLimit(): number {
    return this.chatAttachments.limit();
  }

  private remainingChatImageAttachmentCount(): number {
    return this.chatAttachments.remaining();
  }

  private publishPickedChatImageAttachments(result: ChatAttachmentAddResult, sourceLabel: string): void {
    if (!this.chatAttachments.isCurrentResult(result)) return;
    if (result.pickedCount === 0) {
      return;
    }
    if (result.addedCount <= 0) {
      showToastSafely('最多支持 ' + String(result.limit) + ' 张图片附件', 1600);
      return;
    }
    this.cloudPendingChatImageUris = result.uris;
    let limitHint = result.addedCount < result.pickedCount ? '，已达到最多 ' + String(result.limit) + ' 张' : '';
    showToastSafely('已添加' + String(result.addedCount) + '张' + sourceLabel + '图片，将随下一条消息发送' + limitHint, 1800);
  }

  // 图片附件只绑定到当前聊天模式的下一条消息，避免切换云端/本地后误发到另一条链路。
  private async takeChatImageAttachment(): Promise<void> {
    if (this.remainingChatImageAttachmentCount() <= 0) {
      showToastSafely('最多支持 ' + String(this.activeChatImageAttachmentLimit()) + ' 张图片附件', 1600);
      return;
    }
    try {
      let result = await this.chatAttachments.takePhoto(this.filesDir);
      if (result !== null) this.publishPickedChatImageAttachments(result, '拍照');
    } catch (e) {
      let err = e as Error;
      AppLogger.warnCause('Chat.Attachment', 'take image attachment failed', err);
      showToastSafely('拍照失败：' + err.message, 1800);
    }
  }

  private async pickChatAlbumImageAttachment(): Promise<void> {
    try {
      let remainingCount = this.remainingChatImageAttachmentCount();
      if (remainingCount <= 0) {
        showToastSafely('最多支持 ' + String(this.activeChatImageAttachmentLimit()) + ' 张图片附件', 1600);
        return;
      }
      let result = await this.chatAttachments.pickPhotos();
      if (result !== null) this.publishPickedChatImageAttachments(result, '相册');
    } catch (e) {
      let err = e as Error;
      AppLogger.warnCause('Chat.Attachment', 'pick image attachment failed', err);
      showToastSafely('选择图片失败：' + err.message, 1800);
    }
  }

  private async saveHomeAvatarReferencePhoto(sourceImage: string): Promise<string> {
    if (!this.mainDataManagerService.isReady()) {
      dataManagerWarn('saveHomeAvatarReferencePhoto skipped: facade is null');
      throw new Error('数据管理服务未就绪');
    }
    let avatar = await this.mainAvatar.saveReferencePhoto(sourceImage, (saved: AvatarHomeViewModel): void => {
      this.mainHomeViewModel.applyAvatar(saved, this.homeData.home);
      this.publishHomeProjection();
    });
    dataManagerInfo('saveHomeAvatarReferencePhoto success');
    return avatar.avatarReferencePhotoUri;
  }

  private async generateHomeAvatar(mode: AvatarGenerationMode, sourceImage: string): Promise<void> {
    if (!this.ensureAiServiceLogin()) {
      throw new Error(AI_LOGIN_REQUIRED_MESSAGE);
    }
    let result = await this.mainAvatar.runGeneration(mode, sourceImage,
      (): boolean => this.mainDataManagerService.isAvatarProfileSnapshotUnchanged(),
      (): Promise<boolean> => this.confirmUnchangedAvatarRegeneration(),
      (): AvatarProviderConfig => this.getAvatarProviderConfig(),
      (operationId: string, status: string): void => { appLogOperation('Avatar.Operation', operationId, status); },
      (avatar: AvatarHomeViewModel): void => {
        this.mainHomeViewModel.applyAvatar(avatar, this.homeData.home);
        this.publishHomeProjection();
        this.reloadDataManagerViewModels();
        showToastSafely('数字分身已生成', 1500);
        dataManagerInfo(`generateHomeAvatar success: version=${avatar.avatarVersionId}`);
      });
    if (result.status === 'not_ready') {
      dataManagerWarn('generateHomeAvatar skipped: facade is null');
      showToastSafely('数据管理服务未就绪', 1500);
      throw new Error('数据管理服务未就绪');
    }
    if (result.status === 'cancelled') {
      dataManagerInfo('generateHomeAvatar cancelled: profile snapshot unchanged');
      throw new Error('已取消生成');
    }
    if (result.status === 'missing_key') {
      dataManagerWarn('generateHomeAvatar skipped: missing avatar api key');
      showToastSafely('请先配置数字分身图片 API Key', 1800);
      throw new Error('缺少数字分身图片 API Key');
    }
    if (result.status === 'failed') {
      let message = avatarErrorMessage(result.error, '未知错误');
      this.reloadDataManagerViewModels();
      dataManagerError('generateHomeAvatar failed: ' + message);
      this.appendCloudLog('Avatar generation failed: ' + message);
      showToastSafely('数字分身生成失败：' + message, 2200);
      throw new Error(message);
    }
    if (result.status === 'stale' && this.pageLifecycleState.visible && this.mainDataManagerService.isReady()) {
      this.reloadDataManagerViewModels();
    }
  }

  private initDataManager(): void {
    if (this.filesDir.length === 0) {
      dataManagerWarn('initDataManager skipped: filesDir is empty');
      return;
    }
    dataManagerInfo('initDataManager start: filesDir=' + this.filesDir);
    this.pageDependencies.initializeDataManager(this.mainDataManagerService, this.filesDir);
    this.reloadDataManagerViewModels();
    dataManagerInfo('initDataManager done');
  }

  private initAgents(): void {
    if (this.filesDir.length === 0) {
      dataManagerWarn('initAgents skipped: filesDir is empty');
      return;
    }
    this.mainAgentViewModel.initialize(this.filesDir);
    this.refreshAgentOverviews();
    dataManagerInfo('initAgents done: agents=' + this.mainAgentViewModel.targetCount());
  }

  private initRecService(): void {
    if (this.filesDir.length === 0) {
      dataManagerWarn('initRecService skipped: filesDir is empty');
      return;
    }
    this.recommendation.initialize(this.filesDir);
    dataManagerInfo('initRecService done: scenarios=meal,express,trip');
  }

  /**
   * 此刻推荐刷新（设计稿 §7.1）：首页可见时触发 time_window；
   * meal_logged 同链路触发（RecService 幂等键去重，多触发无副作用）。
   */
  private async refreshMomentRecommendations(): Promise<void> {
    await this.recommendation.refresh();
  }

  private onMomentRecommendationFeedback(poolItemId: string, kind: string): void {
    this.recommendation.feedback(poolItemId, kind);
  }

  private refreshAgentOverviews(): void {
    this.agentOverviews = this.filesDir.length === 0 ? [] : this.mainAgentViewModel.overviews();
  }

  private reloadDataManagerViewModels(): void {
    this.reloadCollectionSourceSyncReadiness();
    let projection = this.mainHomeViewModel.load();
    if (projection === null) {
      dataManagerWarn('reloadDataManagerViewModels skipped: facade is null');
      return;
    }
    this.homeData = projection;
    this.ensureCurrentAvatarForegroundCache();
    dataManagerInfo(`reloadDataManagerViewModels done: homeEvents=${this.homeData.home.totalEvents}, domains=${this.homeData.home.domains.map((item: HomeDomainViewModel) => item.domain + ':' + item.desc).join('|')}, collectionTabs=${this.homeData.collections.length}`);
  }

  private publishHomeProjection(): void {
    let snapshot = this.mainHomeViewModel.homeProjection();
    if (snapshot !== null) this.homeData = snapshot;
  }

  private currentChatContextBudgetSettings(): ChatContextBudgetSettings {
    return this.mainSettings.chatContextBudget();
  }

  private reloadHomeViewModelIfDateChanged(): void {
    let result = this.mainHomeViewModel.refreshProfileForDate(
      (): boolean => this.mainSourceSyncService.calendarEnabled(this.filesDir));
    if (result.status === 'unchanged') return;
    if (result.profile === null) {
      dataManagerWarn('reloadHomeViewModelIfDateChanged skipped: facade is null');
      return;
    }
    this.publishHomeProjection();
    dataManagerInfo(`home recommendation view date changed: today=${result.dateKey}, recommendations=${this.homeData.home.recommendations.length}`);
  }

  private startHomeRecommendationDateTimer(): void {
    this.mainHomeViewModel.startDateRefresh((): void => {
      this.reloadHomeViewModelIfDateChanged();
    });
  }

  private stopHomeRecommendationDateTimer(): void {
    this.mainHomeViewModel.stopDateRefresh();
  }

  private updateDataManagerProgress(epoch: number, progress: DataManagerProgress): void {
    let snapshot = this.mainDataSyncViewModel.projectProgress(epoch, progress);
    if (snapshot === null) return;
    this.applyDataSyncProgress(epoch, snapshot);
  }

  private applyDataSyncProgress(epoch: number, snapshot: DataSyncProgressSnapshot): void {
    this.updateSyncProgress(epoch, { operationId: snapshot.operationId,
      stage: snapshot.stage, message: snapshot.message, percent: snapshot.percent,
      current: snapshot.current, total: snapshot.total });
  }

  private updateSyncProgress(epoch: number, update: SyncProgressUpdate): void {
    let snapshot = this.mainDataSyncViewModel.updateOperationProgress(epoch, update);
    if (snapshot !== null) this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot();
  }

  private dataSyncLifecycleCallbacks(publish: boolean = true): DataSyncLifecycleCallbacks {
    return {
      clearActivities: (): void => { this.memoryModelActivities = []; },
      stopProgressTimer: (): void => { this.stopMemoryProgressTimer(); },
      startProgressTimer: (): void => { this.startMemoryProgressTimer(); },
      refreshActivities: (): void => { if (publish && this.pageLifecycleState.visible && !this.mainDataSyncViewModel.isDisposed()) this.refreshModelActivities(); },
      setRunning: (running: boolean): void => {
        if (!this.mainDataSyncViewModel.isDisposed()) this.dataSyncState = this.mainDataSyncViewModel.setRunning(running);
      },
      setStartupRunning: (running: boolean): void => {
        if (!this.mainDataSyncViewModel.isDisposed()) this.dataSyncState = this.mainDataSyncViewModel.setStartupRunning(running);
      },
      resetProgress: (title: string, message: string): void => {
        this.mainDataSyncViewModel.resetProgress(title, message);
        this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot();
      }
    };
  }

  // One owner and one lifecycle for every entry point. A new operation never
  // inherits another operation's title, failure state, counters or retry action.
  private beginMemoryOperation(kind: DataSyncOperationKind, title: string, message: string = ''): number | null {
    let epoch = this.mainDataSyncViewModel.begin(kind, title, message, this.dataSyncLifecycleCallbacks());
    if (epoch === null) return null;
    this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot();
    return epoch;
  }

  private endMemoryOperation(epoch: number): boolean {
    let publish = this.pageLifecycleState.visible && this.mainDataSyncViewModel.acceptsProgress(epoch);
    let failure = publish && this.dataSyncState.failed ? new Error('sync_failed') : undefined;
    return this.mainDataSyncViewModel.end(epoch, this.dataSyncLifecycleCallbacks(publish), failure) && publish;
  }

  private async retryMemoryOperation(): Promise<void> {
    this.dataSyncState = this.mainDataSyncViewModel.setFailed(false);
    await this.mainDataSyncViewModel.retryLast({
      mail: async (): Promise<void> => { await this.syncMailReminders(); },
      calendar: async (): Promise<void> => { await this.syncCalendarMemory(true); },
      startup: async (): Promise<void> => { await this.syncDailyStartupSources(true); },
      refresh: async (plan): Promise<void> => {
        await this.refreshDataManager(plan.readCalendar, plan.collectionOnly);
      }
    });
  }

  private async recoverSyncResources(): Promise<boolean> {
    let current = this.pageLifecycle.foregroundGuard();
    return await this.mainDataSyncViewModel.recoverResources((): boolean =>
      current() && !this.dataSyncState.running);
  }

  private async refreshDataManager(readCalendar: boolean = true, collectionOnly: boolean = false,
    fullCheck: boolean = false): Promise<boolean> {
    dataManagerInfo(`refreshDataManager invoked: dataManagerReady=${this.mainDataManagerService.isReady()}, refreshing=${this.dataSyncState.running}`);
    if (!this.mainDataManagerService.isReady()) {
      dataManagerWarn('refreshDataManager skipped: facade is null');
      return false;
    }
    if (this.dataSyncState.running) {
      dataManagerWarn('refreshDataManager skipped: already refreshing');
      return false;
    }
    try { if (!await this.recoverSyncResources()) return false; }
    catch (error) { showToastSafely((error as Error).message, 3000); return false; }
    let startedEpoch = this.beginMemoryOperation(collectionOnly ? 'collection' : 'manual', '同步个人记忆');
    if (startedEpoch === null) return false;
    const operationEpoch: number = startedEpoch;
    try {
      let outcome = await this.mainDataSyncViewModel.runManualSync(operationEpoch, this.filesDir, readCalendar,
        collectionOnly, fullCheck, {
        config: (): DataManagerModelConfig => this.getDataManagerModelConfig(),
        onStage: (stage: string): void => {
          this.updateSyncProgress(operationEpoch, { stage: stage });
        },
        onMessage: (message: string): void => {
          this.updateSyncProgress(operationEpoch, { message: message });
        },
        onProgress: (progress: DataManagerProgress): void => { this.updateDataManagerProgress(operationEpoch, progress); },
        onSourcesRead: (calendarError: string): void => {
          if (calendarError.length > 0) dataManagerWarn('Calendar unavailable; continuing other memory sources');
          this.reloadDataManagerViewModels();
        },
        ensureLogin: (): boolean => this.ensureAiServiceLogin()
      });
      if (outcome === null) return false;
      let committed = this.mainDataSyncViewModel.commitManualOutcome(operationEpoch, outcome);
      if (committed === null) return false;
      this.dataSyncState = committed;
      if (outcome.reload) {
        this.reloadDataManagerViewModels();
        this.appendCloudLog('DataManager refresh: ' + outcome.summaryMessage);
        dataManagerInfo('refreshDataManager ' + (outcome.failed ? 'partially completed: ' : 'success: ') + outcome.summaryMessage);
      }
      if (!this.mainDataSyncViewModel.acceptsProgress(operationEpoch)) return false;
      if (outcome.toast.length > 0) showToastSafely(outcome.toast, outcome.toastMs);
      return outcome.success;
    } catch (e) {
      if (e instanceof SyncCancelledError || !this.mainDataSyncViewModel.acceptsProgress(operationEpoch)) return false;
      let err = e as Error;
      this.appendCloudLog('DataManager refresh failed: ' + err.message);
      let failed = this.mainDataSyncViewModel.recordManualFailure(operationEpoch, err.message || '');
      if (failed === null) return false;
      this.dataSyncState = failed;
      dataManagerError('refreshDataManager failed: ' + err.message);
      return false;
    } finally {
      this.endMemoryOperation(operationEpoch);
      dataManagerInfo('refreshDataManager finished');
      if (!this.mainDataSyncViewModel.isDisposed()) this.maybeShowCalendarConsent();
    }
  }

  private async reloadCollectionSourceSyncReadiness(): Promise<SourceReadinessSnapshot | null> {
    let ready = await this.mainDataSyncViewModel.refreshReadiness(this.filesDir, (): boolean => this.pageLifecycleState.visible);
    if (ready === null || !this.mainDataSyncViewModel.isReadinessCurrent(ready.generation)) return null;
    this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot();
    return ready;
  }

  private async syncCollectionSource(source: 'calendar' | 'mail'): Promise<void> {
    if (this.dataSyncState.running) return;
    try {
      await this.mainDataSyncViewModel.runQuickSync(source, this.filesDir, {
        isVisible: (): boolean => this.pageLifecycleState.visible,
        onPending: (_pending: string): void => { this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot(); },
        onReadiness: (ready: SourceReadinessSnapshot): void => {
          this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot();
        },
        onUnavailable: (item: 'calendar' | 'mail'): void => {
          showToastSafely(item === 'calendar' ? '请先在日历分析中开启并授权日历' : '请先在邮箱分析中配置并开启邮箱', 3000);
        },
        run: async (item: 'calendar' | 'mail'): Promise<void> => {
          if (item === 'calendar') await this.syncCalendarMemory(true);
          else await this.syncMailReminders();
        }
      });
    } catch (e) {
      // The existing progress overlay owns sync failures and its retry action.
      if (this.pageLifecycleState.visible && !this.dataSyncState.failed) { showToastSafely((e as Error).message, 3000); }
    }
  }

  private async syncMailReminders(): Promise<void> {
    if (this.dataSyncState.running) { throw new Error('正在同步，请稍候'); }
    if (this.mainSourceSyncService.mailConfiguration(this.filesDir).aiAllowed && !this.ensureAiServiceLogin()) {
      throw new Error('请登录后使用AI筛选；也可关闭AI筛选，仅在本机读取邮件');
    }
    let current = this.pageLifecycle.foregroundGuard();
    let completed = await this.mainDataSyncViewModel.coordinateSingleSource({ source: 'mail', readCalendar: false,
      isCurrent: current,
      recover: (): Promise<boolean> => this.recoverSyncResources(),
      begin: (): number | null => this.beginMemoryOperation('mail', '读取邮件', '正在连接邮箱，读取近三天邮件'),
      bindings: (operationEpoch: number) => ({
      filesDir: this.filesDir, config: (): DataManagerModelConfig => this.getDataManagerModelConfig(),
      onProgress: (progress: DataManagerProgress): void => { this.updateDataManagerProgress(operationEpoch, progress); },
      completed: (): void => { this.updateSyncProgress(operationEpoch, { stage: '邮件读取完成', percent: 100 }); },
      failed: (error: Error): void => { this.dataSyncState = this.mainDataSyncViewModel.setFailed(true);
        this.updateSyncProgress(operationEpoch, { stage: '邮件读取或分析未完成', message: error.message }); }
    }), end: (epoch: number): void => { if (this.endMemoryOperation(epoch)) this.reloadDataManagerViewModels(); } });
    if (completed) showToastSafely('同步完成，可在 首页 → 为你提醒 查看', 3500);
  }

  private async syncCalendarMemory(readCalendar: boolean = false): Promise<void> {
    if (!this.mainDataManagerService.isReady()) { throw new Error('日历服务正在初始化，请稍后重试'); }
    let current = this.pageLifecycle.foregroundGuard();
    let completed = await this.mainDataSyncViewModel.coordinateSingleSource({ source: 'calendar', readCalendar: readCalendar,
      isCurrent: current,
      recover: (): Promise<boolean> => this.recoverSyncResources(),
      begin: (): number | null => this.beginMemoryOperation('calendar', readCalendar ? '读取日历' : '分析日历',
        readCalendar ? '正在读取已授权的日历安排' : '正在检查日历记忆变化'),
      bindings: (operationEpoch: number) => ({
      filesDir: this.filesDir, config: (): DataManagerModelConfig => this.getDataManagerModelConfig(),
      onProgress: (progress: DataManagerProgress): void => { this.updateDataManagerProgress(operationEpoch, progress); },
      completed: (): void => { this.updateSyncProgress(operationEpoch, { stage: '日历分析完成', percent: 100 }); },
      failed: (error: Error): void => { this.dataSyncState = this.mainDataSyncViewModel.setFailed(true);
        this.updateSyncProgress(operationEpoch, { stage: '日历分析未完成', message: error.message }); }
    }), end: (epoch: number): void => { if (this.endMemoryOperation(epoch)) this.reloadDataManagerViewModels(); } });
    if (completed && readCalendar) { showToastSafely('同步完成，可在 首页 → 为你提醒 查看', 3500); }
  }

  private maybeShowSyncReminder(): void {
    let result = this.syncReminder.evaluate({ collectionRequest: this.collectionReminderRequest,
      suppressed: this.syncReminderSuppressed, refreshing: this.dataSyncState.running,
      onboarding: this.shouldDisplayFirstLaunchOnboarding(), firstOpenedAt: this.syncReminderFirstOpenedAt });
    this.syncReminderFirstOpenedAt = result.firstOpenedAt;
    this.syncReminderState = this.syncReminder.viewSnapshot();
    if (result.error !== null) dataManagerWarn('sync reminder check failed: ' + result.error.message);
  }

  private toggleSyncReminderSuppressed(): void {
    this.syncReminderState = this.syncReminder.toggleSuppression();
    this.syncReminderSuppressed = this.syncReminderState.dontRemindAgain;
  }

  private dismissSyncReminder(startSync: boolean): void {
    this.syncReminderState = this.syncReminder.dismiss();
    if (startSync) {
      this.refreshDataManager().catch((e: Error) => {
        dataManagerWarn('sync reminder refresh failed: ' + e.message);
      });
    }
    if (!startSync) { this.maybeShowCalendarConsent(); }
  }


  aboutToAppear() {
    this.pageLifecycle.initialize({
      seed: (): void => this.mainHomeViewModel.seedHomeProjection(this.homeData),
      attachments: (): void => this.chatAttachments.invalidateSelection(),
      context: (): void => { this.filesDir = (getContext(this) as common.UIAbilityContext).filesDir; },
      settings: (): void => {
        this.startupSyncSetting.refresh(this.filesDir);
        dataManagerInfo('Index aboutToAppear: filesDir=' + this.filesDir);
      },
      debug: (): void => {
        try { this.pageBootstrap.initializeDebug(); }
        catch (e) { AppLogger.errorCause('Debug', 'Cannot initialize Debug settings', e as Error); }
      },
      data: (): void => this.initDataManager(),
      agents: (): void => this.initAgents(),
      recommendations: (): void => this.initRecService(),
      sessions: (): void => this.initChatSessions(),
      profile: (): void => this.pageBootstrap.publishProfilePrompt(),
      share: (): void => {
        let instance = this.pageLifecycle.instance;
        this.initializeProfileKnockShare().catch((e: Error) => {
          if (!this.pageLifecycle.isCurrentInstance(instance)) return;
          AppLogger.errorCause('ProfileKnockShare', 'initialize failed', e);
          this.appendCloudLog('一碰分享初始化失败：' + e.message);
        });
      },
      timer: (): void => this.startHomeRecommendationDateTimer()
    });
  }

  private onPendingShareImageChanged(): void {
    this.shareImageNavigation.requestChanged(this.pendingShareImageRequest);
  }

  private onAgentRouteRequestChanged(): void {
    let target = this.agentRoute.consume(this.agentRouteRequest);
    if (target.length === 0) return;
    this.agentRouteTargetId = target;
    this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Agents).tab;
  }

  private onShareMemorySaveRequested(): void {
    let token = this.shareMemorySaveToken;
    if (!this.shareImageNavigation.consumeSaveRequest(token)) return;
    // 只同步采集来源（含图库导出），不重读日历/邮件。
    this.refreshDataManager(false, true).catch((e: Error) => {
      dataManagerWarn('share memory save refresh failed: ' + e.message);
    });
    // P2：分享链路可能落了快递信号，触发 express 推荐（设计稿 §7.2）。
    this.triggerExpressRecommendation();
  }

  private triggerExpressRecommendation(): void {
    this.recommendation.expressDetected();
  }

  private openSettingsFromTab(section: SettingsSectionId, origin: MainTabIndex,
    scrollTarget: SettingsScrollTarget = SettingsScrollTarget.None): void {
    let result = this.settingsNavigation.open(section, origin, scrollTarget);
    this.settingsSelection = this.settingsNavigation.viewSnapshot();
    this.currentTab = this.pageLifecycle.setTab(result.tab).tab;
  }

  private clearSettingsOrigin(): void {
    this.settingsNavigation.clearOrigin();
    this.settingsSelection = this.settingsNavigation.viewSnapshot();
  }

  private navigateSettingsBack(): boolean {
    let result = this.settingsNavigation.back(this.currentTab);
    this.settingsSelection = this.settingsNavigation.viewSnapshot();
    this.currentTab = this.pageLifecycle.setTab(result.tab).tab;
    return result.handled;
  }

  onBackPress(): boolean {
    return this.navigateSettingsBack();
  }

  onPageShow(): void {
    this.pageLifecycle.foreground({
      visible: (): void => { this.pageLifecycleState = this.pageLifecycle.viewSnapshot(); },
      share: (): void => this.shareImageNavigation.show(),
      refreshData: (): void => { if (this.mainDataManagerService.isReady()) this.reloadDataManagerViewModels(); },
      refreshActivities: (): void => this.refreshModelActivities(),
      resumeProgress: (): void => {
        if (this.dataSyncState.running && this.mainDataSyncViewModel.acceptsProgress(this.mainDataSyncViewModel.epoch)) {
          this.startMemoryProgressTimer(false);
        }
      },
      openReminder: (): void => this.openCollectionReminderTask(),
      updateTab: (): void => this.onCurrentTabChanged(),
      refreshRecommendations: (): void => { this.refreshMomentRecommendations(); },
      startServices: (): void => this.initializeStartupServices(),
      refreshDate: (): void => this.reloadHomeViewModelIfDateChanged(),
      startDateTimer: (): void => this.startHomeRecommendationDateTimer(),
      offerConsent: (): void => this.maybeShowCalendarConsent()
    });
  }

  private maybeShowCalendarConsent(): void {
    let generation = this.pageLifecycle.generation;
    let pageInstance = this.pageLifecycle.instance;
    this.homeStartup.requestConsent(this.appForegroundEpoch, {
      visible: this.pageLifecycleState.visible,
      hasFilesDir: this.filesDir.length > 0,
      onboarding: this.shouldDisplayFirstLaunchOnboarding(),
      reminderVisible: this.syncReminderState.visible,
      syncing: this.dataSyncState.running,
      syncFailed: this.dataSyncState.failed,
      reminderRequested: this.collectionReminderRequest.length > 0,
      servicesReady: this.homeStartup.servicesReady(),
      dataReady: this.mainDataManagerService.isReady()
    }, {
      prepareCalendarConsent: (): boolean => this.mainSourceSyncService.prepareCalendarConsent(this.filesDir),
      offerCalendarConsent: (): Promise<void> => this.offerCalendarConsent(generation),
      reportCalendarFailure: (): void => showToastSafely('日历未开启，可在“汇总 → 日历分析”重新授权。', 3000),
      offerReminder: (): Promise<boolean> => this.offerCollectionReminder(),
      reportReminderFailure: (): void => showToastSafely('提醒未开启，可到“任务 → 采集提醒”检查通知授权与签名能力。', 3000),
      syncSources: (): Promise<void> => this.syncDailyStartupSources()
    }, {
      isCurrent: (): boolean => this.pageLifecycleState.visible && !this.pageLifecycle.disposed &&
        pageInstance === this.pageLifecycle.instance && generation === this.pageLifecycle.generation,
      foregroundEpoch: (): number => this.appForegroundEpoch,
      canPublish: (): boolean => this.pageLifecycleState.visible && !this.pageLifecycle.disposed &&
        pageInstance === this.pageLifecycle.instance,
      lifecycleChanged: (): boolean => generation !== this.pageLifecycle.generation,
      retry: (): void => this.maybeShowCalendarConsent(),
      reminder: (): void => this.maybeShowSyncReminder(),
      failed: (): void => dataManagerWarn('STARTUP_SYNC startup services did not finish; content omitted')
    });
  }

  private async offerCollectionReminder(): Promise<boolean> {
    let state = this.collectionReminder.time();
    let answer = await promptAction.showDialog({ title: '开启每日采集提醒？',
      message: '每天 ' + String(state.hour).padStart(2, '0') + ':' + String(state.minute).padStart(2, '0') +
        ' 提醒你收集手机足迹。点击通知并解锁后开始采集，锁屏时不会自动操控手机。\n暂不开启后不再自动询问，可在“任务 → 采集提醒”开启。',
      buttons: [{ text: '暂不开启', color: AppTheme.dialogText('#7C8496') },
        { text: '开启提醒', color: AppTheme.dialogText('#6372D8') }] });
    return answer.index === 1;
  }

  private async syncDailyStartupSources(retryFailed: boolean = false): Promise<void> {
    if (!retryFailed && this.dataSyncState.failed) { return; }
    if (!this.mainDataManagerService.isReady() || this.dataSyncState.running) { return; }
    let readinessEpoch = this.mainDataSyncViewModel.epoch;
    let current = this.pageLifecycle.foregroundGuard();
    let canPrepare = (): boolean => this.mainDataSyncViewModel.epoch === readinessEpoch && current() &&
      !this.dataSyncState.running;
    await this.mainDataSyncViewModel.coordinateStartupSync({
      filesDir: this.filesDir, retry: retryFailed, aiAllowed: this.aiAccess.isAllowed(), isCurrent: canPrepare,
      calendarUnavailable: (): void => this.reloadDataManagerViewModels(),
      recover: (): Promise<boolean> => this.recoverSyncResources(),
      begin: (): number | null => this.beginMemoryOperation(retryFailed ? 'startup-retry' : 'startup',
        retryFailed ? '重试未完成的来源' : '每日自动更新', '仅处理已开启的邮件、日历和新增聊天'),
      run: async (operationEpoch: number, token: number): Promise<void> => {
          await this.mainDataSyncViewModel.executeStartupSync(operationEpoch, token, retryFailed, {
            filesDir: this.filesDir,
            config: (): DataManagerModelConfig => this.getDataManagerModelConfig(),
            aiAllowed: (): boolean => this.aiAccess.isAllowed(),
            onStage: (stage: string): void => { this.updateSyncProgress(operationEpoch, { stage: stage }); },
            onProgress: (value: DataManagerProgress, start: number, span: number): void => {
              this.updateStartupWorkProgress(operationEpoch, value, start, span);
            },
            onSourceProgress: (value: StartupSyncProgress): void => { this.updateStartupSourceProgress(operationEpoch, value); }
          }, {
            completed: (outcome): void => {
              let snapshot = this.mainDataSyncViewModel.commitStartupOutcome(operationEpoch, outcome);
              if (snapshot !== null) this.dataSyncState = snapshot;
            },
            failed: (error: Error): void => {
              let snapshot = this.mainDataSyncViewModel.recordStartupFailure(operationEpoch, error.message);
              if (snapshot !== null) this.dataSyncState = snapshot;
            }
          });
      },
      end: (epoch: number): void => {
        if (this.endMemoryOperation(epoch)) this.reloadDataManagerViewModels();
      }
    });
  }

  private updateStartupSourceProgress(epoch: number, value: StartupSyncProgress): void {
    let projection = this.mainDataSyncViewModel.recordStartupProgress(epoch, value);
    if (projection === null) return;
    this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot();
  }

  private updateStartupWorkProgress(epoch: number, value: DataManagerProgress, start: number = 0, span: number = 100): void {
    let snapshot = this.mainDataSyncViewModel.recordStartupWork(epoch, value, start, span, this.startupSourceSyncEnabled);
    if (snapshot !== null) this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot();
  }

  private startMemoryProgressTimer(reset: boolean = true): void {
    if (reset) this.memoryElapsedSeconds = 0;
    this.syncProgressTimer.start(reset, (elapsedSeconds: number): void => {
      this.memoryElapsedSeconds = elapsedSeconds;
      this.refreshModelActivities();
    });
  }

  private refreshModelActivities(): void {
    this.memoryModelActivities = this.mainDataManagerService.modelActivities(this.syncProgressTimer.startedAt);
  }

  private stopMemoryProgressTimer(): void {
    this.syncProgressTimer.stop();
  }

  private disableDailyStartupSync(): void {
    try {
      this.startupSyncSetting.disable(this.filesDir);
      this.updateSyncProgress(this.mainDataSyncViewModel.epoch,
        { message: '已关闭每日自动更新，当前项完成后停止。可到“我的 → 数据采集 → 每日自动更新”重新开启。' });
    } catch (e) { showToastSafely('关闭未保存，请重试'); }
  }

  private async offerCalendarConsent(generation: number): Promise<void> {
    let pageInstance = this.pageLifecycle.instance;
    let enable = await showCalendarConsentDialog(this.getUIContext(), (skip: boolean): void => {
      if (this.pageLifecycleState.visible && !this.pageLifecycle.disposed && generation === this.pageLifecycle.generation) {
        this.mainSourceSyncService.setCalendarConsentReminder(this.filesDir, skip);
      }
    });
    if (!enable || !this.pageLifecycleState.visible || this.pageLifecycle.disposed || generation !== this.pageLifecycle.generation) { return; }
    await this.mainSourceSyncService.requestCalendarAccess();
    if (this.pageLifecycle.disposed || pageInstance !== this.pageLifecycle.instance) return;
    this.mainSourceSyncService.enableCalendar(this.filesDir);
    // The startup coordinator performs the source-scoped daily update. Do not
    // turn calendar authorization into a full gallery/task memory sync.
  }

  private openCollectionReminderTask(): void {
    if (!this.pageLifecycleState.visible || this.filesDir.length === 0 || this.collectionReminderRequest.length === 0) { return; }
    if (!this.collectionReminder.hasPendingIntent(this.collectionReminderRequest)) {
      this.collectionReminder.clearRequest(this.collectionReminderRequest);
      return;
    }
    this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Summary).tab;
  }

  private resources(): PageResourcePort {
    return this.pageBundle.pageResources(this.chatBundle, this.recommendation, this.profileShareViewModel, {
      profileCancel: (): void => this.cancelProfileShareAnalysis(),
      homeCancel: (): void => this.invalidateHomeAi(),
      chatCancel: (): void => { this.cancelPlannerTest(); this.cancelCurrentCloudChat(); },
      chatDispose: (): void => {
        try { this.cancelPlannerTest(); } finally {
          try { this.mainChatRunState.dispose(); } finally { this.chatDisplay.dispose(); this.cloudThinking = false; }
        }
      },
      syncTimer: (): void => this.stopMemoryProgressTimer(), homeTimer: (): void => this.stopHomeRecommendationDateTimer(),
      report: (phase: string, name: string, error: Error): void => AppLogger.warnCause('PageLifecycle', phase + ' ' + name + ' failed', error)
    });
  }

  onPageHide(): void {
    this.homeStartup.hide();
    this.pageLifecycle.background((): void => {
      this.pageLifecycleState = this.pageLifecycle.viewSnapshot();
      this.mainAvatar.invalidate();
      if (this.homeAi.suggestionsLoading || this.homeAi.concernsLoading) this.homeStartup.resetAutoStart();
      this.pageWindow.invalidate();
    });
  }

  private onCurrentTabChanged(): void {
    this.pageLifecycle.tabChanged(this.currentTab, this.pageLifecycleState.visible, {
      cancelAgent: (): void => this.mainAgentViewModel.cancelActive(),
      refreshReadiness: (): void => { this.reloadCollectionSourceSyncReadiness(); },
      refreshAgents: (): void => this.refreshAgentOverviews(),
      refreshRecommendations: (): void => { this.refreshMomentRecommendations(); },
      clearSettingsOrigin: (): void => this.clearSettingsOrigin(),
      updateWindow: (): void => {
        let backgroundColor = this.currentPageBackgroundColor();
        let navigationBarColor = this.currentTab === MainTabIndex.Chat ? backgroundColor : '#FFFFFF';
        this.pageWindow.update(backgroundColor, navigationBarColor);
      }
    });
  }

  private onChatAppearanceChanged(): void {
    if (this.currentTab === MainTabIndex.Chat) {
      this.onCurrentTabChanged();
    }
  }

  private currentPageBackgroundColor(): string {
    return mainTabBackgroundColor(this.currentTab, this.chatSessionState.activeMessages.length > 0 || this.cloudThinking);
  }

  aboutToDisappear(): void {
    this.pageLifecycle.destroy((): void => {
      this.chatAttachments.invalidateSelection();
      this.pageLifecycleState = this.pageLifecycle.viewSnapshot();
      this.homeStartup.hide();
      this.homeStartup.resetConsent();
      this.mainAvatar.invalidate();
    });
  }

  private initializeStartupServices(): void {
    let callbacks: HomeStartupCallbacks = {
      isCurrent: this.pageLifecycle.foregroundGuard(),
      isAllowed: (): boolean => this.aiAccess.isAllowed(),
      ready: (): void => { this.maybeShowCalendarConsent(); },
      refreshSuggestions: (): Promise<void> => this.refreshHomeTaskSuggestions(false),
      refreshComfort: (): Promise<void> => this.refreshHomeComfortConcerns(false)
    };
    this.pageLifecycle.afterCleanup((): void => {
      this.homeStartup.start(callbacks).catch(() => {
        dataManagerWarn('Startup services initialization failed');
      });
    }).catch(() => {
      dataManagerWarn('Startup services initialization failed');
    });
  }

  private ensureAiServiceLogin(showPrompt: boolean = true): boolean {
    return this.aiAccess.ensure(showPrompt);
  }

  private onAiAccountSessionChanged(): void {
    let allowed = this.aiAccess.isAllowed();
    this.pageLifecycle.accountChanged(allowed, (): void => {
      if (!allowed) { this.homeStartup.resetAutoStart(); this.mainAvatar.invalidate(); }
    });
    if (allowed) {
      // 登录后补上此前静默跳过的首页生成，不恢复被拦截的消息或任务。
      this.initializeStartupServices();
      return;
    }
  }

  private async initializeProfileKnockShare(): Promise<void> {
    await this.profileKnockShareService.initialize(this.filesDir, {
      buildLocalProfile: (): ProfileShareEnvelope => this.buildProfileShareEnvelope(),
      onProfileReceived: async (event: ProfileShareReceivedEvent): Promise<void> => {
        await this.handleProfileShareReceived(event);
      },
      onLog: (message: string): void => {
        this.appendCloudLog('[一碰分享] ' + message);
      }
    });
  }

  private buildProfileShareEnvelope(): ProfileShareEnvelope {
    let input: ProfileShareSnapshotInput = {
      homeProfile: this.homeData.home,
      sessions: this.chatSessionState.sessions,
      activeSessionId: this.chatSessionState.activeSessionId,
      activeMessages: this.chatSessionState.activeMessages
    };
    return this.profileShareViewModel.buildEnvelope(input);
  }

  private createProfileShareCloudSession(title: string): ChatSessionRecord | null {
    let result = this.chatBundle.sessions.createNamed(CHAT_MODE_CLOUD_AGENT, title);
    this.applyChatSessionViewState(result.state);
    return result.session;
  }

  private async handleProfileShareReceived(event: ProfileShareReceivedEvent): Promise<void> {
    let actions: ProfileShareReceiveActions = {
      openChat: (): void => { this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Chat).tab; },
      createSession: (title: string): string => {
        let session = this.createProfileShareCloudSession(title);
        return session === null ? '' : session.id;
      },
      append: (sessionId: string, message: ChatMessage): void => this.appendChatMessageToExactSession(sessionId, message),
      plannerReady: (): boolean => this.isCloudPlannerConfigReady(),
      update: (sessionId: string, messageId: string, content: string): void =>
        this.updateChatMessageContentForSession(sessionId, messageId, content),
      localProfile: (): string => {
        let localProfile = this.buildProfileShareEnvelope().profileText;
        if (!this.ensureAiServiceLogin()) throw new Error(AI_LOGIN_REQUIRED_MESSAGE);
        return localProfile;
      },
      log: (message: string): void => this.appendCloudLog(message)
    };
    await this.profileShareViewModel.receive(event, actions);
  }

  private cancelProfileShareAnalysis(): void {
    this.profileShareViewModel.cancel();
  }

  private isCloudConfigReady(): boolean {
    return this.modelBundle.chatReady();
  }

  private isCloudPlannerConfigReady(): boolean {
    return this.modelBundle.plannerReady();
  }

  async testCloudPlanner() {
    if (!this.ensureAiServiceLogin()) {
      return;
    }
    if (!this.isCloudPlannerConfigReady()) {
      this.appendCloudLog('配置不完整：请先填写 Planner 服务地址和 API Key。', true);
      return;
    }
    if (this.cloudThinking) return;
    this.appendCloudLog(`测试 Planner：${this.modelBundle.plannerEndpoint()}`, true);
    await this.plannerTest.run((busy: boolean): void => {
      this.chatDisplay.setPlannerBusy(busy); this.cloudThinking = this.chatDisplay.isBusy();
    },
      (result: string, failed: boolean): void => this.appendCloudLog(failed ? 'Planner 连接失败：' + result :
        'Planner 测试返回：\n' + result));
  }

  private cancelPlannerTest(): void {
    if (!this.plannerTest.isRunning()) return;
    this.plannerTest.cancel();
    this.chatDisplay.setPlannerBusy(false);
    this.cloudThinking = this.chatDisplay.isBusy();
  }

  // A result synchronized after a restart also becomes visible to the next
  // Agent turn. Do not automatically rerun the original user instruction.
  cancelCurrentCloudChat(): void {
    if (!this.mainChatRunState.requestCancel()) {
      return;
    }
    this.appendCloudLog('ReAct 云端聊天取消：已中断当前 HTTP 请求。');
  }

  async runCloudPlannerOnce(voiceMetadata?: ChatVoiceMetadata) {
    if (this.plannerTest.isRunning()) return;
    if (!this.ensureAiServiceLogin()) {
      return;
    }
    if (!this.isCloudConfigReady()) {
      this.appendCloudLog('配置不完整：请先填写 Planner / Decider 的服务地址和 API Key。');
      return;
    }
    await this.mainChat.send((): string => this.cloudUserInput, this.cloudPendingChatImageUris,
      (): boolean => this.chatDeepThinkingEnabled, {
      publishSession: (state: ChatSessionViewState): void => this.applyChatSessionViewState(state),
      onAccepted: (): void => {
        this.cloudUserInput = chatInputAfterAcceptedSend(this.cloudUserInput, true);
        this.clearActivePendingChatImageUris();
      },
      onBusy: (busy: boolean): void => {
        this.chatDisplay.setChatBusy(busy); this.cloudThinking = this.chatDisplay.isBusy();
      },
      onError: (error: Error): void => showToastSafely(error.message, 2000),
      log: (message: string): void => this.appendCloudLog(message)
    }, voiceMetadata);
  }

  private invalidateHomeAi(): void {
    this.mainHomeViewModel.invalidateAi();
  }

  private async refreshHomeTaskSuggestions(showFailureToast: boolean): Promise<void> {
    if (!this.ensureAiServiceLogin(showFailureToast)) {
      return;
    }
    let generation = this.mainHomeViewModel.currentAiGeneration();
    try {
      let suggestions = await this.mainHomeViewModel.runCurrentSuggestionRefresh(this.homeData.home.domains,
        (items: HomeTaskSuggestion[]): void => {
          this.homeAi = this.mainHomeViewModel.aiSnapshot();
        }, (state: HomeComfortRefreshState): void => {
          this.homeAi = this.mainHomeViewModel.aiSnapshot();
        });
      if (suggestions === null || !this.mainHomeViewModel.acceptsAiResult(generation)) return;
      AppLogger.info('HomeSuggestion', 'generated suggestions count=' + suggestions.length.toString());
    } catch (e) {
      if (!this.mainHomeViewModel.acceptsAiResult(generation)) return;
      let err = e as Error;
      AppLogger.errorCause('HomeSuggestion', 'generate suggestions failed', err);
      if (showFailureToast) {
        showToastSafely(this.homeAi.suggestionError, 2000);
      }
    }
  }

  private async refreshHomeComfortConcerns(showFailureToast: boolean): Promise<void> {
    if (!this.ensureAiServiceLogin(showFailureToast)) {
      return;
    }
    let generation = this.mainHomeViewModel.currentAiGeneration();
    try {
      let result = await this.mainHomeViewModel.runCurrentComfortRefresh(this.filesDir, showFailureToast,
        (cached: HomeComfortConcern[]): void => {
        this.homeAi = this.mainHomeViewModel.aiSnapshot();
      }, (result: HomeComfortRefreshResult): void => {
        this.homeAi = this.mainHomeViewModel.aiSnapshot();
      }, (state: HomeComfortRefreshState): void => {
        this.homeAi = this.mainHomeViewModel.aiSnapshot();
      });
      if (result === null || !this.mainHomeViewModel.acceptsAiResult(generation)) return;
      AppLogger.info('HomeComfort', 'concerns source=' + result.source + ' recentChatEvents=' + result.eventCount.toString());
    } catch (e) {
      if (!this.mainHomeViewModel.acceptsAiResult(generation)) return;
      let err = e as Error;
      AppLogger.errorCause('HomeComfort', 'generate concerns failed', err);
      if (err instanceof HomeComfortReadError) {
        showToastSafely(err.message, 2500);
      } else {
        showToastSafely(showFailureToast ? this.homeAi.concernError : '解闷内容读取失败，请稍后重试', 2500);
      }
    }
  }

  private async sendHomeComfortMessage(concern: HomeComfortConcern,
    history: HomeComfortChatMessage[]): Promise<string> {
    if (!this.ensureAiServiceLogin()) {
      throw new Error(AI_LOGIN_REQUIRED_MESSAGE);
    }
    let result: HomeComfortChatResult;
    try {
      result = await this.mainHomeViewModel.replyToCurrentConcern(concern, history);
    } catch (error) {
      if (error instanceof HomeComfortReadError) showToastSafely((error as Error).message, 2500);
      throw error as Error;
    }
    AppLogger.info('HomeComfort', 'chat reply generated chars=' + result.reply.length.toString() +
      ', contextMessages=' + result.contextMessageCount.toString());
    return result.reply;
  }

  private setHomeRecommendationCompleted(id: string, completed: boolean): void {
    let profile = this.mainHomeViewModel.setRecommendationCompleted(id, completed);
    if (profile !== null) this.publishHomeProjection();
  }

  private clearCloudDebugImage(): void {
    this.cloudDebugImagePath = '';
  }

  // 将 ASCII tab 资源名映射到静态 $r 引用，避免直接引用中文资源文件名。
  private tabIconResource(icon: string): Resource {
    if (icon === 'tab_home') {
      return $r('app.media.tab_home');
    }
    if (icon === 'tab_summary') {
      return $r('app.media.tab_summary');
    }
    if (icon === 'tab_chat') {
      return $r('app.media.tab_chat');
    }
    if (icon === 'tab_task') {
      return $r('app.media.tab_task');
    }
    if (icon === 'tab_agents') {
      return $r('app.media.tab_agents');
    }
    if (icon === 'tab_mine') {
      return $r('app.media.tab_mine');
    }
    return $r('app.media.tab_home');
  }

  private mainTabBottomInset(): number {
    return this.floatingMainTabsEnabled ? FLOATING_MAIN_TABS_INSET : 0;
  }

  private tabBarStyle(index: MainTabIndex): BottomTabBarStyle {
    return BottomTabBarStyle.of(this.tabIconResource(mainTabIcon(index)), mainTabLabel(index))
      .layoutMode(LayoutMode.VERTICAL)
      .labelStyle({
        font: { size: 12, weight: FontWeight.Medium },
        selectedColor: AppTheme.text('#5B5CE2'),
        unselectedColor: AppTheme.text('#747B87'),
        maxLines: 1
      })
      .iconStyle({ selectedColor: AppTheme.text('#5B5CE2'), unselectedColor: AppTheme.text('#747B87') })
      .padding({ left: 2, right: 2, top: 6, bottom: 6 });
  }

  @Builder DataManagerProgressOverlay() {
    if (this.dataSyncState.running || this.dataSyncState.failed) {
      Stack({ alignContent: Alignment.Center }) {
        Column() {
          Text(this.dataSyncState.progress.stage)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.text('#151A28'))
            .maxLines(1)
          Progress({ value: this.dataSyncState.progress.percent, total: 100, type: ProgressType.Linear })
            .width('100%')
            .height(8)
            .color(AppTheme.text(this.dataSyncState.failed ? '#D94F4F' : '#4F68FF'))
            .backgroundColor(AppTheme.background('#E7EBF5'))
            .margin({ top: 18 })
          Row() {
            if (this.dataSyncState.startupRunning) {
              LoadingProgress().width(18).height(18).color(AppTheme.text('#4F68FF')).margin({ right: 8 })
            }
            Text(this.dataSyncState.failed ? '等待重试' : this.dataSyncState.startupRunning ? '阶段进度 ' + Math.round(this.dataSyncState.progress.percent) + '%' :
              (this.dataSyncState.progress.total > 0 ?
                `${this.dataSyncState.progress.current}/${this.dataSyncState.progress.total}` : '正在处理…'))
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.text('#4F68FF'))
          }
          .width('100%')
          .margin({ top: 10 })
          if (this.dataSyncState.startupRunning) {
            Text('已处理 ' + this.dataSyncState.startupCompleted + '/' + this.dataSyncState.startupTotal + ' 项 · 已用时 ' + this.memoryElapsedSeconds + ' 秒')
              .fontSize(12).fontColor(AppTheme.text('#657086')).width('100%').margin({ top: 8 })
            if (this.dataSyncState.progress.total > 0) {
              Text('当前步骤 ' + this.dataSyncState.progress.current + '/' + this.dataSyncState.progress.total)
                .fontSize(12).fontColor(AppTheme.text('#657086')).width('100%').margin({ top: 6 })
            }
          } else {
            Text('已用时 ' + this.memoryElapsedSeconds + ' 秒').fontSize(12)
              .fontColor(AppTheme.text('#657086')).width('100%').margin({ top: 8 })
          }
          if (this.dataSyncState.progress.message.length > 0) {
            Text(this.dataSyncState.progress.message)
              .fontSize(14)
              .fontColor(AppTheme.text(this.dataSyncState.failed ? '#B63E3E' : '#657086'))
              .maxLines(8)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              .margin({ top: 12 })
          }
          if (this.memoryModelActivities.length > 0) {
            ModelStreamActivityPanel({ activities: this.memoryModelActivities, debugEnabled: this.debugEnabled })
              .margin({ top: 12 })
          }
          if (this.dataSyncState.startupRunning && this.dataSyncState.kind === 'startup') {
            Button(this.startupSourceSyncEnabled ? '关闭每日自动更新' : '已关闭，当前项完成后停止')
              .fontSize(14).width('100%').height(42).margin({ top: 18 })
              .backgroundColor(AppTheme.background('#E7EBF5')).fontColor(AppTheme.text('#414D65'))
              .enabled(this.startupSourceSyncEnabled).onClick(() => { this.disableDailyStartupSync(); })
            Text('可在“我的 → 数据采集”中调整；关闭不影响手动同步。')
              .fontSize(12).fontColor(AppTheme.text('#657086')).width('100%').margin({ top: 8 })
          }
          if (this.dataSyncState.failed && !this.dataSyncState.running) {
            Text('已保存的处理结果会保留，可重新同步继续整理。')
              .fontSize(12)
              .fontColor(AppTheme.text('#657086'))
              .width('100%')
              .margin({ top: 10 })
            Row() {
              Button('关闭')
                .layoutWeight(1)
                .backgroundColor(AppTheme.background('#E7EBF5'))
                .fontColor(AppTheme.text('#414D65'))
                .onClick(() => {
                  this.dataSyncState = this.mainDataSyncViewModel.setFailed(false);
                })
              Button('重新同步')
                .layoutWeight(1)
                .margin({ left: 12 })
                .backgroundColor(AppTheme.filledBackground('#4F68FF'))
                .fontColor(AppTheme.text(Color.White))
                .onClick(() => {
                  this.dataSyncState = this.mainDataSyncViewModel.setFailed(false);
                  this.retryMemoryOperation().catch((e: Error) => {
                    dataManagerError('retry refreshDataManager failed: ' + e.message);
                  });
                })
            }
            .width('100%')
            .margin({ top: 18 })
          }
        }
        .width('78%')
        .padding({ left: 22, right: 22, top: 24, bottom: 22 })
        .backgroundColor(AppTheme.background('#FFFFFFFF'))
        .borderRadius(18)
        .shadow({ radius: 22, color: AppTheme.shadow('#33000000'), offsetX: 0, offsetY: 8 })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.background('#66000000'))
      .zIndex(99)
      .onClick(() => {})
    }
  }

  @Builder SyncReminderOverlay() {
    if (this.syncReminderState.visible) {
      Stack({ alignContent: Alignment.Center }) {
        Column() {
          Text('有新记录待同步')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.text('#20263A'))
            .width('100%')
          Text('发现了尚未整理的新记录。现在同步，更新汇总和聊天记忆吗？')
            .fontSize(14)
            .lineHeight(22)
            .fontColor(AppTheme.text('#555D70'))
            .width('100%')
            .maxLines(4)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 12 })
          Row({ space: 10 }) {
            Button('暂时不用')
              .layoutWeight(1)
              .height(42)
              .fontSize(14)
              .fontColor(AppTheme.text('#4F68FF'))
              .backgroundColor(AppTheme.background('#EEF1FF'))
              .borderRadius(13)
              .onClick(() => { this.dismissSyncReminder(false); })
            Button('立即同步')
              .layoutWeight(1)
              .height(42)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.text(Color.White))
              .backgroundColor(AppTheme.filledBackground('#4F68FF'))
              .borderRadius(13)
              .onClick(() => { this.dismissSyncReminder(true); })
          }
          .width('100%')
          .margin({ top: 20 })
          Row() {
            Blank().layoutWeight(1)
            Row({ space: 7 }) {
              Stack({ alignContent: Alignment.Center }) {
                if (this.syncReminderState.dontRemindAgain) {
                  Row()
                    .width(9)
                    .height(9)
                    .backgroundColor(AppTheme.background('#4F68FF'))
                    .borderRadius(5)
                }
              }
              .width(19)
              .height(19)
              .borderRadius(10)
              .border({ width: 2, color: AppTheme.border(this.syncReminderState.dontRemindAgain ? '#4F68FF' : '#A7AEBC') })
              Text('不再提醒')
                .fontSize(12)
                .fontColor(AppTheme.text('#687083'))
            }
            .padding({ left: 6, right: 2, top: 6, bottom: 2 })
            .onClick(() => { this.toggleSyncReminderSuppressed(); })
          }
          .width('100%')
          .margin({ top: 10 })
        }
        .width('86%')
        .padding({ left: 22, right: 22, top: 24, bottom: 18 })
        .backgroundColor(AppTheme.background(Color.White))
        .borderRadius(22)
        .shadow({ radius: 24, color: AppTheme.shadow('#33000000'), offsetX: 0, offsetY: 8 })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.background('#73000000'))
      .zIndex(130)
      .onClick(() => {})
    }
  }

  @Builder MainTabContents() {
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
        profile: this.homeData.home,
        taskSuggestions: this.homeAi.suggestions,
        taskSuggestionsLoading: this.homeAi.suggestionsLoading,
        taskSuggestionError: this.homeAi.suggestionError,
        onRefreshTaskSuggestions: async (): Promise<void> => {
          await this.refreshHomeTaskSuggestions(true);
        },
        onOpenTasks: (): void => {
          this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Summary).tab;
        },
        comfortConcerns: this.homeAi.concerns,
        comfortConcernsLoading: this.homeAi.concernsLoading,
        comfortConcernError: this.homeAi.concernError,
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
        avatarVersions: this.homeData.avatarVersions,
        onGenerateAvatar: async (mode: AvatarGenerationMode, sourceImage: string) => {
          await this.generateHomeAvatar(mode, sourceImage);
        },
        onSaveAvatarReferencePhoto: async (sourceImage: string): Promise<string> => {
          return await this.saveHomeAvatarReferencePhoto(sourceImage);
        },
        momentRecommendations: this.momentRecommendations,
        onMomentFeedback: (poolItemId: string, kind: string): void => {
          this.onMomentRecommendationFeedback(poolItemId, kind);
        }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabBarStyle(MainTabIndex.Home))
    TabContent() {
      CollectionPage({
        collectionModule: $collectionModule,
        viewModels: this.homeData.collections,
        refreshing: this.dataSyncState.running,
        calendarSourceSyncReady: this.dataSyncState.calendarReady,
        mailSourceSyncReady: this.dataSyncState.mailReady,
        sourceSyncPending: this.dataSyncState.sourcePending,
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
        chatMode: this.chatSessionState.mode,
        cloudUserInput: this.cloudUserInput,
        onInputChange: (value: string): void => { this.cloudUserInput = value; },
        chatDeepThinkingEnabled: $chatDeepThinkingEnabled,
        cloudOutput: this.cloudOutput,
        cloudDebugImagePath: this.cloudDebugImagePath,
        cloudThinking: this.cloudThinking,
        sessions: this.chatSessionState.sessions,
        activeSessionId: this.chatSessionState.activeSessionId,
        messages: this.chatMessagesForDisplay(),
        pendingImageAttachmentUris: this.activePendingChatImageUris(),
        sessionDrawerOpen: this.chatSessionDrawerOpen,
        restoringLocalSession: this.restoringLocalSession,
        voiceStatus: this.voiceSnapshot.status,
        voicePartialTranscript: this.voiceSnapshot.transcript,
        voiceActiveMessageId: this.voiceSnapshot.activeMessageId,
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
        onSubmitCloudTask: async () => { await this.runCloudPlannerOnce(); },
        onTakePhotoAttachment: async () => { await this.takeChatImageAttachment(); },
        onPickImageAttachment: async () => { await this.pickChatAlbumImageAttachment(); },
        onClearImageAttachment: () => { this.clearActivePendingChatImageUris(); },
        onClearCloudDebugImage: () => { this.clearCloudDebugImage(); },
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
      AgentsPage({
        overviews: this.agentOverviews,
        isActive: this.pageLifecycleState.visible && this.currentTab === MainTabIndex.Agents,
        initialAgentId: this.agentRouteTargetId,
        navigationBottomInset: this.mainTabBottomInset(),
        loadDetail: (agentId: string): AgentDetail => {
          return this.mainAgentViewModel.detail(agentId);
        },
        loadChatHistory: async (agentId: string): Promise<AgentChatTurn[]> => {
          return await this.mainAgentViewModel.history(agentId);
        },
        clearChat: async (agentId: string): Promise<void> => { await this.mainAgentViewModel.clear(agentId); },
        pickImages: (maxCount: number): Promise<string[]> => {
          return this.mainAgentViewModel.pickImages(maxCount);
        },
        sendChat: (agentId: string, text: string, imageUris: string[]): Promise<string> => {
          return this.mainAgentViewModel.send(agentId, text, imageUris);
        }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabBarStyle(MainTabIndex.Agents))
    TabContent() {
      SettingsCenterPage({
        calendarSourceSyncReady: this.dataSyncState.calendarReady,
        mailSourceSyncReady: this.dataSyncState.mailReady,
        sourceSyncPending: this.dataSyncState.sourcePending,
        onQuickSyncCalendar: (): void => { this.syncCollectionSource('calendar'); },
        onQuickSyncMail: (): void => { this.syncCollectionSource('mail'); },
        onBackRequest: (): boolean => { return this.navigateSettingsBack(); },
        onMailChanged: (): void => { this.reloadDataManagerViewModels(); },
        onSyncMail: async (): Promise<void> => { await this.syncMailReminders(); },
        calendarMemoryRefreshing: this.dataSyncState.running,
        onReadCalendarMemory: async (): Promise<void> => { await this.syncCalendarMemory(true); },
        onSyncCalendarMemory: async (): Promise<void> => {
          this.reloadDataManagerViewModels();
          await this.syncCalendarMemory();
        },
        autoConfirm: $autoConfirm,
        cloudAutoConfirm: $cloudAutoConfirm,
        selectedSectionId: this.settingsSelection.section,
        scrollTarget: this.settingsSelection.scrollTarget,
        onSelectSection: (section: number): void => { this.settingsSelection = this.settingsNavigation.selectSection(section); },
        onScrollTargetChange: (target: number): void => { this.settingsSelection = this.settingsNavigation.setScrollTarget(target); },
        cloudOutput: $cloudOutput,
        onTestCloudPlanner: async () => { await this.testCloudPlanner(); }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabBarStyle(MainTabIndex.Mine))
  }

  build() {
    Stack() {
      if (this.shouldDisplayFirstLaunchOnboarding()) {
        FirstLaunchOnboarding({
          onComplete: () => {
            this.completeFirstLaunchOnboarding();
          }
        })
      } else {
        FloatingMainTabs({
          selectedIndex: this.currentTab,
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
  }
}
