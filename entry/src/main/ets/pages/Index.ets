import { AppTheme } from '../utils/AppTheme';
import { MealDraft, MealRecord, localMealDate } from '../domain/health/MealModels';
import { WeightSaveInput, WeightRecord } from '../domain/health/WeightModels';
import { HealthReport, ReportPeriodType } from '../domain/health/HealthReport';
import type { DailyNutritionAnalysis } from '../domain/health/DailyNutritionAnalysis';
import { DuplicateRecordHost } from '../components/DuplicateRecordHost';
import { AgentOperationCancelledError } from '../domain/agent/AgentOperationCancelledError';
import { ChatSessionActions } from '../services/chat/ChatSessionActions';
import { ChatVoiceActions } from '../services/chat/ChatVoiceActions';
import { ChatAttachmentActions } from '../services/chat/ChatAttachmentActions';
import { ChatConversationActions } from '../services/chat/ChatConversationActions';
import { PageBootstrapPort } from '../ports/home/PageBootstrapPort';
import { SYNC_REMINDER_SUPPRESSED_KEY, SYNC_REMINDER_FIRST_OPENED_AT_KEY } from '../ports/platform/MainPageStorageKeys';
import { ModelStreamActivity } from '../domain/data/ModelStreamActivity';
import { DataManagerProgressOverlay, SyncReminderOverlay } from '../components/SyncOverlays';
import { SyncCancelledError } from '../domain/data/SyncCancelledError';
import { StartupSyncProgress,
  STARTUP_SOURCE_SYNC_ENABLED_KEY } from '../ports/data/StartupSyncPort';
import { SourceReadinessSnapshot } from '../ports/data/SourceReadinessPort';
import { showCalendarConsentDialog } from '../components/CalendarConsentDialog';
import { COLLECTION_REMINDER_REQUEST_KEY, CollectionReminderPort } from '../ports/data/CollectionReminderPort';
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
  ChatSessionSummary,
  createChatMessage,
  CHAT_MESSAGE_KIND_CHAT
} from './chat/ChatSessionTypes';
import { ChatDisplayViewModel } from '../services/chat/ChatMessageProjection';
import { HomeStartupCallbacks, HomeStartupViewModel } from '../services/home/HomeStartupViewModel';
import { MainPageViewModel } from '../services/home/MainPageViewModel';
import { MainPageLifecycleSnapshot } from '../services/home/MainPageLifecycleViewModel';
import { PageResourcePort } from '../ports/home/PageResourcePort';
import { MainSettingsNavigationViewModel, SettingsSelectionSnapshot } from '../services/settings/MainSettingsNavigationViewModel';
import { SettingsPageActions } from '../services/settings/SettingsPageActions';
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
import { HomeComfortChatMessage, HomeComfortConcern } from './home/HomeEmotionalSupport';
import { HomeComfortChatStore } from './home/HomeComfortChatStore';
import { mainTabBackgroundColor, MainTabIndex } from './main/MainTabConfig';
import { FloatingMainTabs, supportsFloatingMainTabs } from './main/FloatingMainTabs';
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
import { HomeDomainViewModel } from '../domain/home/HomeModels';
import { DataManagerModelConfig, DataManagerProgress } from '../domain/data/SyncTypes';
import { MainAgentViewModel } from '../services/agent/MainAgentViewModel';
import { PlannerTestViewModel } from '../services/chat/PlannerTestViewModel';
import { MainChatViewModel } from '../services/chat/MainChatViewModel';
import { PageDialogService } from '../utils/PageDialogService';
import { MainAvatarViewModel } from '../services/avatar/MainAvatarViewModel';
import { AvatarPageActions } from '../services/avatar/AvatarPageActions';
import { ChatAttachmentViewModel } from '../services/chat/ChatAttachmentViewModel';
import { MainDataLifecyclePort } from '../ports/data/MainDataLifecyclePort';
import { SourceSyncPort } from '../ports/data/SourceSyncPort';
import { DataSyncProgressSnapshot } from '../ports/data/DataSyncProgressPort';
import { ManualSyncOutcomeSnapshot } from '../ports/data/DataSyncOutcomePort';
import { DataSyncLifecycleCallbacks } from '../ports/data/DataSyncLifecyclePort';
import { AvatarForegroundViewModel } from '../services/avatar/AvatarForegroundViewModel';
import { HomeAiSnapshot, MainHomeViewModel } from '../services/home/MainHomeViewModel';
import { HomePageActions } from '../services/home/HomePageActions';
import { HomeDataPageActions, HomeDataInitializerPort } from '../services/home/HomeDataPageActions';
import { MainTabPresentationActions } from '../services/home/MainTabPresentationActions';
import { MainChatBundle, MainCompositionRoot, MainDataBundle, MainModelBundle, MainPageBundle, MainPageDependencies } from '../composition/MainCompositionRoot';
import { SyncProgressTimer } from '../services/data/SyncProgressTimer';
import { SyncProgressActions } from '../services/data/SyncProgressActions';
import { DataSyncViewSnapshot, MainDataSyncViewModel, SyncProgressUpdate } from '../services/home/MainDataSyncViewModel';
import { StartupSyncSettingViewModel } from '../services/data/StartupSyncSettingViewModel';
import { StartupSyncActions } from '../services/data/StartupSyncActions';
import { DataManagerPageActions } from '../services/data/DataManagerPageActions';
import { SourceSyncPageActions } from '../services/data/SourceSyncPageActions';
import { SyncReminderViewModel, SyncReminderViewSnapshot } from '../services/data/SyncReminderViewModel';
import { ProfileShareSnapshotInput } from '../ports/share/ProfileShareSnapshotPort';
import { ProfileShareViewModel } from '../services/share/ProfileShareViewModel';
import { ProfileShareActions } from '../services/share/ProfileShareActions';
import { AgentNavigationActions } from '../services/agent/AgentNavigationActions';
import { MobileCapability } from '../capabilities/mobile/MobileCapability';
import { TaskControlOverlay } from '../services/agent/TaskControlOverlay';
import { ActiveTaskInfo } from '../agent-core/task/TaskManager';
import { TaskPage } from './task/TaskPage';
import { WorkflowCancellation } from '../utils/WorkflowCancellation';
import { WorkflowTask } from '../utils/WorkflowTypes';
import {
  PhoneGuiTaskRequest,
  PhoneGuiTaskRunResult
} from '../agents/phone/PhoneGuiTaskTool';
import { ShareImageNavigationPort, PENDING_SHARE_IMAGE_REQUEST_KEY,
  SHARE_MEMORY_SAVE_REQUEST_KEY } from '../ports/share/ShareImageNavigationPort';
import { AGENT_MESSAGE_REQUEST_KEY, AGENT_ROUTE_REQUEST_KEY } from '../ports/agent/AgentRoutePort';
import { TRAVEL_PLAN_CHANGE_KEY } from '../ports/travel/TravelPlanPort';
import type { TravelPlanRouteParams } from '../ports/travel/TravelPlanPort';
import { TravelPlanningBridge } from '../adapters/agent/TravelPlanningBridge';
import { TravelChatEntry } from '../services/travel/TravelChatEntry';
import type { TravelJourneyView } from '../domain/travel/TravelJourneyView';
import type { TravelJourneyChatAction } from './home/HomeTravelSection';
import { AgentRouteViewModel } from '../services/agent/AgentRouteViewModel';
import { AgentPageActions } from '../services/agent/AgentPageActions';
import {
  AgentChatTurn,
  AgentDetail,
  AgentOverview
} from '../services/agent/AgentTypes';
import { AgentsPage } from './agents/AgentsPage';
import { MainRecommendationViewModel } from '../services/recommend/MainRecommendationViewModel';
import { RecommendationPageActions } from '../services/recommend/RecommendationPageActions';
import { RecPoolItem, REC_FEEDBACK_USEFUL } from '../recommend/RecTypes';
import { buildChatActionCardBlock, latestChatActionCardAgent } from '../domain/chat/ChatActionCard';
import { mealSavedInFacts } from '../agents/health/HealthMealTools';
import { DesktopCardBridge, DESKTOP_CARD_INTENT_KEY } from '../adapters/card/DesktopCardBridge';
import { DesktopCardPublisher } from '../adapters/card/DesktopCardPublisher';
import { RecStore } from '../recommend/RecStore';
import { recTimeSlotOf } from '../recommend/RecTime';
import { HealthMealService } from '../services/health/HealthMealService';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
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

// 手打确认的确定性判定：最近有带来源的卡片，且输入是确认/记录类动作 → 直达卡片所属智能体。
// 带图片的输入不走直达（主 Agent 需要先看图）；不命中的自由文本仍走原 LLM 路由。
const CHAT_CONFIRMATION_PATTERN: RegExp = /^(确认|好的?|可以|是的|对[，,。！!]?$|嗯|行|要|记录|帮我记录|请记录|就按|按.{1,12}算|重试|重新记录)/;
const CHAT_MEAL_RECORD_PATTERN: RegExp = /记录|记一下|记一餐|save_meal/;
/** 首页旅程区操作结果的提示停留时长（毫秒）。 */
const TRAVEL_TOAST_DURATION_MS: number = 2200;

@Entry
@Component
struct Index {
  @StorageProp(AGENT_ROUTE_REQUEST_KEY) @Watch('onAgentRouteRequestChanged')
  private agentRouteRequest: string = '';
  // 首页旅程区：从旅游规划服务读取，攻略数据变化后自动刷新。
  @StorageProp(AGENT_MESSAGE_REQUEST_KEY) private agentMessageRequest: string = '';
  @State travelJourneys: TravelJourneyView[] = [];
  @State travelJourneysLoading: boolean = false;
  @State travelJourneyError: string = '';
  @StorageLink(TRAVEL_PLAN_CHANGE_KEY) @Watch('onTravelPlansChanged') private travelPlanChangeRevision: number = 0;
  @State autoConfirm: boolean = true;
  @StorageLink(FIRST_LAUNCH_ONBOARDING_STORAGE_KEY) firstLaunchOnboardingVersion: string = '';
  @StorageLink(SYNC_REMINDER_SUPPRESSED_KEY) syncReminderSuppressed: boolean = false;
  @StorageLink(SYNC_REMINDER_FIRST_OPENED_AT_KEY) syncReminderFirstOpenedAt: string = '';
  @State syncReminderState: SyncReminderViewSnapshot = { visible: false, dontRemindAgain: false };
  @State @Watch('onCurrentTabChanged') currentTab: number = 0;
  private readonly floatingMainTabsEnabled: boolean = supportsFloatingMainTabs();
  private readonly tabPresentation: MainTabPresentationActions = MainCompositionRoot.createTabPresentation(this.floatingMainTabsEnabled);
  @State private pageLifecycleState: MainPageLifecycleSnapshot = { visible: false };
  @StorageProp(DEBUG_ENABLED_STORAGE_KEY) @Watch('onDebugEnabledChanged') private debugEnabled: boolean = false;
  @StorageProp(DESKTOP_CARD_INTENT_KEY) @Watch('onDesktopCardIntentChanged') private desktopCardIntent: string = '';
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
  private readonly settingsActions: SettingsPageActions = MainCompositionRoot.createSettingsActions(this.settingsNavigation);
  private readonly syncProgressTimer: SyncProgressTimer = this.pageBundle.syncProgressTimer;
  private readonly imageEncoder: ImageEncodingPort = this.pageBundle.imageEncoder;
  private readonly shareImageNavigation: ShareImageNavigationPort = this.pageBundle.shareImageNavigation;
  private readonly modelBundle: MainModelBundle = this.pageBundle.model;
  private readonly plannerTest: PlannerTestViewModel = this.pageBundle.plannerTest;
  private readonly dataBundle: MainDataBundle = this.pageBundle.data;
  private readonly mainDataManagerService: MainDataLifecyclePort = this.dataBundle.dataManager;
  private readonly dataManagerActions: DataManagerPageActions = MainCompositionRoot.createDataManagerPageActions(this.mainDataManagerService);
  private readonly syncProgressActions: SyncProgressActions = new SyncProgressActions(this.syncProgressTimer,
    this.mainDataManagerService, { publishElapsed: (seconds: number): void => { this.memoryElapsedSeconds = seconds; },
      publishActivities: (activities: ModelStreamActivity[]): void => { this.memoryModelActivities = activities; } });
  private readonly mainHomeViewModel: MainHomeViewModel = this.dataBundle.home;
  private readonly homeActions: HomePageActions = MainCompositionRoot.createHomePageActions(this.mainHomeViewModel, {
    filesDir: (): string => this.filesDir,
    domains: (): HomeDomainViewModel[] => this.homeData.home.domains,
    showFailureToast: (message: string, duration: number): void => showToastSafely(message, duration),
    logError: (scope: string, error: Error): void => AppLogger.errorCause(scope, 'home action failed', error),
    publishAi: (snapshot: HomeAiSnapshot): void => { this.homeAi = snapshot; this.publishDesktopCard(); },
    log: (message: string): void => AppLogger.info('Home', message),
    publishProfile: (): void => this.publishHomeProjection(),
    applyAvatar: (avatar: AvatarHomeViewModel): void => {
      this.mainHomeViewModel.applyAvatar(avatar, this.homeData.home);
      this.publishHomeProjection();
    }
  });
  private readonly mainDataSyncViewModel: MainDataSyncViewModel = this.dataBundle.syncViewModel;
  private readonly mainSourceSyncService: SourceSyncPort = this.dataBundle.sourceSync;
  private readonly sourceSyncActions: SourceSyncPageActions = MainCompositionRoot.createSourceSyncActions(this.mainSourceSyncService);
  private readonly startupSyncSetting: StartupSyncSettingViewModel = this.pageBundle.startupSyncSetting;
  private readonly startupSyncActions: StartupSyncActions = MainCompositionRoot.createStartupSyncActions(this.startupSyncSetting, {
    filesDir: (): string => this.filesDir,
    updateMessage: (message: string): void => this.updateSyncProgress(this.mainDataSyncViewModel.epoch, { message: message }),
    failure: (): void => showToastSafely('关闭未保存，请重试')
  });
  private readonly pageDependencies: MainPageDependencies = this.pageBundle.dependencies;
  private readonly pageBootstrap: PageBootstrapPort = this.pageBundle.pageBootstrap;
  private readonly pageWindow: PageWindowViewModel = this.pageBundle.pageWindow;
  private readonly mainSettings: MainSettingsPort = this.pageBundle.mainSettings;
  private readonly aiAccess: AiAccessPort = this.pageBundle.aiAccess;
  @State taskScene: number = 0;
  @State private taskConfigViewOpen: boolean = false;
  // 手机能力的统一入口：聊天工具、首页执行面板、任务页采集、手机 HDC 连接测试都经 Harness 的 TaskManager 执行。
  // 时限、取消、设备锁和任务级审计只在 TaskManager 一处；日志进聊天调试日志。
  private readonly mobileCapability: MobileCapability = MainCompositionRoot.createMobileCapability({
    context: (): common.UIAbilityContext => getContext(this) as common.UIAbilityContext,
    uiContext: (): UIContext => this.getUIContext(),
    filesDir: (): string => this.filesDir,
    ensureLogin: (): boolean => this.aiAccess.ensure(true),
    log: (message: string): void => this.appendCloudLog(message),
    approve: (response: string): Promise<boolean> => this.approveCloudAgentResponse(response)
  });
  // 聊天发起的手机任务是独立的长任务：等待它的那一轮对话跟随任务的剩余时限，而不是被对话默认时限中断。
  private readonly chatDeadlineFollowsTask: () => void = this.mobileCapability.onActiveTaskChange(
    (info: ActiveTaskInfo | null): void => {
      if (info !== null && info.source === 'chat' && info.deadlineInMs > 0) {
        this.chatBundle.runState.extendDeadlineBy(info.deadlineInMs);
      }
      this.taskControlOverlay.sync(info === null ? '' : info.goal, info !== null && info.paused);
    });
  // 手机任务控制条：手机上普通应用无法在其他应用上方显示悬浮窗，
  // 用户在任务执行中回到本应用时，由这条控制条提供暂停、继续和终止。
  private readonly taskControlOverlay: TaskControlOverlay = MainCompositionRoot.createTaskControlOverlay(
    (): UIContext => this.getUIContext());
  private readonly taskControlCleanup: () => void = this.bindTaskControlActions();
  private readonly collectionReminder: CollectionReminderPort = this.pageBundle.collectionReminder;
  private readonly mainAgentViewModel: MainAgentViewModel = this.pageBundle.agent;
  private readonly agentPageActions: AgentPageActions = MainCompositionRoot.createAgentPageActions(this.mainAgentViewModel);
  private readonly agentRoute: AgentRouteViewModel = this.pageBundle.agentRoute;
  // 执行层：扩展 Agent adapter 实例注册表（Agent 间转发 + AgentsPage 直聊）。
  // 模块注册表是新接入入口；旧 adapter registry 暂时保留为执行兼容层。
  @State agentOverviews: AgentOverview[] = [];
  private readonly recommendation: MainRecommendationViewModel = this.pageBundle.createRecommendation(
    (): string => configuredEndpointSecretOrDefault(this.galleryAmapWebKeyForRec, DEFAULT_GALLERY_AMAP_WEB_KEY),
    (value: RecPoolItem[]): void => { this.momentRecommendations = value;
      this.momentFeedbackHistory = this.recommendation.historySnapshot();
      this.publishDesktopCard(); },
    (scope: string, error: Error): void => AppLogger.warnCause('RecService', scope, error));
  private readonly recommendationActions: RecommendationPageActions = MainCompositionRoot.createRecommendationActions(this.recommendation);
  @State momentRecommendations: RecPoolItem[] = [];
  @State momentFeedbackHistory: RecPoolItem[] = [];
  @StorageLink('healthMealRecordsRevision') @Watch('onHealthMealsChanged') private healthMealsRevision: number = 0;
  @StorageLink('healthWeightRecordsRevision') private healthWeightRecordsRevision: number = 0;
  @StorageLink('galleryAmapWebKey') galleryAmapWebKeyForRec: string = DEFAULT_GALLERY_AMAP_WEB_KEY;
  private readonly homeStartup: HomeStartupViewModel = this.pageBundle.homeStartup;
  private readonly avatarForeground: AvatarForegroundViewModel = this.pageBundle.avatarForeground;
  private readonly homeDataActions: HomeDataPageActions = MainCompositionRoot.createHomeDataPageActions(this.mainDataManagerService,
    { initializeDataManager: (data: MainDataLifecyclePort, filesDir: string): void =>
      this.pageDependencies.initializeDataManager(data, filesDir) } as HomeDataInitializerPort,
    this.mainHomeViewModel, this.avatarForeground, {
      filesDir: (): string => this.filesDir,
      publish: (projection: HomeDataProjection): void => { this.homeData = projection; },
      applyAvatar: (avatar: AvatarHomeViewModel, versions: AvatarVersionViewModel[]): void => {
        this.homeActions.applyAvatar(avatar);
        let snapshot = this.mainHomeViewModel.setAvatarVersions(versions);
        if (snapshot !== null) this.homeData = snapshot;
      },
      warn: (message: string): void => dataManagerWarn(message),
      info: (message: string): void => dataManagerInfo(message)
    });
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
  private readonly mainChat: MainChatViewModel = this.chatBundle.chat;

  @StorageProp('appForegroundEpoch') @Watch('maybeShowCalendarConsent')
  private appForegroundEpoch: number = 0;
  @StorageProp(COLLECTION_REMINDER_REQUEST_KEY) @Watch('openCollectionReminderTask')
  private collectionReminderRequest: string = '';
  private readonly profileShareViewModel: ProfileShareViewModel = this.modelBundle.createProfileShareViewModel(
    (sessionId: string, messageId: string, content: string): void =>
      this.updateChatMessageContentForSession(sessionId, messageId, content),
    (snapshot: ChatStreamDisplaySnapshot): void => this.publishProfileShareStreamDisplaySnapshot(snapshot),
    (active: boolean): void => { this.chatDisplayRevision = this.chatDisplay.setShareRequestActive(active); });
  private profileKnockShareService: ProfileKnockSharePort = this.pageBundle.profileKnockShare;
  private readonly mainVoice: MainVoiceViewModel = this.pageBundle.voice;
  private readonly mainAvatar: MainAvatarViewModel = this.pageBundle.avatar;
  private readonly avatarActions: AvatarPageActions = MainCompositionRoot.createAvatarPageActions(this.mainAvatar, {
    filesDir: (): string => this.filesDir,
    ready: (): boolean => this.dataManagerActions.isReady(),
    unchanged: (): boolean => this.dataManagerActions.avatarProfileUnchanged(),
    confirmUnchanged: (): Promise<boolean> => this.confirmUnchangedAvatarRegeneration(),
    config: (): AvatarProviderConfig => this.getAvatarProviderConfig(),
    operation: (operationId: string, status: string): void => appLogOperation('Avatar.Operation', operationId, status),
    generated: (avatar: AvatarHomeViewModel): void => {
      this.homeActions.applyAvatar(avatar);
      this.publishHomeProjection();
    },
    failure: (message: string): void => { dataManagerError('generateHomeAvatar failed: ' + message); }
  });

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
      this.chatAttachmentActions().invalidate();
    }
    if (this.chatSessionState.activeSessionId.length > 0 && this.chatSessionState.activeSessionId !== state.activeSessionId) {
      this.chatVoiceActions().release();
    }
    this.chatSessionState = state;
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
    this.chatDisplayRevision = this.chatDisplay.updateCloud(snapshot);
  }

  private publishProfileShareStreamDisplaySnapshot(snapshot: ChatStreamDisplaySnapshot): void {
    this.chatDisplayRevision = this.chatDisplay.updateShare(snapshot);
  }

  private appendChatMessageToExactSession(sessionId: string, message: ChatMessage): void {
    let state = this.chatBundle.sessions.appendToSession(sessionId, message);
    this.applyChatSessionViewState(state);
  }

  private applyVoiceSnapshotFromOrchestrator(): void {
    let snapshot = this.chatVoiceActions().snapshot();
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

  private chatVoiceActions(): ChatVoiceActions {
    return MainCompositionRoot.createChatVoiceActions(this.mainVoice, {
      ensureLogin: (): boolean => this.ensureAiServiceLogin(),
      notifyFailure: (error: Error): void => showToastSafely(error.message, 1800)
    });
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

  private chatSessionActions(): ChatSessionActions {
    let pageInstance = this.pageLifecycle.instance;
    let sessionModel = this.chatBundle.sessions;
    return MainCompositionRoot.createChatSessionActions(sessionModel, {
      isBusy: (): boolean => this.chatSessionIsBusy(),
      isCurrent: (): boolean => !this.pageLifecycle.disposed && pageInstance === this.pageLifecycle.instance &&
        sessionModel === this.chatBundle.sessions,
      publish: (state: ChatSessionViewState): void => this.applyChatSessionViewState(state),
      closeDrawer: (): void => { this.chatSessionDrawerOpen = false; },
      notify: (message: string, duration: number): void => showToastSafely(message, duration),
      confirmDelete: (session: ChatSessionSummary): Promise<boolean> => PageDialogService.confirmDelete(session.title)
    });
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
    let approved = await PageDialogService.approveAgentResponse(
      ensureAiGeneratedTextNotice('模型推理结果:\n' + response + '\n\n是否同意执行？'));
    this.appendCloudLog(approved ? '用户已同意，动作交给 HDC bridge 执行。' : '用户已拒绝，任务终止。');
    return approved;
  }

  private getDataManagerModelConfig(): DataManagerModelConfig {
    return this.modelBundle.syncModelConfig();
  }

  private getAvatarProviderConfig(): AvatarProviderConfig {
    return this.mainSettings.avatar();
  }

  private async confirmUnchangedAvatarRegeneration(): Promise<boolean> {
    return PageDialogService.confirmAvatarRegeneration();
  }

  private activePendingChatImageUris(): string[] {
    return this.cloudPendingChatImageUris;
  }

  private clearActivePendingChatImageUris(): void {
    this.cloudPendingChatImageUris = this.chatAttachmentActions().clear();
  }

  private chatAttachmentActions(): ChatAttachmentActions {
    return MainCompositionRoot.createChatAttachmentActions(this.chatAttachments, {
      filesDir: (): string => this.filesDir,
      publish: (uris: string[]): void => { this.cloudPendingChatImageUris = uris; },
      notify: (message: string, duration: number): void => showToastSafely(message, duration),
      report: (message: string, error: Error): void => AppLogger.warnCause('Chat.Attachment', message, error)
    });
  }
  private async selectAgentAttachments(source: string, current: string[]): Promise<string[]> {
    const attachments = this.pageBundle.agentAttachments;
    attachments.clear(); attachments.add(current);
    const result = source === 'camera' ? await attachments.takePhoto(this.filesDir) : await attachments.pickPhotos();
    return result === null ? current.slice() : result.uris;
  }

  private async saveHomeAvatarReferencePhoto(sourceImage: string): Promise<string> {
    let uri = await this.avatarActions.saveReferencePhoto(sourceImage);
    dataManagerInfo('saveHomeAvatarReferencePhoto success');
    return uri;
  }

  private async generateHomeAvatar(mode: AvatarGenerationMode, sourceImage: string): Promise<void> {
    if (!this.ensureAiServiceLogin()) {
      throw new Error(AI_LOGIN_REQUIRED_MESSAGE);
    }
    try { await this.avatarActions.generate(mode, sourceImage); }
    catch (error) { let message = (error as Error).message; showToastSafely(message, 1800); throw error as Error; }
    this.reloadDataManagerViewModels();
    showToastSafely('数字分身已生成', 1500);
  }

  private initDataManager(): void {
    dataManagerInfo('initDataManager start: filesDir=' + this.filesDir);
    this.homeDataActions.initialize();
    dataManagerInfo('initDataManager done');
  }

  private initAgents(): void {
    this.registerPhoneGuiTaskTool();
    if (this.filesDir.length === 0) {
      dataManagerWarn('initAgents skipped: filesDir is empty');
      return;
    }
    this.agentPageActions.initialize(this.filesDir);
    this.refreshAgentOverviews();
    void this.refreshTravelJourneys();
    dataManagerInfo('initAgents done: agents=' + this.agentPageActions.overviews().length);
  }

  /** 把控制条上的按钮接到 Harness：暂停/继续与终止都只向 TaskManager 发请求。 */
  private bindTaskControlActions(): () => void {
    let barState = this.taskControlOverlay.barState;
    barState.onPauseResume = (): void => {
      if (barState.busy) { return; }
      barState.busy = true;
      this.toggleTaskPause();
    };
    barState.onStop = (): void => { this.mobileCapability.cancelActive('cancelled_by_user'); };
    return (): void => { this.taskControlOverlay.hide(); };
  }

  private async toggleTaskPause(): Promise<void> {
    try {
      await this.mobileCapability.togglePauseActive();
    } catch (error) {
      AppLogger.warnCause('TaskControl', 'pause/resume failed', error as Error);
    } finally {
      this.taskControlOverlay.setBusy(false);
    }
  }

  /**
   * 把手机 GUI 工具接入主 Agent：模型可在对话中调用，结束后把实际操作结果返回给模型。
   * 执行前的确认弹窗由 Harness 统一完成（见 TaskConfirmationAdapter），这里不再单独处理。
   */
  private registerPhoneGuiTaskTool(): void {
    MainCompositionRoot.registerPhoneGuiTaskTool(this.pageDependencies.chatTools(), {
      run: async (request: PhoneGuiTaskRequest): Promise<PhoneGuiTaskRunResult> => {
        return await this.mobileCapability.runGuiTask(request);
      },
      // 用户在聊天里点停止 = 明确取消正在执行的手机任务。
      cancel: (): void => { this.mobileCapability.cancelActive('cancelled_by_user'); },
      extendDeadline: (durationMs: number): boolean => this.chatBundle.runState.extendDeadline(durationMs)
    });
  }

  private initRecService(): void {
    if (this.filesDir.length === 0) {
      dataManagerWarn('initRecService skipped: filesDir is empty');
      return;
    }
    this.recommendationActions.initialize(this.filesDir);
    dataManagerInfo('initRecService done: scenarios=meal,express,trip');
  }

  /**
   * 此刻推荐刷新（设计稿 §7.1）：首页可见时触发 time_window；
   * meal_logged 同链路触发（RecService 幂等键去重，多触发无副作用）。
   */
  private async refreshMomentRecommendations(): Promise<void> {
    await this.recommendationActions.refresh();
  }
  private onHealthMealsChanged(): void {
    this.recommendationActions.invalidate();
    // 顺序：先把营养总结算好落盘（事件驱动，只在这里调模型），再刷新推荐——推荐只读总结不调模型。
    const refresh = async (): Promise<void> => {
      try { await this.pageBundle.model.refreshNutritionSummary(this.filesDir); }
      catch (error) { AppLogger.warnCause('Nutrition', 'refresh after meal log failed', error as Error); }
      this.refreshMomentRecommendations();
    };
    refresh();
    this.creditMealLogFeedback();
  }
  /**
   * 记录一餐 = 对「记一餐」推荐主题的一次正向反馈（用户拍板的闭环）。
   * 只累计 usefulCount 进排序，不改动卡片可见状态；未记录不产生任何负面信号。
   */
  private creditMealLogFeedback(): void {
    const run = async (): Promise<void> => {
      const records = await HealthMealService.forDirectory(this.filesDir).list();
      if (records.length === 0) return;
      const latest = records.reduce((first: MealRecord, second: MealRecord): MealRecord =>
        first.createdAt.localeCompare(second.createdAt) >= 0 ? first : second);
      const topic = 'meal-log-this-meal-' + localMealDate(latest.eatenAt) + '-' + recTimeSlotOf(new Date(latest.eatenAt));
      await new RecStore(this.filesDir, new DataManagerStorage()).recordFeedback(topic, 'meal-recorded-' + latest.id, REC_FEEDBACK_USEFUL, Date.now());
    };
    run().catch((error: Error): void => AppLogger.warnCause('RecService', 'meal log feedback failed', error));
  }
  private async prepareHealthRecords(): Promise<void> {
    await this.pageBundle.prepareHealthRecords(this.filesDir);
  }

  private onMomentRecommendationFeedback(poolItemId: string, kind: string): Promise<void> {
    return this.recommendationActions.feedback(poolItemId, kind);
  }

  private refreshAgentOverviews(): void {
    this.agentOverviews = this.filesDir.length === 0 ? [] : this.agentPageActions.overviews();
  }

  private reloadDataManagerViewModels(): void {
    this.reloadCollectionSourceSyncReadiness();
    this.homeDataActions.reload();
  }

  private publishHomeProjection(): void {
    let snapshot = this.homeActions.projection();
    if (snapshot !== null) this.homeData = snapshot;
  }

  private currentChatContextBudgetSettings(): ChatContextBudgetSettings {
    return this.mainSettings.chatContextBudget();
  }

  private reloadHomeViewModelIfDateChanged(): void {
    let result = this.homeActions.refreshDate((): boolean => this.sourceSyncActions.calendarEnabled(this.filesDir));
    if (result.status !== 'refreshed' || result.profile === null) return;
    this.publishHomeProjection();
  }

  private startHomeRecommendationDateTimer(): void {
    this.homeActions.startDateRefresh((): void => {
      this.reloadHomeViewModelIfDateChanged();
    });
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

  private async refreshDataManager(readCalendar: boolean = true, collectionOnly: boolean = false,
    fullCheck: boolean = false): Promise<boolean> {
    dataManagerInfo(`refreshDataManager invoked: dataManagerReady=${this.dataManagerActions.isReady()}, refreshing=${this.dataSyncState.running}`);
    if (!this.dataManagerActions.isReady()) {
      dataManagerWarn('refreshDataManager skipped: facade is null');
      return false;
    }
    let current = this.pageLifecycle.foregroundGuard();
    return await this.mainDataSyncViewModel.coordinateManualSync({
      isCurrent: current, collectionOnly: collectionOnly,
      lifecycle: (publish: boolean): DataSyncLifecycleCallbacks => this.dataSyncLifecycleCallbacks(publish),
      started: (): void => { this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot(); },
      recoveryFailed: (error: Error): void => { showToastSafely(error.message, 3000); },
      bindings: (operationEpoch: number, end: () => void) => ({
        filesDir: this.filesDir, readCalendar: readCalendar, collectionOnly: collectionOnly, fullCheck: fullCheck,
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
        ensureLogin: (): boolean => this.ensureAiServiceLogin(),
        completed: (outcome: ManualSyncOutcomeSnapshot, snapshot: DataSyncViewSnapshot): void => {
          this.dataSyncState = snapshot;
          if (outcome.reload) {
            this.reloadDataManagerViewModels();
            this.appendCloudLog('DataManager refresh: ' + outcome.summaryMessage);
            dataManagerInfo('refreshDataManager ' + (outcome.failed ? 'partially completed: ' : 'success: ') + outcome.summaryMessage);
          }
          if (this.mainDataSyncViewModel.acceptsProgress(operationEpoch) && outcome.toast.length > 0) {
            showToastSafely(outcome.toast, outcome.toastMs);
          }
        },
        failed: (error: Error, snapshot: DataSyncViewSnapshot): void => {
          this.appendCloudLog('DataManager refresh failed: ' + error.message);
          this.dataSyncState = snapshot;
          dataManagerError('refreshDataManager failed: ' + error.message);
        },
        end: end
      }),
      ended: (_publish: boolean): void => {
        dataManagerInfo('refreshDataManager finished');
        if (!this.mainDataSyncViewModel.isDisposed()) this.maybeShowCalendarConsent();
      }
    });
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
    if (this.sourceSyncActions.mailConfiguration(this.filesDir).aiAllowed && !this.ensureAiServiceLogin()) {
      throw new Error('请登录后使用AI筛选；也可关闭AI筛选，仅在本机读取邮件');
    }
    let current = this.pageLifecycle.foregroundGuard();
    let completed = await this.mainDataSyncViewModel.coordinateSourceSync({ source: 'mail', readCalendar: false,
      isCurrent: current,
      lifecycle: (publish: boolean): DataSyncLifecycleCallbacks => this.dataSyncLifecycleCallbacks(publish),
      started: (): void => { this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot(); },
      bindings: (operationEpoch: number) => ({
      filesDir: this.filesDir, config: (): DataManagerModelConfig => this.getDataManagerModelConfig(),
      onProgress: (progress: DataManagerProgress): void => { this.updateDataManagerProgress(operationEpoch, progress); },
      completed: (): void => { this.updateSyncProgress(operationEpoch, { stage: '邮件读取完成', percent: 100 }); },
      failed: (error: Error): void => { this.dataSyncState = this.mainDataSyncViewModel.setFailed(true);
        this.updateSyncProgress(operationEpoch, { stage: '邮件读取或分析未完成', message: error.message }); }
    }), ended: (publish: boolean): void => { if (publish) this.reloadDataManagerViewModels(); } });
    if (completed) showToastSafely('同步完成，可在 首页 → 为你提醒 查看', 3500);
  }

  private async syncCalendarMemory(readCalendar: boolean = false): Promise<void> {
    if (!this.dataManagerActions.isReady()) { throw new Error('日历服务正在初始化，请稍后重试'); }
    let current = this.pageLifecycle.foregroundGuard();
    let completed = await this.mainDataSyncViewModel.coordinateSourceSync({ source: 'calendar', readCalendar: readCalendar,
      isCurrent: current,
      lifecycle: (publish: boolean): DataSyncLifecycleCallbacks => this.dataSyncLifecycleCallbacks(publish),
      started: (): void => { this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot(); },
      bindings: (operationEpoch: number) => ({
      filesDir: this.filesDir, config: (): DataManagerModelConfig => this.getDataManagerModelConfig(),
      onProgress: (progress: DataManagerProgress): void => { this.updateDataManagerProgress(operationEpoch, progress); },
      completed: (): void => { this.updateSyncProgress(operationEpoch, { stage: '日历分析完成', percent: 100 }); },
      failed: (error: Error): void => { this.dataSyncState = this.mainDataSyncViewModel.setFailed(true);
        this.updateSyncProgress(operationEpoch, { stage: '日历分析未完成', message: error.message || '同步未完成，请稍后重试' }); }
    }), ended: (publish: boolean): void => { if (publish) this.reloadDataManagerViewModels(); } });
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
      seed: (): void => this.homeActions.seed(this.homeData),
      attachments: (): void => this.chatAttachmentActions().invalidate(),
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

  /** 桌面卡快照 = 首页此刻推荐 + 猜你喜欢同一份数据（"算好存着"，卡片进程不跑模型）。 */
  private publishDesktopCard(): void {
    try {
      let context = this.getUIContext().getHostContext();
      if (context === undefined) return;
      new DesktopCardPublisher(context).publish(this.momentRecommendations, this.homeAi.suggestions);
    } catch (error) { AppLogger.warnCause('DesktopCard', 'publish failed', error as Error); }
  }

  /** 桌面卡入口：chat = 切聊天页聚焦输入框；attach = 切聊天页弹来源菜单。 */
  private onDesktopCardIntentChanged(): void {
    const intent = DesktopCardBridge.consume();
    if (intent.length === 0) return;
    if (this.cloudThinking) { showToastSafely('助手正在处理上一条消息，稍后再试', 1800); return; }
    this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Chat).tab;
    if (intent === 'attach') {
      AppStorage.setOrCreate('desktopCardAttachRequest', new Date().getTime().toString());
    } else {
      AppStorage.setOrCreate('desktopCardFocusRequest', new Date().getTime().toString());
    }
  }

  private onPendingShareImageChanged(): void {
    this.shareImageNavigation.requestChanged(this.pendingShareImageRequest);
  }

  private onAgentRouteRequestChanged(): void {
    MainCompositionRoot.createAgentNavigationActions(this.agentRoute, {
      request: (): string => this.agentRouteRequest,
      setTarget: (agentId: string): void => { this.agentRouteTargetId = agentId; },
      openAgents: (): void => { this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Agents).tab; }
    }).consume();
  }

  // —— 首页旅程区（设计 §7）：读取、打开攻略、取消与重试规划、回到旅游助手 ——

  private async refreshTravelJourneys(): Promise<void> {
    this.travelJourneysLoading = this.travelJourneys.length === 0;
    try {
      this.travelJourneys = await this.pageBundle.travelJourney.list();
      this.travelJourneyError = '';
    } catch (error) {
      this.travelJourneyError = (error as Error).message;
    } finally {
      this.travelJourneysLoading = false;
    }
  }

  private onTravelPlansChanged(): void {
    void this.refreshTravelJourneys();
  }

  private openTravelPlan(planId: string, stepId?: string): void {
    let params: TravelPlanRouteParams = { planId: planId, stepId: stepId };
    this.getUIContext().getRouter().pushUrl({ url: 'pages/travel/TravelPlanPage', params: params })
      .catch((error: Error): void => { showToastSafely('打开攻略失败：' + error.message, TRAVEL_TOAST_DURATION_MS); });
  }

  /** 旅程卡片回到旅游助手：继续补充需求、查看规划进度，或调整已生成的攻略。 */
  private openTravelJourneyChat(journey: TravelJourneyView, action: TravelJourneyChatAction): void {
    if (action === 'progress') {
      void TravelPlanningBridge.showTaskProgress('查看攻略规划 ' + journey.taskId, this.getUIContext());
    } else if (action === 'adjust') {
      TravelChatEntry.adjustPlan(journey.planId);
    } else {
      TravelChatEntry.continueBrief(journey.briefId);
    }
  }

  private cancelTravelPlanning(taskId: string): void {
    this.settleTravelAction(this.pageBundle.travelJourney.cancel(taskId));
  }

  private retryTravelPlanning(taskId: string): void {
    this.settleTravelAction(this.pageBundle.travelJourney.retry(taskId));
  }

  /** 取消或重试完成后刷新旅程区；操作没有生效时提示原因。 */
  private async settleTravelAction(pending: Promise<string>): Promise<void> {
    let reason = '';
    try {
      reason = await pending;
    } catch (error) {
      reason = (error as Error).message;
    }
    if (reason.length > 0) showToastSafely(reason, TRAVEL_TOAST_DURATION_MS);
    void this.refreshTravelJourneys();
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
    this.recommendationActions.expressDetected();
  }

  private openSettingsFromTab(section: SettingsSectionId, origin: MainTabIndex,
    scrollTarget: SettingsScrollTarget = SettingsScrollTarget.None): void {
    let result = this.settingsActions.open(section, origin, scrollTarget);
    this.settingsSelection = { section: result.section, scrollTarget: result.scrollTarget };
    this.currentTab = this.pageLifecycle.setTab(result.tab).tab;
  }

  private clearSettingsOrigin(): void {
    this.settingsSelection = this.settingsActions.clearOrigin();
  }

  private navigateSettingsBack(): boolean {
    let result = this.settingsActions.back(this.currentTab);
    this.settingsSelection = { section: result.section, scrollTarget: result.scrollTarget };
    this.currentTab = this.pageLifecycle.setTab(result.tab).tab;
    return result.handled;
  }

  onBackPress(): boolean {
    return this.navigateSettingsBack();
  }

  onPageShow(): void {
    // 手机任务执行中回到本应用即暂停：目标应用已被盖住，继续操作会误点本应用。
    this.mobileCapability.pauseForHostForeground();
    this.pageLifecycle.foreground({
      visible: (): void => { this.pageLifecycleState = this.pageLifecycle.viewSnapshot(); },
      share: (): void => this.shareImageNavigation.show(),
      // 冷启动：onCreate 写进 AppStorage 的意图早于 Index 挂载，@Watch 不会为初始值触发，这里主动消费一次
      desktopCard: (): void => this.onDesktopCardIntentChanged(),
      refreshData: (): void => { if (this.dataManagerActions.isReady()) this.reloadDataManagerViewModels(); },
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
      dataReady: this.dataManagerActions.isReady()
    }, {
      prepareCalendarConsent: (): boolean => this.sourceSyncActions.prepareCalendarConsent(this.filesDir),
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
    return PageDialogService.offerCollectionReminder(String(state.hour).padStart(2, '0') + ':' +
      String(state.minute).padStart(2, '0'));
  }

  private async syncDailyStartupSources(retryFailed: boolean = false): Promise<void> {
    if (!this.dataManagerActions.isReady()) { return; }
    let current = this.pageLifecycle.foregroundGuard();
    await this.mainDataSyncViewModel.startStartupSync({
      filesDir: this.filesDir, retry: retryFailed, aiAllowed: this.aiAccess.isAllowed(), isCurrent: current,
      calendarUnavailable: (): void => this.reloadDataManagerViewModels(),
      lifecycle: (publish: boolean): DataSyncLifecycleCallbacks => this.dataSyncLifecycleCallbacks(publish),
      started: (): void => { this.dataSyncState = this.mainDataSyncViewModel.viewSnapshot(); },
      bindings: (operationEpoch: number) => ({
            filesDir: this.filesDir,
            config: (): DataManagerModelConfig => this.getDataManagerModelConfig(),
            aiAllowed: (): boolean => this.aiAccess.isAllowed(),
            onStage: (stage: string): void => { this.updateSyncProgress(operationEpoch, { stage: stage }); },
            onProgress: (value: DataManagerProgress, start: number, span: number): void => {
              this.updateStartupWorkProgress(operationEpoch, value, start, span);
            },
            onSourceProgress: (value: StartupSyncProgress): void => { this.updateStartupSourceProgress(operationEpoch, value); }
          }),
      callbacks: () => ({
            completed: (_outcome, snapshot: DataSyncViewSnapshot): void => {
              this.dataSyncState = snapshot;
            },
            failed: (_error: Error, snapshot: DataSyncViewSnapshot): void => {
              this.dataSyncState = snapshot;
            }
          }),
      ended: (publish: boolean): void => {
        if (publish) this.reloadDataManagerViewModels();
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
    this.syncProgressActions.start(reset);
  }

  private refreshModelActivities(): void {
    this.syncProgressActions.refreshActivities();
  }

  private stopMemoryProgressTimer(): void {
    this.syncProgressActions.stop();
  }

  private disableDailyStartupSync(): void {
    this.startupSyncActions.disable();
  }

  private async offerCalendarConsent(generation: number): Promise<void> {
    let pageInstance = this.pageLifecycle.instance;
    let enable = await showCalendarConsentDialog(this.getUIContext(), (skip: boolean): void => {
      if (this.pageLifecycleState.visible && !this.pageLifecycle.disposed && generation === this.pageLifecycle.generation) {
        this.sourceSyncActions.setCalendarConsentReminder(this.filesDir, skip);
      }
    });
    if (!enable || !this.pageLifecycleState.visible || this.pageLifecycle.disposed || generation !== this.pageLifecycle.generation) { return; }
    await this.sourceSyncActions.requestCalendarAccess();
    if (this.pageLifecycle.disposed || pageInstance !== this.pageLifecycle.instance) return;
    this.sourceSyncActions.enableCalendar(this.filesDir);
    // The startup coordinator performs the source-scoped daily update. Do not
    // turn calendar authorization into a full gallery/task memory sync.
  }

  private openCollectionReminderTask(): void {
    if (!this.pageLifecycleState.visible || this.filesDir.length === 0 || this.collectionReminderRequest.length === 0) { return; }
    if (!this.collectionReminder.hasPendingIntent(this.collectionReminderRequest)) {
      this.collectionReminder.clearRequest(this.collectionReminderRequest);
      return;
    }
    // 点击采集提醒后进入「任务」页，由任务页执行当前已开启的采集任务。
    this.taskConfigViewOpen = false;
    this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Task).tab;
  }

  /** 采集完成后只同步采集结果（不重读日历、邮件）；若上一次同步仍在进行，等它结束后再同步一次。 */
  private async syncCollectedWorkflowTasks(): Promise<void> {
    while (true) {
      while (this.dataSyncState.running) {
        await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 200); });
      }
      if (await this.refreshDataManager(false, true)) { return; }
      if (!this.dataSyncState.running) {
        throw new Error(this.dataSyncState.progress.message || '采集结果同步未完成，请到汇总页重试');
      }
    }
  }

  private resources(): PageResourcePort {
    return this.pageBundle.pageResources(this.chatBundle, this.recommendation, this.profileShareViewModel, {
      chatBusy: (busy: boolean): void => { this.cloudThinking = busy; },
      chatCancelled: (): void => this.appendCloudLog('ReAct 云端聊天取消：已中断当前 HTTP 请求。'),
      // 手机任务会把目标应用切到前台、本应用页面随之隐藏，此时不能取消正在等待该任务的对话。
      chatCancelAllowed: (): boolean => !this.mobileCapability.hasActiveChatTask(),
      report: (phase: string, name: string, error: Error): void => AppLogger.warnCause('PageLifecycle', phase + ' ' + name + ' failed', error)
    });
  }

  onPageHide(): void {
    this.homeStartup.hide();
    this.pageLifecycle.background((): void => {
      this.pageLifecycleState = this.pageLifecycle.viewSnapshot();
      this.avatarActions.invalidate();
      if (this.homeAi.suggestionsLoading || this.homeAi.concernsLoading) this.homeStartup.resetAutoStart();
      this.pageWindow.invalidate();
    });
  }

  private onCurrentTabChanged(): void {
    this.pageLifecycle.tabChanged(this.currentTab, this.pageLifecycleState.visible, {
      cancelAgent: (): void => this.agentPageActions.cancelActive(),
      refreshReadiness: (): void => { this.reloadCollectionSourceSyncReadiness(); },
      refreshAgents: (): void => this.refreshAgentOverviews(),
      refreshRecommendations: (): void => { this.refreshMomentRecommendations(); },
      clearSettingsOrigin: (): void => this.clearSettingsOrigin(),
      updateWindow: (): void => this.updateCurrentWindow()
    });
    if (this.currentTab === MainTabIndex.Home) this.refreshTravelJourneys();
  }

  private onChatAppearanceChanged(): void {
    // 外观变化（busy / 有无消息）只需刷新窗口背景色，不能借道 onCurrentTabChanged：
    // 那会把整套 tab 切换副作用跑一遍，其中 tabChanged 的 cancelAgent 会在"当前不是 Agents tab"时
    // 取消子智能体——而主聊天卡片直达子智能体时 setChatBusy(true) 正好触发这里，等于自己取消自己。
    if (this.currentTab === MainTabIndex.Chat) this.updateCurrentWindow();
  }

  private updateCurrentWindow(): void {
    let backgroundColor = this.currentPageBackgroundColor();
    let navigationBarColor = this.currentTab === MainTabIndex.Chat ? backgroundColor : '#FFFFFF';
    this.pageWindow.update(backgroundColor, navigationBarColor);
  }

  private currentPageBackgroundColor(): string {
    return mainTabBackgroundColor(this.currentTab, this.chatSessionState.activeMessages.length > 0 || this.cloudThinking);
  }

  aboutToDisappear(): void {
    // 主页面销毁即应用主界面退出：停止仍在执行的手机任务，并取消对话时限的对齐订阅。
    this.mobileCapability.cancelActive('app_disposed');
    this.chatDeadlineFollowsTask();
    this.taskControlCleanup();
    this.mobileCapability.dispose();
    this.pageLifecycle.destroy((): void => {
      this.chatAttachmentActions().invalidate();
      this.pageLifecycleState = this.pageLifecycle.viewSnapshot();
      this.homeStartup.hide();
      this.homeStartup.resetConsent();
      this.avatarActions.invalidate();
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
      if (!allowed) { this.homeStartup.resetAutoStart(); this.avatarActions.invalidate(); }
    });
    if (allowed) {
      // 登录后补上此前静默跳过的首页生成，不恢复被拦截的消息或任务。
      this.initializeStartupServices();
      this.refreshTravelJourneys();
      return;
    }
    // 切换账号后不再显示上一个账号的旅程。
    this.travelJourneys = [];
    // 登录失效后不再允许手机 Agent 继续操作其他应用。
    this.mobileCapability.cancelActive('login_revoked');
  }

  /** 首页推荐与「猜你喜欢」的任务下发：千问协同在发送后停留千问，其余任务完成后回到本应用。 */
  private async runHomeRecommendationAgentTask(taskText: string, keepTargetAppAfterFinish: boolean): Promise<void> {
    let result = await this.mobileCapability.runHomeTask(taskText, !keepTargetAppAfterFinish);
    if (!result.success) {
      throw new Error(result.error.length > 0 ? result.error : '云端 Agent 后端未就绪');
    }
  }

  private async initializeProfileKnockShare(): Promise<void> {
    let actions = this.profileShareActions();
    await this.profileKnockShareService.initialize(this.filesDir, {
      buildLocalProfile: (): ProfileShareEnvelope => actions.localEnvelope(),
      onProfileReceived: async (event: ProfileShareReceivedEvent): Promise<void> => {
        await actions.receive(event);
      },
      onLog: (message: string): void => {
        this.appendCloudLog('[一碰分享] ' + message);
      }
    });
  }

  private profileShareActions(): ProfileShareActions {
    return new ProfileShareActions(this.profileShareViewModel, {
      snapshot: (): ProfileShareSnapshotInput => ({ homeProfile: this.homeData.home,
        sessions: this.chatSessionState.sessions, activeSessionId: this.chatSessionState.activeSessionId,
        activeMessages: this.chatSessionState.activeMessages }),
      openChat: (): void => { this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Chat).tab; },
      createSession: (title: string): string => {
        let result = this.chatBundle.sessions.createNamed(CHAT_MODE_CLOUD_AGENT, title);
        this.applyChatSessionViewState(result.state);
        return result.session === null ? '' : result.session.id;
      },
      append: (sessionId: string, message: ChatMessage): void => this.appendChatMessageToExactSession(sessionId, message),
      plannerReady: (): boolean => this.isCloudPlannerConfigReady(),
      update: (sessionId: string, messageId: string, content: string): void =>
        this.updateChatMessageContentForSession(sessionId, messageId, content),
      localProfile: (): string => {
        let localProfile = this.profileShareActions().localEnvelope().profileText;
        if (!this.ensureAiServiceLogin()) throw new Error(AI_LOGIN_REQUIRED_MESSAGE);
        return localProfile;
      },
      log: (message: string): void => this.appendCloudLog(message)
    });
  }

  private isCloudPlannerConfigReady(): boolean {
    return this.modelBundle.plannerReady();
  }

  async testCloudPlanner() {
    await this.plannerTest.execute({
      busy: (busy: boolean): void => { this.cloudThinking = this.chatDisplay.setPlannerBusy(busy); },
      log: (message: string, replace: boolean): void => this.appendCloudLog(message, replace)
    });
  }

  private cancelPlannerTest(): void {
    if (!this.plannerTest.isRunning()) return;
    this.plannerTest.cancel((busy: boolean): void => { this.cloudThinking = this.chatDisplay.setPlannerBusy(busy); });
  }

  private chatConversationActions(voiceMetadata?: ChatVoiceMetadata): ChatConversationActions {
    return MainCompositionRoot.createChatConversationActions(this.mainChat, {
      input: (): string => this.cloudUserInput,
      images: (): string[] => this.cloudPendingChatImageUris,
      thinking: (): boolean => this.chatDeepThinkingEnabled,
      voice: voiceMetadata,
      callbacks: {
      publishSession: (state: ChatSessionViewState): void => this.applyChatSessionViewState(state),
      onAccepted: (): void => {
        this.cloudUserInput = chatInputAfterAcceptedSend(this.cloudUserInput, true);
        this.clearActivePendingChatImageUris();
      },
      onBusy: (busy: boolean): void => {
        this.cloudThinking = this.chatDisplay.setChatBusy(busy);
      },
      onError: (error: Error): void => showToastSafely(error.message, 2000),
      log: (message: string): void => this.appendCloudLog(message)
      },
      onCancel: (_cancelled: boolean): void => {},
      log: (message: string): void => this.appendCloudLog(message)
    });
  }

  private async runCloudPlannerOnce(voiceMetadata?: ChatVoiceMetadata): Promise<void> {
    await this.chatConversationActions(voiceMetadata).send();
  }

  // 交互卡片按钮：带来源的卡片直接送达该子智能体（绕开主 Agent 路由，不受会话历史污染）；
  // 无来源才退回主聊天链路（与手动输入同一条）。
  private async sendChatCardAction(message: string, agentId: string = ''): Promise<void> {
    let text = message.trim();
    if (await TravelPlanningBridge.showTaskProgress(text, this.getUIContext())) return;
    if (text.length === 0 || this.cloudThinking) return;
    if (agentId.length > 0 && this.agentPageActions.hasTarget(agentId)) {
      await this.deliverToAgent(text, agentId);
      return;
    }
    this.cloudUserInput = text;
    await this.runCloudPlannerOnce();
  }

  /**
   * 手打文本的确定性兜底：最近一条 assistant 带来源卡片，且用户紧接着输入的是确认类动作
   * → 直接送达该卡片所属智能体。没有来源卡片/来源有歧义时走原 LLM 路由。
   */
  private async sendChatTextRouted(): Promise<void> {
    let text = this.cloudUserInput.trim();
    let agentId = this.latestCardAgentForConfirmation(text);
    if (agentId.length > 0) {
      if (await this.deliverToAgent(text, agentId)) {
        this.cloudUserInput = chatInputAfterAcceptedSend(this.cloudUserInput, true);
        this.clearActivePendingChatImageUris();
        return;
      }
      // 门禁未过（未登录/未配置）：提示已由 ensure 弹出，保留输入不清空。
      return;
    }
    await this.runCloudPlannerOnce();
  }

  private latestCardAgentForConfirmation(text: string): string {
    if (this.cloudPendingChatImageUris.length > 0 || !CHAT_CONFIRMATION_PATTERN.test(text)) return '';
    let state = this.chatBundle.sessions.ensureActive();
    let session = state.activeSession;
    if (session === null) return '';
    for (let i = session.messages.length - 1; i >= 0; i--) {
      let message = session.messages[i];
      if (message.role !== 'assistant' || message.content.trim().length === 0) continue;
      let agentId = latestChatActionCardAgent(message.content);
      // 来源唯一且已注册才直达；不信任卡片里模型自填的 id。
      return agentId.length > 0 && this.agentPageActions.hasTarget(agentId) ? agentId : '';
    }
    return '';
  }

  /**
   * 直达子智能体一轮：用户消息与子智能体回答直写主会话（不经主 Agent LLM 整理，
   * 否则又把历史污染引回来）。记录类请求的"已保存"以 save_meal 真实返回为准。
   */
  private async deliverToAgent(text: string, agentId: string): Promise<boolean> {
    // 与主聊天发送完全同一套门禁：登录 + 模型配置。直达绕开主 Agent 路由，但不能绕开门禁。
    if (!this.ensureAiServiceLogin(true) || !this.pageBundle.model.chatReady()) return false;
    let sessions = this.chatBundle.sessions;
    let initial = sessions.ensureActive();
    if (initial.activeSession === null) { showToastSafely('会话初始化失败', 1800); return false; }
    let sessionId = initial.activeSession.id;
    let appended = sessions.prepareUserMessage(sessionId, text, [],
      (): string => sessions.nextMessageId('user'), (): number => sessions.nowMs());
    this.applyChatSessionViewState(appended.state);
    if (appended.status !== 'appended') { showToastSafely('保存用户消息失败，请重试', 1800); return false; }
    let messageId = sessions.nextMessageId('assistant');
    this.appendChatMessageToExactSession(sessionId,
      createChatMessage(messageId, 'assistant', CHAT_MESSAGE_KIND_CHAT, '', sessions.nowMs()));
    this.cloudThinking = this.chatDisplay.setChatBusy(true);
    try {
      let outcome = await this.agentPageActions.sendChatOutcome(agentId, text, [],
        (content: string): void => { this.updateChatMessageContentForSession(sessionId, messageId, content); });
      let reply = outcome.content.trim().length > 0 ? outcome.content : '子智能体没有返回内容。';
      if (CHAT_MEAL_RECORD_PATTERN.test(text) && !mealSavedInFacts(outcome.toolFacts)) {
        // 模型口头"已保存"不作数：没有真实的 save_meal 成功就如实告知，并给出可重试的卡片。
        reply = '这餐还没有真正记下来（未检测到成功的保存操作）。\n\n' +
          buildChatActionCardBlock('再试一次', [{ label: '重新记录', message: text }]);
      }
      this.updateChatMessageContentForSession(sessionId, messageId, reply);
    } catch (error) {
      this.updateChatMessageContentForSession(sessionId, messageId, '子智能体处理失败：' + (error as Error).message);
    } finally {
      this.cloudThinking = this.chatDisplay.setChatBusy(false);
    }
    return true;
  }

  // 首页「吃了什么」卡片记录入口：复用主会话「+」的拍照/相册，选图后带图进会话走 save_meal。
  private async recordMealFromPhoto(source: string): Promise<void> {
    if (this.cloudThinking) { showToastSafely('助手正在处理上一条消息，稍后再记', 1800); return; }
    this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Chat).tab;
    if (source === 'camera') {
      await this.chatAttachmentActions().takePhoto();
    } else {
      await this.chatAttachmentActions().pickPhotos();
    }
    if (this.cloudPendingChatImageUris.length === 0) return; // 用户取消选图
    this.cloudUserInput = '帮我记录这一餐';
    await this.runCloudPlannerOnce();
  }

  // 聊天页头部"新会话"：先取消进行中的回复，再新建，避免 busy 拦截导致无法新建。
  private createNewChatSession(): void {
    if (this.cloudThinking) this.cancelCurrentCloudChat();
    this.chatSessionActions().create(this.chatSessionState.mode);
  }

  private cancelCurrentCloudChat(): void {
    this.chatConversationActions().cancel();
  }

  private async refreshHomeTaskSuggestions(showFailureToast: boolean): Promise<void> {
    await this.homeActions.refreshSuggestions(showFailureToast);
  }

  private async refreshHomeComfortConcerns(showFailureToast: boolean): Promise<void> {
    await this.homeActions.refreshComfort(showFailureToast);
  }

  private async sendHomeComfortMessage(concern: HomeComfortConcern,
    history: HomeComfortChatMessage[]): Promise<string> {
    return await this.homeActions.sendComfort(concern, history);
  }

  private setHomeRecommendationCompleted(id: string, completed: boolean): void {
    this.homeActions.completeRecommendation(id, completed);
  }

  private clearCloudDebugImage(): void {
    this.cloudDebugImagePath = '';
  }

  // 将 ASCII tab 资源名映射到静态 $r 引用，避免直接引用中文资源文件名。
  @Builder HomeTabContent() {
    TabContent() {
      HomePage({
        onOpenMailSettings: (): void => {
          this.openSettingsFromTab(SettingsSectionId.MailAnalysis, MainTabIndex.Home);
        },
        onMailChanged: (): void => { this.reloadDataManagerViewModels(); },
        onOpenCalendarSettings: (): void => {
          this.openSettingsFromTab(SettingsSectionId.CalendarAnalysis, MainTabIndex.Home);
        },
        navigationBottomInset: this.tabPresentation.inset(),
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
        travelJourneys: this.travelJourneys,
        travelJourneysLoading: this.travelJourneysLoading,
        travelJourneyError: this.travelJourneyError,
        onNewTravelPlan: (): void => {
          TravelChatEntry.newPlan();
        },
        onOpenTravelPlan: (planId: string, stepId?: string): void => {
          this.openTravelPlan(planId, stepId);
        },
        onCancelTravelPlanning: (taskId: string): void => {
          this.cancelTravelPlanning(taskId);
        },
        onRetryTravelPlanning: (taskId: string): void => {
          this.retryTravelPlanning(taskId);
        },
        onDismissFailedTravel: (taskId: string): void => {
          void this.settleTravelAction(this.pageBundle.travelJourney.dismissFailed(taskId));
        },
        onTravelJourneyChat: (journey: TravelJourneyView, action: TravelJourneyChatAction): void => {
          this.openTravelJourneyChat(journey, action);
        },
        onExecuteAgentTask: async (taskDescription: string, keepTargetAppAfterFinish: boolean) => {
          await this.runHomeRecommendationAgentTask(taskDescription, keepTargetAppAfterFinish);
        },
        avatarVersions: this.homeData.avatarVersions,
        onGenerateAvatar: async (mode: AvatarGenerationMode, sourceImage: string) => {
          await this.generateHomeAvatar(mode, sourceImage);
        },
        onSaveAvatarReferencePhoto: async (sourceImage: string): Promise<string> => {
          return await this.saveHomeAvatarReferencePhoto(sourceImage);
        },
        momentRecommendations: this.momentRecommendations,
        momentFeedbackHistory: this.momentFeedbackHistory,
        onMomentFeedback: (poolItemId: string, kind: string): Promise<void> => {
          return this.onMomentRecommendationFeedback(poolItemId, kind);
        },
        onRecordMealPhoto: (source: string): Promise<void> => {
          return this.recordMealFromPhoto(source);
        },
        onRecordMealText: (): void => {
          if (this.cloudThinking) { showToastSafely('助手正在处理上一条消息，稍后再记', 1800); return; }
          this.currentTab = this.pageLifecycle.setTab(MainTabIndex.Chat).tab;
        }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabPresentation.tabBar(MainTabIndex.Home))
  }

  @Builder CollectionTabContent() {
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
    .tabBar(this.tabPresentation.tabBar(MainTabIndex.Summary))
  }

  @Builder ChatTabContent() {
    TabContent() {
      ChatPage({
        navigationBottomInset: this.tabPresentation.inset(),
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
        onSwitchMode: async (mode: string) => { this.chatSessionActions().switchMode(mode); },
        onOpenSessionDrawer: () => { this.chatSessionDrawerOpen = true; },
        onCloseSessionDrawer: () => { this.chatSessionDrawerOpen = false; },
        onCreateSession: (mode: string) => { this.chatSessionActions().create(mode); },
        onNewSession: () => { this.createNewChatSession(); },
        onCardAction: (message: string, agentId: string) => { this.sendChatCardAction(message, agentId); },
        onSelectSession: async (id: string) => { this.chatSessionActions().select(id); },
        onDeleteSession: async (id: string) => { await this.chatSessionActions().delete(id); },
        onRenameSession: async (id: string, title: string) => {
          return this.chatSessionActions().rename(id, title);
        },
        onToggleSessionPinned: async (id: string) => { this.chatSessionActions().togglePinned(id); },
        onToggleTaskTrace: (id: string) => { this.toggleActiveTaskTrace(id); },
        onToggleThinking: (id: string) => { this.toggleActiveThinking(id); },
        onRunCloudPlanner: async () => { await this.sendChatTextRouted(); },
        onCancelCloudChat: () => { this.cancelCurrentCloudChat(); },
        onSubmitCloudTask: async () => { await this.sendChatTextRouted(); },
        onTakePhotoAttachment: async () => { await this.chatAttachmentActions().takePhoto(); },
        onPickImageAttachment: async () => { await this.chatAttachmentActions().pickPhotos(); },
        onClearImageAttachment: () => { this.clearActivePendingChatImageUris(); },
        onClearCloudDebugImage: () => { this.clearCloudDebugImage(); },
        onToggleVoiceInput: async () => { await this.chatVoiceActions().toggle(); },
        onStopVoiceInput: async () => { await this.chatVoiceActions().stop(); },
        onPlayVoiceMessage: async (messageId: string, text: string) => {
          await this.chatVoiceActions().play(messageId, text);
        },
        onReplayVoiceMessage: async (messageId: string, text: string) => {
          await this.chatVoiceActions().replay(messageId, text);
        }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabPresentation.tabBar(MainTabIndex.Chat))
  }

  @Builder AgentsTabContent() {
    TabContent() {
      AgentsPage({
        mealRecordsRevision: this.healthMealsRevision,
        onCancelPending: (): void => { this.agentPageActions.cancelActive(); },
        loadMeals: async (): Promise<MealRecord[]> => {
          await this.prepareHealthRecords(); return this.agentPageActions.mealRecords();
        },
        saveMeal: async (id: string, draft: MealDraft, images: string[], canContinue?: () => boolean): Promise<void> => {
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          await this.prepareHealthRecords();
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          await this.agentPageActions.saveMeal(id, draft, images);
        },
        deleteMeal: async (id: string, canContinue?: () => boolean): Promise<void> => {
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          await this.prepareHealthRecords();
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          await this.agentPageActions.deleteMeal(id);
        },
        weightRecordsRevision: this.healthWeightRecordsRevision,
        loadWeights: async (): Promise<WeightRecord[]> => {
          await this.prepareHealthRecords();
          return this.agentPageActions.weightRecords();
        },
        saveWeight: async (id: string, version: number, input: WeightSaveInput, canContinue?: () => boolean): Promise<WeightRecord | null> => {
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          await this.prepareHealthRecords();
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          return this.agentPageActions.saveWeight(id, version, input);
        },
        deleteWeight: async (id: string, canContinue?: () => boolean): Promise<void> => {
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          await this.prepareHealthRecords();
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          await this.agentPageActions.deleteWeight(id);
        },
        loadReport: async (type: ReportPeriodType, anchor: string, canContinue?: () => boolean): Promise<HealthReport> => {
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          await this.prepareHealthRecords();
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          return this.agentPageActions.healthReport(type, anchor);
        },
        loadAnalysis: async (date: string, canContinue?: () => boolean): Promise<DailyNutritionAnalysis | null> => {
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          await this.prepareHealthRecords();
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          return this.agentPageActions.healthDailyAnalysis(date);
        },
        overviews: this.agentOverviews,
        isActive: this.pageLifecycleState.visible && this.currentTab === MainTabIndex.Agents,
        initialAgentId: this.agentRouteTargetId,
        messageRequest: this.agentMessageRequest,
        navigationBottomInset: this.tabPresentation.inset(),
        loadDetail: (agentId: string): AgentDetail => {
          return this.agentPageActions.detail(agentId);
        },
        loadChatHistory: async (agentId: string): Promise<AgentChatTurn[]> => {
          return await this.agentPageActions.history(agentId);
        },
        clearChat: async (agentId: string): Promise<void> => { await this.agentPageActions.clearChat(agentId); },
        pickImages: (maxCount: number): Promise<string[]> => {
          return this.agentPageActions.pickImages(maxCount);
        },
        selectAttachments: (source: string, current: string[]): Promise<string[]> => this.selectAgentAttachments(source, current),
        sendChat: async (agentId: string, text: string, imageUris: string[], onText?: (text: string) => void, canContinue?: () => boolean): Promise<string> => {
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          if (agentId === 'health') await this.prepareHealthRecords();
          if (canContinue !== undefined && !canContinue()) throw new AgentOperationCancelledError();
          return this.agentPageActions.sendChat(agentId, text, imageUris, onText);
        }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabPresentation.tabBar(MainTabIndex.Agents))
  }

  // 「任务」页（参考上游）：GUI 采集任务列表、配置、单个/批量运行、采集提醒与结果文件查看。
  @Builder TaskTabContent() {
    TabContent() {
      TaskPage({
        active: this.pageLifecycleState.visible && this.currentTab === MainTabIndex.Task,
        taskScene: $taskScene,
        configViewOpen: $taskConfigViewOpen,
        onRunPhoneWorkflow: async (task: WorkflowTask, cancellation: WorkflowCancellation): Promise<void> => {
          await this.mobileCapability.runWorkflow(task, cancellation);
        },
        onSyncCollectedTasks: async (): Promise<void> => {
          await this.syncCollectedWorkflowTasks();
        },
        // 任务页的停止按钮：取消信号交给 Harness，再由取消令牌传到引擎。
        onCancelActiveTask: (): void => { this.mobileCapability.cancelActive('cancelled_by_user'); }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabPresentation.tabBar(MainTabIndex.Task))
  }

  @Builder SettingsTabContent() {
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
        onSelectSection: (section: number): void => { this.settingsSelection = this.settingsActions.select(section); },
        onScrollTargetChange: (target: number): void => { this.settingsSelection = this.settingsActions.scrollTarget(target); },
        cloudOutput: $cloudOutput,
        onTestCloudPlanner: async () => { await this.testCloudPlanner(); }
      })
    }.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    .tabBar(this.tabPresentation.tabBar(MainTabIndex.Mine))
  }

  @Builder MainTabContents() {
    this.HomeTabContent();
    this.CollectionTabContent();
    this.ChatTabContent();
    this.AgentsTabContent();
    this.TaskTabContent();
    this.SettingsTabContent();
  }

  build() {
    Stack() {
      DuplicateRecordHost()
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

        DataManagerProgressOverlay({ dataSyncState: this.dataSyncState, memoryElapsedSeconds: this.memoryElapsedSeconds,
          memoryModelActivities: this.memoryModelActivities, debugEnabled: this.debugEnabled,
          startupSourceSyncEnabled: this.startupSourceSyncEnabled, onDisableStartup: (): void => this.disableDailyStartupSync(),
          onDismiss: (): void => { this.dataSyncState = this.mainDataSyncViewModel.setFailed(false); },
          onRetry: (): void => {
            this.dataSyncState = this.mainDataSyncViewModel.setFailed(false);
            this.retryMemoryOperation().catch((e: Error) => { dataManagerError('retry refreshDataManager failed: ' + e.message); });
          } })
        SyncReminderOverlay({ syncReminderState: this.syncReminderState,
          onDismiss: (startSync: boolean): void => this.dismissSyncReminder(startSync),
          onToggleSuppressed: (): void => this.toggleSyncReminderSuppressed() })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppTheme.pageBackground(this.currentPageBackgroundColor()))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}

