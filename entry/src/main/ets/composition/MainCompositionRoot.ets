import { HomeDataQueryAdapter } from '../adapters/data/HomeDataQueryAdapter';
import { MainTabPresentationActions } from '../services/home/MainTabPresentationActions';
import { SettingsPageActions } from '../services/settings/SettingsPageActions';
import { RecommendationPageActions } from '../services/recommend/RecommendationPageActions';
import { AgentPageActions } from '../services/agent/AgentPageActions';
import { DataManagerPageActions } from '../services/data/DataManagerPageActions';
import { HomePageActions, HomePageActionBindings } from '../services/home/HomePageActions';
import { HomeDataPageActions, HomeDataPageActionBindings, HomeDataInitializerPort } from '../services/home/HomeDataPageActions';
import { AgentNavigationActions, AgentNavigationBindings } from '../services/agent/AgentNavigationActions';
import { PhoneGuiTaskPort, buildPhoneGuiRoutingPromptBlock, createPhoneGuiTaskTool } from '../agents/phone/PhoneGuiTaskTool';
import { TaskManager } from '../agent-core/task/TaskManager';
import { ManagedResourceScheduler } from '../agent-core/runtime/OperationConcurrency';
import { MobileCapability, MobileCapabilityBindings } from '../capabilities/mobile/MobileCapability';
import { MobileCapabilityBridge } from '../capabilities/mobile/MobileCapabilityBridge';
import { PhoneGuiEngine } from '../capabilities/mobile/PhoneGuiEngine';
import { PhoneWorkflowEngine } from '../capabilities/mobile/PhoneWorkflowEngine';
import { TaskAuditAdapter } from '../adapters/agent/TaskAuditAdapter';
import { TaskConfirmationAdapter } from '../adapters/agent/TaskConfirmationAdapter';
import { TravelPlanStoreAdapter } from '../adapters/agent/TravelPlanStoreAdapter';
import { TravelCancellationScope } from '../adapters/agent/TravelCancellationScope';
import { TravelHarnessAdapter } from '../adapters/agent/TravelHarnessAdapter';
import { TravelPlanningBridge } from '../adapters/agent/TravelPlanningBridge';
import { TravelJourneyAdapter } from '../adapters/home/TravelJourneyAdapter';
import { TravelPlanAdapter } from '../adapters/travel/TravelPlanAdapter';
import { TravelPlanViewModel } from '../services/travel/TravelPlanViewModel';
import type { TravelJourneyPort } from '../ports/home/TravelJourneyPort';
import { AmapTravelMapAdapter } from '../adapters/platform/AmapTravelMapAdapter';
import { TravelMemoryAdapter } from '../adapters/platform/TravelMemoryAdapter';
import { CloudTravelGuideAdapter } from '../adapters/model/CloudTravelGuideAdapter';
import { TravelPlanningService } from '../domain/travel/TravelPlanningService';
import type { TripPlan } from '../domain/travel/TripPlan';
import { configuredEndpointSecretOrDefault } from '../config/DefaultEndpointConfig';
import { DEFAULT_GALLERY_AMAP_WEB_KEY } from '../utils/gallery/GallerySettingsDefaults';
import { PiDomainEventPublisher } from '../intelligence/PiDomainEventPublisher';
import { piTripCancelledRecord, piTripConfirmedRecord } from '../intelligence/domains/travel/PiTravelDomain';
import { TaskControlOverlay } from '../services/agent/TaskControlOverlay';
import nativeApi from 'libentry.so';
import { SourceSyncPageActions } from '../services/data/SourceSyncPageActions';
import { StartupSyncActions, StartupSyncActionBindings } from '../services/data/StartupSyncActions';
import { AvatarPageActions, AvatarPageActionBindings } from '../services/avatar/AvatarPageActions';
import { ChatVoiceActions, ChatVoiceActionBindings } from '../services/chat/ChatVoiceActions';
import { ChatAttachmentActions, ChatAttachmentActionBindings } from '../services/chat/ChatAttachmentActions';
import { ChatSessionActions, ChatSessionActionBindings } from '../services/chat/ChatSessionActions';
import { ChatConversationActions, ChatConversationActionBindings } from '../services/chat/ChatConversationActions';
import { AiAccessAdapter, AiAuthorizationAdapter } from '../adapters/platform/AiAccessAdapter';
import { VoiceTtsAssetAdapter } from '../adapters/voice/VoiceTtsAssetAdapter';
import { MicrophonePermissionAdapter } from '../adapters/voice/MicrophonePermissionAdapter';
import { HarmonySpeechRecognizerAsrProvider } from '../utils/voice/HarmonySpeechRecognizerAsrProvider';
import { HarmonyAudioPlayback } from '../utils/voice/HarmonyAudioPlayback';
import { HarmonyPcmStreamPlayback } from '../utils/voice/HarmonyPcmStreamPlayback';
import { MimoVoiceClient } from '../utils/voice/MimoVoiceClient';
import { AiAccessPort, AI_LOGIN_REQUIRED_MESSAGE } from '../ports/platform/AiAccessPort';
import { MainDataManagerService } from '../services/data/MainDataManagerService';
import { MainDataLifecyclePort } from '../ports/data/MainDataLifecyclePort';
import { HomeComfortCachePort, MainHomeViewModel } from '../services/home/MainHomeViewModel';
import { HomeComfortConversationPort } from '../ports/home/HomeComfortConversationPort';
import { HomeComfortConcernStore } from '../adapters/home/HomeComfortConcernStore';
import { HomeComfortChatStore } from '../pages/home/HomeComfortChatStore';
import { HomePlannerAdapter } from '../adapters/model/HomePlannerAdapter';
import { HomeTaskSuggestionUseCase } from '../usecases/home/HomeTaskSuggestionUseCase';
import { CloudModelClient } from '../utils/CloudModelClient';
import { CloudModelConfig, cloudPlannerApiKey } from '../ports/model/CloudModelConfig';
import { DataManagerModelConfig } from '../domain/data/SyncTypes';
import { ProfileShareAnalysisConfig } from '../ports/share/ProfileShareAnalysisPort';
import { MainCloudGateway } from '../ports/model/MainCloudGateway';
import { NutritionSummaryService } from '../services/health/NutritionSummaryService';
import { AvatarDataAdapter } from '../adapters/data/AvatarDataAdapter';
import { MainAvatarService } from '../services/avatar/MainAvatarService';
import { AvatarCommandPort } from '../ports/data/AvatarCommandPort';
import { HomeComfortConcernUseCase } from '../usecases/home/HomeComfortConcernUseCase';
import { HomeComfortChatUseCase } from '../usecases/home/HomeComfortChatUseCase';
import { ChatSummaryAdapter } from '../adapters/model/ChatSummaryAdapter';
import { ChatContextSummaryUseCase } from '../usecases/chat/ChatContextSummaryUseCase';
import { PlannerConnectionTestUseCase } from '../usecases/model/PlannerConnectionTestUseCase';
import { ChatRunControlAdapter } from '../adapters/model/ChatRunControlAdapter';
import { MainChatRunStateService } from '../services/chat/MainChatRunStateService';
import { MainDataSyncViewModel } from '../services/home/MainDataSyncViewModel';
import { MainSourceSyncService } from '../services/data/MainSourceSyncService';
import { SourceSyncPort } from '../ports/data/SourceSyncPort';
import { CalendarSourceAdapter } from '../adapters/data/CalendarSourceAdapter';
import { DataSyncProgressProjector } from '../services/data/DataSyncProgressProjector';
import { DataSyncOutcomePolicy } from '../services/data/DataSyncOutcomePolicy';
import { DataSyncCommandService, DataSyncConfigPort } from '../services/data/DataSyncCommandService';
import { DataSyncRetryPolicy } from '../services/data/DataSyncRetryPolicy';
import { DataSyncLifecycleService } from '../services/data/DataSyncLifecycleService';
import { DataSyncStartupOutcomePolicy } from '../services/data/DataSyncStartupOutcomePolicy';
import { DataSyncManualOutcomePolicy } from '../services/data/DataSyncManualOutcomePolicy';
import { HomeDateRefreshTimer } from '../services/home/HomeDateRefreshTimer';
import { SystemPeriodicScheduler } from '../adapters/platform/SystemPeriodicScheduler';
import { SystemWallClock } from '../adapters/platform/SystemWallClock';
import { SyncProgressTimer } from '../services/data/SyncProgressTimer';
import { HomeAiPort } from '../ports/model/HomeAiPort';
import { HomeAiAdapter } from '../adapters/model/HomeAiAdapter';
import { readChatCloudConfig } from '../utils/ChatCloudConfig';
import { initializeMainSettingsStorage } from '../adapters/platform/MainSettingsBootstrap';
import { MainSettingsAdapter } from '../adapters/platform/MainSettingsAdapter';
import { PersonalMemoryAdapter } from '../adapters/platform/PersonalMemoryAdapter';
import { MainSettingsPort } from '../ports/data/MainSettingsPort';
import { CloudConfigAdapter } from '../adapters/model/CloudConfigAdapter';
import { CloudConfigPort } from '../ports/model/CloudConfigPort';
import { ImageEncodingPort } from '../ports/platform/ImageEncodingPort';
import { AgentImageEncoder } from '../adapters/agent/AgentImageEncoder';
import { common } from '@kit.AbilityKit';
import { ChatCameraPort } from '../ports/platform/ChatCameraPort';
import { ChatCameraAdapter } from '../adapters/platform/ChatCameraAdapter';
import { PhotoPickerPort } from '../ports/platform/PhotoPickerPort';
import { GalleryPhotoPicker } from '../utils/gallery/GalleryPhotoPicker';
import { RecommendationPort } from '../ports/recommend/RecommendationPort';
import { RecommendationAdapter } from '../adapters/recommend/RecommendationAdapter';
import { IntelligenceRecommendationAdapter } from '../intelligence/IntelligenceRecommendationAdapter';
import { IntelligenceDataAdapter } from '../intelligence/IntelligenceDataAdapter';
import { QueryOptions, QueryResult } from '../datamanager/DataManagerTypes';
import { RecService } from '../recommend/RecService';
import { MealScenario } from '../recommend/meal/MealScenario';
import { ExpressScenario } from '../recommend/express/ExpressScenario';
import { TripScenario } from '../recommend/trip/TripScenario';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { RecScenarioDeps } from '../recommend/RecTypes';
import { TripProbeService } from '../services/recommend/TripProbeService';
import { TripProbeAdapter } from '../adapters/recommend/TripProbeAdapter';
import { RecommendationScenarioAdapter } from '../adapters/recommend/RecommendationScenarioAdapter';
import { AgentMemoryEntry } from '../services/agent/AgentMemory';
import { RecommendationScenarioPort } from '../ports/recommend/RecommendationScenarioPort';
import { AgentRunService } from '../services/agent/AgentRunService';
import { MainChatRunService } from '../services/chat/MainChatRunService';
import { MainChatRunPort } from '../ports/chat/MainChatRunPort';
import { ChatOrchestrator } from '../services/chat/ChatOrchestrator';
import { DataManagerFileStoreAdapter } from '../adapters/agent/DataManagerFileStoreAdapter';
import { FileStorePort } from '../agent-core/ports/AgentPorts';
import { AgentScopeFactory } from '../agent-core/module/AgentScopeFactory';
import { ProfileShareAnalysisService } from '../services/share/ProfileShareAnalysisService';
import { ProfileShareViewModel } from '../services/share/ProfileShareViewModel';
import { ProfileShareStreamService } from '../services/share/ProfileShareStreamService';
import { ShareImageNavigationCoordinator } from '../services/share/ShareImageNavigationCoordinator';
import { ShareImageRouteAdapter } from '../adapters/platform/ShareImageRouteAdapter';
import { ShareImageNavigationPort } from '../ports/share/ShareImageNavigationPort';
import { ChatStreamDisplaySnapshot } from '../domain/chat/ChatStreamDisplayPacer';
import { ChatHandoffAgent } from '../domain/chat/ChatHandoffPolicy';
import { AgentOverview } from '../domain/agent/AgentTypes';
import { ProfileShareSnapshotService } from '../services/share/ProfileShareSnapshotService';
import { ProfileShareTextService } from '../services/share/ProfileShareTextService';
import { ProfileShareContextService } from '../services/share/ProfileShareContextService';
import { OperationMonotonicClock, OperationScheduler } from '../adapters/platform/OperationTimingAdapter';
import { OperationResourceAlertAdapter } from '../adapters/platform/OperationResourceAlertAdapter';
import { ScopedModelOperationRunner } from '../adapters/model/ScopedModelOperationRunner';
import { ModelOperationRunnerPort } from '../ports/model/ModelOperationRunnerPort';
import { MainChatSessionViewModel } from '../services/chat/MainChatSessionViewModel';
import { ChatMessageIdAdapter } from '../adapters/chat/ChatMessageIdAdapter';
import { CloudLogAdapter } from '../adapters/chat/CloudLogAdapter';
import { CloudLogViewModel } from '../services/chat/CloudLogViewModel';
import { StartupSyncSettingAdapter } from '../adapters/data/StartupSyncSettingAdapter';
import { StartupSyncSettingViewModel } from '../services/data/StartupSyncSettingViewModel';
import { SyncReminderAdapter } from '../adapters/data/SyncReminderAdapter';
import { SyncReminderViewModel } from '../services/data/SyncReminderViewModel';
import { PageBootstrapPort } from '../ports/home/PageBootstrapPort';
import { PageBootstrapAdapter } from '../adapters/platform/PageBootstrapAdapter';
import { PageWindowAdapter } from '../adapters/platform/PageWindowAdapter';
import { PageWindowViewModel } from '../services/home/PageWindowViewModel';
import { AgentRouteAdapter } from '../adapters/agent/AgentRouteAdapter';
import { AgentRouteViewModel } from '../services/agent/AgentRouteViewModel';
import { UIContext } from '@kit.ArkUI';
import { ChatDisplayViewModel } from '../services/chat/ChatMessageProjection';
import { ChatAttachmentViewModel } from '../services/chat/ChatAttachmentViewModel';
import { PrepareAvatarImageUseCase } from '../usecases/avatar/PrepareAvatarImageUseCase';
import { ChatImageContextUseCase } from '../usecases/chat/ChatImageContextUseCase';
import { ChatRequestPreparationUseCase } from '../usecases/chat/ChatRequestPreparationUseCase';
import { HomeStartupViewModel } from '../services/home/HomeStartupViewModel';
import { MainAgentViewModel } from '../services/agent/MainAgentViewModel';
import { MainVoiceViewModel } from '../services/voice/MainVoiceViewModel';
import { PlannerTestPreflight, PlannerTestViewModel } from '../services/chat/PlannerTestViewModel';
import { MainChatExecutionAdapter } from '../adapters/chat/MainChatExecutionAdapter';
import { MainChatExecutionPort } from '../ports/chat/MainChatExecutionPort';
import { MainChatPreflight, MainChatViewModel } from '../services/chat/MainChatViewModel';
import { MainAvatarViewModel } from '../services/avatar/MainAvatarViewModel';
import { MainRecommendationViewModel } from '../services/recommend/MainRecommendationViewModel';
import { MainPageLifecycleViewModel } from '../services/home/MainPageLifecycleViewModel';
import { MainPageViewModel } from '../services/home/MainPageViewModel';
import { PageResourceCoordinator } from '../services/home/PageResourceCoordinator';
import { PageResourceActions, PageResourcePort } from '../ports/home/PageResourcePort';
import { MainSettingsNavigationViewModel } from '../services/settings/MainSettingsNavigationViewModel';
import { PersonalMemoryViewModel } from '../services/settings/PersonalMemoryViewModel';
import { isSettingsSectionSelected, settingsParentSection } from '../domain/settings/SettingsNavigationPolicy';
import { MainTabIndex } from '../domain/home/MainTabIndex';
import { ChatSessionAdapter } from '../adapters/chat/ChatSessionAdapter';
import { ManagedConcurrencyLimiter } from '../agent-core/runtime/OperationConcurrency';
import { AgentConcurrencyAdapter } from '../adapters/agent/AgentConcurrencyAdapter';
import { AgentRecoveryRegistry } from '../agent-core/runtime/AgentRecoveryRegistry';
import { ManagedOperation } from '../agent-core/runtime/OperationLifecycle';
import { AgentCompositionService } from '../services/agent/AgentCompositionService';
import { AgentWorkspaceService } from '../services/agent/AgentWorkspaceService';
import { AgentWorkspacePort } from '../ports/agent/AgentWorkspacePort';
import { RecommendationCoordinatorBindings, RecommendationCoordinatorService } from '../services/recommend/RecommendationCoordinatorService';
import { RecommendationCoordinatorPort } from '../ports/recommend/RecommendationCoordinatorPort';
import { buildRecommendationTriggers } from '../recommend/RecommendationTriggerPolicy';
import { RecPoolItem, RecTrigger } from '../recommend/RecTypes';
import { MainChatStreamPersistenceService } from '../services/chat/MainChatStreamPersistenceService';
import { ChatStreamPersistencePort } from '../ports/chat/ChatStreamPersistencePort';
import { ChatRunStatePort } from '../ports/chat/ChatRunStatePort';
import { MainChatStreamRun, MainChatStreamViewModel } from '../services/chat/MainChatStreamViewModel';
import { MainVoiceService } from '../services/voice/MainVoiceService';
import { ProfileKnockShareService } from '../utils/ProfileKnockShareService';
import { ProfileKnockShareAdapter } from '../adapters/platform/ProfileKnockShareAdapter';
import { ProfileKnockSharePort } from '../ports/share/ProfileKnockSharePort';
import { ChatContextSummaryFallbackUseCase } from '../usecases/chat/ChatContextSummaryFallbackUseCase';
import { ChatContextComposer } from '../services/chat/ChatContextComposer';
import { ChatContextBudgetSettings } from '../domain/chat/ChatContextBudget';
import { ChatSessionViewState } from '../domain/chat/ChatSessionViewState';
import { ChatVoiceMetadata, VoiceSessionSnapshot } from '../domain/chat/VoiceInteractionTypes';
import { CHAT_MODE_CLOUD_AGENT } from '../domain/chat/ChatMode';
import { ChatMessage } from '../domain/chat/ChatSessionTypes';
import { CloudChatMessage, CloudModelPort } from '../ports/model/CloudModelPort';
import { AppLogger } from '../utils/AppLogger';
import { HealthMealService } from '../services/health/HealthMealService';
import { HarmonyIntelligenceRuntime } from '../intelligence/HarmonyIntelligenceRuntime';
import { PiHealthRecordObserver } from '../intelligence/PiHealthRecordObserver';
import { MealRecord, MealFood } from '../domain/health/MealModels';
import { ExpressRecordService } from '../services/records/ExpressRecordService';
import { personalIntelligenceSession } from '../intelligence/IntelligenceSession';
import { recordOwnerKey } from '../domain/records/RecordOwnerKey';
import { ChatVoiceOrchestrator } from '../services/voice/ChatVoiceOrchestrator';
import { ChatVoiceOrchestratorHost, ChatVoiceTtsConfig, VoiceConfigPort, VoiceConversationPort, VoiceEventPort, VoiceHostPort, VoiceRuntimePort } from '../ports/voice/VoiceHostPort';
import { MainVoicePort } from '../ports/voice/MainVoicePort';
import { VoiceSessionPort } from '../ports/voice/VoiceSessionPort';
import { PersonalMemoryAgentService } from '../agents/personal-memory/PersonalMemoryAgentService';
import { DataManagerFacade } from '../datamanager/DataManagerFacade';
import { DataPipelineModelClient } from '../datamanager/DataPipelineModelClient';
import { ChatToolRegistry, createDefaultChatToolRegistry } from '../utils/ChatToolRegistry';
import { ChatSystemPromptContextPort, ChatSystemPromptPort } from '../ports/chat/ChatSystemPromptPort';
import { ChatSystemPromptUseCase } from '../usecases/chat/ChatSystemPromptUseCase';
import { buildUserProfilePromptBlock } from '../utils/UserProfilePrompt';
import { AvatarForegroundAdapter } from '../adapters/data/AvatarForegroundAdapter';
import { AvatarForegroundViewModel } from '../services/avatar/AvatarForegroundViewModel';
import { ConfiguredSourceSyncUseCase } from '../usecases/data/ConfiguredSourceSyncUseCase';
import { MemoryRefreshAdapter } from '../adapters/data/MemoryRefreshAdapter';
import { SourceMemoryRefreshAdapter } from '../adapters/data/SourceMemoryRefreshAdapter';
import { SourceMemoryRefreshPort } from '../ports/data/SourceMemoryRefreshPort';
import { SourceMemoryRefreshUseCase } from '../usecases/data/SourceMemoryRefreshUseCase';
import { StartupConsentBindings, StartupConsentCallbacks } from '../ports/data/StartupConsentPort';
import { StartupConsentUseCase } from '../usecases/data/StartupConsentUseCase';
import { NotificationStatusAdapter } from '../adapters/platform/NotificationStatusAdapter';
import { CollectionReminderAdapter } from '../adapters/data/CollectionReminderAdapter';
import { CollectionReminderPort } from '../ports/data/CollectionReminderPort';
import { MemoryRefreshUseCase } from '../usecases/data/MemoryRefreshUseCase';
import { ManualMemorySyncUseCase } from '../usecases/data/ManualMemorySyncUseCase';
import { ManualMemorySyncPort } from '../ports/data/ManualMemorySyncPort';
import { SyncMetricsFactoryPort, SyncMetricsPort } from '../ports/data/SyncMetricsPort';
import { SyncMetrics } from '../datamanager/SyncMetrics';
import { StartupSourceActionsUseCase } from '../usecases/data/StartupSourceActionsUseCase';
import { StartupSourcePreparationUseCase } from '../usecases/data/StartupSourcePreparationUseCase';
import { SingleSourceSyncUseCase } from '../usecases/data/SingleSourceSyncUseCase';
import { PhotoTimePort } from '../ports/platform/PhotoTimePort';
import { photoTakenAtIso } from '../domain/health/PhotoTime';

class MainSyncMetricsFactory extends SyncMetricsFactoryPort {
  create(): SyncMetricsPort { return new SyncMetrics(); }
}

class MainChatSystemPromptContext extends ChatSystemPromptContextPort {
  private readonly context: () => common.Context;
  private readonly data: MainDataManagerService;
  private readonly routing: () => string;
  constructor(context: () => common.Context, data: MainDataManagerService,
    routing: () => string) {
    super(); this.context = context; this.data = data; this.routing = routing;
  }
  userProfileBlock(): string { return buildUserProfilePromptBlock(this.context()); }
  indexedProfileMarkdown(): string { return this.data.isReady() ? this.data.loadProfileMarkdown() : ''; }
  routingBlock(): string {
    return this.routing();
  }
  reportProfileReadFailure(error: Error): void {
    AppLogger.warnCause('CloudAgent', 'load profile markdown failed', error);
  }
}

export class MainDataBundle {
  readonly dataManager: MainDataLifecyclePort;
  readonly home: MainHomeViewModel;
  readonly syncViewModel: MainDataSyncViewModel;
  readonly sourceSync: SourceSyncPort;
  readonly sourceMemoryRefresh: SourceMemoryRefreshPort;
  private readonly data: MainDataManagerService;

  constructor(data: MainDataManagerService, home: MainHomeViewModel, syncViewModel: MainDataSyncViewModel,
    sourceSync: SourceSyncPort, sourceMemoryRefresh: SourceMemoryRefreshPort) {
    this.data = data; this.dataManager = data; this.home = home; this.syncViewModel = syncViewModel;
    this.sourceSync = sourceSync; this.sourceMemoryRefresh = sourceMemoryRefresh;
  }
  createChatSystemPrompt(context: () => common.Context, routing: () => string): ChatSystemPromptPort {
    return MainCompositionRoot.createChatSystemPrompt(context, this.data, routing);
  }
  createAvatarForeground(): AvatarForegroundViewModel { return MainCompositionRoot.createAvatarForeground(this.data); }
  createAvatarService(): AvatarCommandPort { return MainCompositionRoot.createAvatarService(this.data); }
  createRecommendationCoordinator(dependencies: MainPageDependencies, filesDir: string,
    context: () => common.UIAbilityContext, healthMemory: () => AgentMemoryEntry[], key: () => string,
    setItems: (items: RecPoolItem[]) => void, logError: (scope: string, error: Error) => void): RecommendationCoordinatorPort {
    return dependencies.createRecommendationCoordinator(filesDir, this.data, context, healthMemory, key, setItems, logError);
  }
  createRecommendationViewModel(dependencies: MainPageDependencies, context: () => common.UIAbilityContext,
    healthMemory: () => AgentMemoryEntry[], key: () => string, setItems: (items: RecPoolItem[]) => void,
    logError: (scope: string, error: Error) => void): MainRecommendationViewModel {
    return new MainRecommendationViewModel(
      (filesDir: string, publish: (items: RecPoolItem[]) => void): RecommendationCoordinatorPort =>
        dependencies.createRecommendationCoordinator(filesDir, this.data, context, healthMemory, key, publish, logError),
      setItems, new SystemWallClock());
  }
}

export class MainModelBundle {
  private readonly gateway: MainCloudGateway;
  private readonly cloudConfig: CloudConfigPort;
  readonly model: CloudModelPort;
  constructor(gateway: MainCloudGateway, cloudConfig: CloudConfigPort) {
    this.gateway = gateway; this.model = gateway; this.cloudConfig = cloudConfig;
  }
  syncModelConfig(): DataManagerModelConfig { return this.cloudConfig.syncModel(); }
  chatReady(): boolean { return this.cloudConfig.chatReady(); }
  plannerReady(): boolean { return this.cloudConfig.plannerReady(); }
  plannerEndpoint(): string { return this.cloudConfig.read().plannerBaseUrl; }
  /**
   * 记录完成后刷新营养总结（事件驱动）：端侧算结构化统计 → 模型写成一句建议 → 落盘。
   * 指纹幂等：餐食记录没变不重算；首页刷新只读文件，不调模型。
   */
  async refreshNutritionSummary(filesDir: string): Promise<void> {
    let records = await HealthMealService.forDirectory(filesDir).list();
    await new NutritionSummaryService(filesDir, new DataManagerStorage()).refresh(records, this.cloudConfig.read(), this.gateway);
  }
  private shareAnalysisConfig(): ProfileShareAnalysisConfig {
    let config = this.cloudConfig.read();
    return { baseUrl: config.plannerBaseUrl, apiKey: cloudPlannerApiKey(config), model: config.plannerModel };
  }
  createDataBundle(conversation: HomeComfortConversationPort, context: () => common.UIAbilityContext,
    access: AiAccessPort): MainDataBundle {
    return MainCompositionRoot.createDataBundle(this.gateway, conversation, context, access);
  }
  createChatRunState(): ChatRunStatePort { return MainCompositionRoot.createChatRunState(this.gateway); }
  createProfileShareViewModel(onFlush: (sessionId: string, messageId: string, content: string) => void,
    onDisplay: (snapshot: ChatStreamDisplaySnapshot) => void, onActive: (active: boolean) => void): ProfileShareViewModel {
    return MainCompositionRoot.createProfileShareViewModel(this.gateway, onFlush, onDisplay, onActive,
      (): ProfileShareAnalysisConfig => this.shareAnalysisConfig());
  }
  createAgentWorkspace(dependencies: MainPageDependencies, filesDir: string, config: () => CloudModelConfig,
    cloudReady: () => boolean, registry: ChatToolRegistry): AgentWorkspacePort {
    return dependencies.createAgentWorkspace(filesDir, this.gateway, config, cloudReady, registry);
  }
  createAgentViewModel(dependencies: MainPageDependencies): MainAgentViewModel {
    return new MainAgentViewModel((filesDir: string): AgentWorkspacePort =>
      dependencies.createAgentWorkspace(filesDir, this.gateway, (): CloudModelConfig => this.cloudConfig.read(),
        (): boolean => this.cloudConfig.chatReady(), dependencies.chatTools()));
  }
  createChatExecution(dependencies: MainPageDependencies, filesDir: () => string,
    handoffAgents: () => ChatHandoffAgent[]): MainChatExecutionPort {
    return new MainChatExecutionAdapter(dependencies.createMainChatRunService(filesDir), this.gateway,
      (): CloudModelConfig => this.cloudConfig.read(),
      (): ChatToolRegistry => dependencies.chatTools(), filesDir, handoffAgents);
  }
  createMainChatViewModel(state: ChatRunStatePort, persistence: ChatStreamPersistencePort,
    sessions: () => MainChatSessionViewModel, execution: MainChatExecutionPort,
    settings: () => ChatContextBudgetSettings, prompt: ChatSystemPromptPort, encoder: ImageEncodingPort,
    preflight: MainChatPreflight): MainChatViewModel {
    return new MainChatViewModel(state, persistence, sessions,
      (operationId: string): ChatRequestPreparationUseCase => this.createChatRequestPreparation(this.cloudConfig.read(), operationId,
        settings(), prompt.systemMessage(), (): boolean => state.cancelRequested, encoder),
      (thinking: boolean, sessionId: string, messageId: string, generation: number): MainChatStreamRun =>
        MainCompositionRoot.createChatStreamRun(thinking, persistence, sessionId, messageId, execution, state, generation), preflight);
  }
  createPlannerConnectionTest(config: CloudModelConfig): PlannerConnectionTestUseCase {
    return MainCompositionRoot.createPlannerConnectionTestUseCase(this.gateway, config);
  }
  createPlannerTestViewModel(preflight: PlannerTestPreflight): PlannerTestViewModel {
    return MainCompositionRoot.createPlannerTestViewModel(this.gateway, (): CloudModelConfig => this.cloudConfig.read(), preflight);
  }
  createChatContextComposer(config: CloudModelConfig, operationId: string, settings: ChatContextBudgetSettings,
    systemMessage: CloudChatMessage, cancelled: () => boolean): ChatContextComposer {
    return MainCompositionRoot.createChatContextComposer(this.gateway, config, operationId, settings, systemMessage, cancelled);
  }
  createChatRequestPreparation(config: CloudModelConfig, operationId: string, settings: ChatContextBudgetSettings,
    systemMessage: CloudChatMessage, cancelled: () => boolean, encoder: ImageEncodingPort): ChatRequestPreparationUseCase {
    return new ChatRequestPreparationUseCase(this.createChatContextComposer(config, operationId, settings, systemMessage, cancelled),
      MainCompositionRoot.createChatImageContextUseCase(encoder));
  }
}

export class MainPageDependencies {
  private readonly storage: DataManagerStorage = new DataManagerStorage();
  private readonly registry: ChatToolRegistry = createDefaultChatToolRegistry();

  chatTools(): ChatToolRegistry { return this.registry; }
  initializeDataManager(data: MainDataLifecyclePort, filesDir: string): void { data.initialize(filesDir, this.registry); }

  createRecommendationCoordinator(filesDir: string, dataManager: MainDataManagerService,
    context: () => common.UIAbilityContext, healthMemory: () => AgentMemoryEntry[], key: () => string,
    setItems: (items: RecPoolItem[]) => void, logError: (scope: string, error: Error) => void): RecommendationCoordinatorPort {
    let scenarios = this.createRecommendationScenarios(filesDir, dataManager, context,
      (): AgentMemoryEntry[] => HealthMealService.forDirectory(filesDir).snapshot().map((meal: MealRecord): AgentMemoryEntry => ({
        id: meal.id, text: '吃了 ' + meal.foods.map((food: MealFood): string => food.name).join('、'),
        createdAt: meal.eatenAt, source: 'structured-meal:' + meal.category
      })));
    let service = new IntelligenceRecommendationAdapter(context,
      [new MealScenario(this.storage), new ExpressScenario(this.storage, (): string => filesDir),
        new TripScenario(this.storage, (): string => filesDir, (): Promise<void> => TravelJourneyAdapter.reviewWeather())],
      (scenarioId: string): RecScenarioDeps => scenarios.forScenario(scenarioId), (): void => setItems([]),
      (): Promise<void> => new IntelligenceDataAdapter(context).syncQuery((options: QueryOptions): QueryResult => dataManager.queryIndexedEvents(options)));
    let probe = this.createTripProbe(filesDir, context, key);
    return new RecommendationCoordinatorService(service, new RecommendationCoordinatorBindings(
      (_value: boolean): void => {}, setItems, (now: Date): RecTrigger[] => buildRecommendationTriggers(now),
      (port: RecommendationPort, canContinue: () => boolean, operation: ManagedOperation<void>): Promise<void> =>
        probe.run(port, canContinue, operation.cancellation, operation.resources), logError),
      new OperationResourceAlertAdapter());
  }

  createMainChatRunService(filesDir: () => string): MainChatRunPort {
    return MainCompositionRoot.createMainChatRunService(this.storage, filesDir);
  }

  createAgentWorkspace(filesDir: string, client: MainCloudGateway, config: () => CloudModelConfig,
    cloudReady: () => boolean, registry: ChatToolRegistry): AgentWorkspacePort {
    let workspace = MainCompositionRoot.createAgentWorkspace(filesDir, this.storage, client, config, cloudReady);
    workspace.registerRoutingTool(registry);
    return workspace;
  }

  createRecommendationScenarios(filesDir: string, dataManager: MainDataManagerService,
    context: () => common.Context, healthMemory: () => AgentMemoryEntry[]): RecommendationScenarioPort {
    return MainCompositionRoot.createRecommendationScenarios(filesDir, this.storage, dataManager, context, healthMemory);
  }

  createRecommendationPort(filesDir: string, deps: (scenarioId: string) => RecScenarioDeps): RecommendationPort {
    return MainCompositionRoot.createRecommendationPort(this.storage, filesDir, deps);
  }

  createTripProbe(filesDir: string, context: () => common.UIAbilityContext, key: () => string): TripProbeService {
    return MainCompositionRoot.createTripProbe(filesDir, this.storage, context, key);
  }
}

export interface MainChatBundleBindings {
  filesDir: () => string;
  /** 可转交的子助手（id 与显示名称），用于把主助手的口头转交变成真实转交。 */
  handoffAgents?: () => ChatHandoffAgent[];
  initialMode: string;
  settings: () => ChatContextBudgetSettings;
  onFlush: (sessionId: string, messageId: string, content: string, trace: string[]) => void;
  onDisplay: (snapshot: ChatStreamDisplaySnapshot) => void;
}

export class MainChatBundle {
  readonly runState: ChatRunStatePort;
  readonly persistence: ChatStreamPersistencePort;
  readonly chat: MainChatViewModel;
  private currentSessions: MainChatSessionViewModel;
  get sessions(): MainChatSessionViewModel { return this.currentSessions; }

  initializeSessions(filesDir: string, mode: string): ChatSessionViewState {
    this.currentSessions = MainCompositionRoot.createChatSessionViewModel(filesDir, mode);
    return this.currentSessions.initialize();
  }

  constructor(model: MainModelBundle, dependencies: MainPageDependencies, encoder: ImageEncodingPort,
    prompt: ChatSystemPromptPort, bindings: MainChatBundleBindings, preflight: MainChatPreflight) {
    let execution = model.createChatExecution(dependencies, bindings.filesDir, bindings.handoffAgents ?? ((): ChatHandoffAgent[] => []));
    this.currentSessions = MainCompositionRoot.createChatSessionViewModel('', bindings.initialMode);
    this.runState = model.createChatRunState();
    this.persistence = MainCompositionRoot.createChatStream(bindings.onFlush, bindings.onDisplay);
    this.chat = model.createMainChatViewModel(this.runState, this.persistence, (): MainChatSessionViewModel => this.currentSessions, execution,
      bindings.settings, prompt, encoder, preflight);
  }
}

export interface MainPageResourceUiActions {
  chatBusy: (busy: boolean) => void;
  chatCancelled: () => void;
  /** 页面隐藏时是否允许取消聊天。手机 GUI 任务执行期间返回 false：任务需要切到目标应用，对话必须保留到任务结束。 */
  chatCancelAllowed: () => boolean;
  report: (phase: string, name: string, error: Error) => void;
}

export interface MainPageVoiceBindings {
  filesDir: () => string;
  isBusy: () => boolean;
  inputDraft: () => string;
  setInputDraft: (text: string) => void;
  publishSession: (state: ChatSessionViewState) => void;
  onSnapshot: (snapshot: VoiceSessionSnapshot) => void;
  showMessage: (message: string, duration: number) => void;
  onOperationEvent: (operationId: string, status: string) => void;
}

export class MainPageBundle {
  async prepareHealthRecords(filesDir: string): Promise<void> {
    const context = this.recommendationContext();
    // 只认华为账号：未登录直接报错（与主聊天同一套门禁，会核验账号态），不进入身份初始化。
    if (!this.aiAccess.ensure(true)) throw new Error(AI_LOGIN_REQUIRED_MESSAGE);
    await HarmonyIntelligenceRuntime.open(context);
    if (HarmonyIntelligenceRuntime.mayImportLocalData(context)) {
      HealthMealService.authorizeLegacyMigration(filesDir);
      ExpressRecordService.importLegacy(filesDir, new DataManagerStorage(), recordOwnerKey(personalIntelligenceSession.require()));
    }
    const partitions = HarmonyIntelligenceRuntime.foreignMealPartitions(context);
    if (partitions.length > 0) {
      await HealthMealService.forDirectory(filesDir).mergeOtherPartitions(partitions);
    }
  }
  readonly model: MainModelBundle;
  readonly data: MainDataBundle;
  readonly dependencies: MainPageDependencies;
  readonly agent: MainAgentViewModel;
  readonly chatSystemPrompt: ChatSystemPromptPort;
  readonly settingsNavigation: MainSettingsNavigationViewModel;
  readonly syncProgressTimer: SyncProgressTimer;
  readonly imageEncoder: ImageEncodingPort;
  readonly shareImageNavigation: ShareImageNavigationPort;
  readonly startupSyncSetting: StartupSyncSettingViewModel;
  readonly syncReminder: SyncReminderViewModel;
  readonly agentRoute: AgentRouteViewModel;
  readonly homeStartup: HomeStartupViewModel;
  readonly avatarForeground: AvatarForegroundViewModel;
  readonly plannerTest: PlannerTestViewModel;
  readonly chatDisplay: ChatDisplayViewModel;
  readonly cloudLog: CloudLogViewModel;
  readonly pageBootstrap: PageBootstrapPort;
  readonly pageWindow: PageWindowViewModel;
  readonly mainSettings: MainSettingsPort;
  readonly aiAccess: AiAccessPort;
  readonly collectionReminder: CollectionReminderPort;
  readonly chatAttachments: ChatAttachmentViewModel;
  readonly agentAttachments: ChatAttachmentViewModel;
  readonly profileKnockShare: ProfileKnockSharePort;
  readonly voice: MainVoiceViewModel;
  readonly avatar: MainAvatarViewModel;
  readonly lifecycle: MainPageViewModel;
  readonly homeComfortChatStore: HomeComfortChatStore;
  /** 首页的旅程区：读取旅程、取消和重试攻略规划。 */
  readonly travelJourney: TravelJourneyPort;
  private resourceCoordinator: PageResourcePort | null = null;
  private readonly recommendationContext: () => common.UIAbilityContext;

  private async settlePair(first: () => Promise<boolean>, second: () => Promise<boolean>): Promise<boolean> {
    let results = await Promise.all([Promise.resolve().then(first).catch((): boolean => false),
      Promise.resolve().then(second).catch((): boolean => false)]);
    return results[0] && results[1];
  }

  createChatBundle(bindings: MainChatBundleBindings): MainChatBundle {
    let preflight: MainChatPreflight = { isBusy: (): boolean => this.plannerTest.isRunning(),
      authorize: (): boolean => this.aiAccess.ensure(true), configured: (): boolean => this.model.chatReady() };
    // 未指定时取已注册的子助手：主助手口头声称转交时，按它们的名字找到应当转交的对象。
    let handoffAgents = bindings.handoffAgents ?? ((): ChatHandoffAgent[] => this.agent.overviews()
      .map((item: AgentOverview): ChatHandoffAgent => ({ id: item.id, displayName: item.displayName })));
    return new MainChatBundle(this.model, this.dependencies, this.imageEncoder, this.chatSystemPrompt,
      { filesDir: bindings.filesDir, initialMode: bindings.initialMode, settings: bindings.settings,
        onFlush: bindings.onFlush, onDisplay: bindings.onDisplay, handoffAgents: handoffAgents }, preflight);
  }
  createPageVoiceHost(chat: () => MainChatBundle, context: () => common.UIAbilityContext,
    ui: MainPageVoiceBindings): VoiceHostPort {
    return MainCompositionRoot.createVoiceHost({
      filesDir: ui.filesDir, activeSessionId: (): string => chat().sessions.snapshot().activeSessionId,
      isBusy: ui.isBusy, ttsConfig: (): ChatVoiceTtsConfig => this.mainSettings.voiceTts(),
      activeInputDraftTarget: () => ({ id: CHAT_MODE_CLOUD_AGENT, text: ui.inputDraft() }),
      setInputDraftForTarget: (targetId: string, text: string): void => {
        if (targetId === CHAT_MODE_CLOUD_AGENT) ui.setInputDraft(text);
      },
      currentChatSessionViewState: (): ChatSessionViewState => chat().sessions.snapshot(),
      updateMessageVoiceMetadata: (sessionId: string, messageId: string, voice?: ChatVoiceMetadata): void => {
        ui.publishSession(chat().sessions.updateVoiceMetadata(sessionId, messageId, voice));
      },
      onSnapshot: ui.onSnapshot, showMessage: ui.showMessage, onOperationEvent: ui.onOperationEvent
    }, context);
  }
  createRecommendation(key: () => string, publish: (items: RecPoolItem[]) => void,
    logError: (scope: string, error: Error) => void): MainRecommendationViewModel {
    return this.data.createRecommendationViewModel(this.dependencies, this.recommendationContext,
      (): AgentMemoryEntry[] => this.agent.memoryEntries('health'), key, publish, logError);
  }

  pageResources(chat: MainChatBundle, recommendation: MainRecommendationViewModel, profile: ProfileShareViewModel,
    ui: MainPageResourceUiActions): PageResourcePort {
    if (this.resourceCoordinator !== null) return this.resourceCoordinator;
    let cancelChat = (): void => {
      try { if (this.plannerTest.isRunning()) this.plannerTest.cancel((busy: boolean): void =>
        ui.chatBusy(this.chatDisplay.setPlannerBusy(busy))); }
      finally { if (chat.chat.cancel()) ui.chatCancelled(); }
    };
    let actions: PageResourceActions = {
      shareHide: (): void => this.shareImageNavigation.hide(), shareDispose: (): void => this.shareImageNavigation.dispose(),
      recommendationHide: (): void => recommendation.invalidate(), recommendationDispose: (): void => recommendation.dispose(),
      readiness: (): void => this.data.syncViewModel.invalidateReadiness(),
      syncInvalidate: (): void => this.data.syncViewModel.invalidateCurrent(), syncDispose: (): void => this.data.syncViewModel.dispose(),
      mail: (): void => this.data.sourceSync.cancelMail(), dataSync: (): void => this.data.dataManager.cancelSync(),
      avatar: (): void => this.avatar.cancel(), profileCancel: (): void => profile.cancel(), profileDispose: (): void => profile.dispose(),
      homeCancel: (): void => this.data.home.invalidateAi(), homeDispose: (): void => this.data.home.dispose(),
      chatCancel: cancelChat,
      // 页面隐藏：手机 GUI 任务执行期间保留对话（任务会把目标应用切到前台），其余情况照常取消。
      chatHide: (): void => { if (ui.chatCancelAllowed()) cancelChat(); },
      chatDispose: (): void => {
        try { if (this.plannerTest.isRunning()) this.plannerTest.cancel((busy: boolean): void =>
          ui.chatBusy(this.chatDisplay.setPlannerBusy(busy))); }
        finally { try { chat.chat.dispose(); } finally {
          try { this.chatDisplay.dispose(); } finally { ui.chatBusy(false); }
        } }
      },
      chatRevoke: (): void => chat.runState.revokeAll(),
      chatStream: (): void => chat.persistence.dispose(), voice: (): void => this.voice.release(),
      syncTimer: (): void => this.syncProgressTimer.stop(), homeTimer: (): void => this.data.home.stopDateRefresh(),
      statusBar: (): void => this.pageWindow.restore(),
      avatarForeground: (): void => this.avatarForeground.dispose(), knockShare: (): void => this.profileKnockShare.dispose(),
      settleChat: (): Promise<boolean> => this.settlePair((): Promise<boolean> => chat.runState.settlePrevious(),
        (): Promise<boolean> => this.plannerTest.settleCleanup()),
      settleSync: (): Promise<boolean> => this.data.syncViewModel.settleCleanup(),
      settleAvatar: (): Promise<boolean> => this.settlePair((): Promise<boolean> => this.avatar.settleCleanup(),
        (): Promise<boolean> => this.avatarForeground.settleCleanup()),
      settleVoice: (): Promise<boolean> => this.voice.settleCleanup(),
      settleShare: (): Promise<boolean> => this.settlePair((): Promise<boolean> => profile.settleCleanup(),
        (): Promise<boolean> => this.profileKnockShare.settleCleanup()),
      settleHome: (): Promise<boolean> => this.data.home.settleCleanup(),
      settleRecommendation: (): Promise<boolean> => recommendation.settleCleanup(),
      agentCancel: (): void => this.agent.cancelActive(), agentDispose: (): void => this.agent.dispose(),
      settleAgent: (): Promise<boolean> => this.agent.settleCleanup(), report: ui.report
    };
    this.resourceCoordinator = MainCompositionRoot.createPageResourceCoordinator(actions);
    return this.resourceCoordinator;
  }

  constructor(context: () => common.UIAbilityContext,
    bootstrapContext: () => common.UIAbilityContext, uiContext: () => UIContext, attachmentContext: () => common.Context,
    voiceHost: () => VoiceHostPort, resources: () => PageResourcePort) {
    this.recommendationContext = bootstrapContext;
    // 餐食记录的下游观察者：经公共领域适配器把规范事件发布到个人智能闭环（Data Core）。
    HealthMealService.observe(new PiHealthRecordObserver());
    this.homeComfortChatStore = MainCompositionRoot.createHomeComfortChatStore();
    this.travelJourney = MainCompositionRoot.createTravelJourneyPort();
    this.model = MainCompositionRoot.createModelBundle();
    this.dependencies = MainCompositionRoot.createPageDependencies();
    this.aiAccess = MainCompositionRoot.createAiAccess(uiContext);
    this.data = this.model.createDataBundle(this.homeComfortChatStore, context, this.aiAccess);
    this.agent = this.model.createAgentViewModel(this.dependencies);
    this.chatSystemPrompt = this.data.createChatSystemPrompt(bootstrapContext,
      (): string => MainCompositionRoot.mainAgentRoutingBlock((): string => this.agent.routingPromptBlock()));
    this.settingsNavigation = MainCompositionRoot.createSettingsNavigationViewModel();
    this.syncProgressTimer = MainCompositionRoot.createSyncProgressTimer();
    this.imageEncoder = MainCompositionRoot.createImageEncoder();
    this.shareImageNavigation = MainCompositionRoot.createShareImageNavigation();
    this.startupSyncSetting = MainCompositionRoot.createStartupSyncSettingViewModel(this.data.sourceSync);
    this.syncReminder = MainCompositionRoot.createSyncReminderViewModel(this.data.dataManager);
    this.agentRoute = MainCompositionRoot.createAgentRouteViewModel();
    this.homeStartup = MainCompositionRoot.createHomeStartupViewModel();
    this.avatarForeground = this.data.createAvatarForeground();
    this.chatDisplay = MainCompositionRoot.createChatDisplayViewModel();
    this.plannerTest = this.model.createPlannerTestViewModel({ authorize: (): boolean => this.aiAccess.ensure(true),
      configured: (): boolean => this.model.plannerReady(), isBusy: (): boolean => this.chatDisplay.isBusy(),
      endpoint: (): string => this.model.plannerEndpoint() });
    this.cloudLog = MainCompositionRoot.createCloudLogViewModel();
    this.pageBootstrap = MainCompositionRoot.createPageBootstrap(bootstrapContext);
    this.pageWindow = MainCompositionRoot.createPageWindowViewModel(uiContext);
    this.mainSettings = MainCompositionRoot.createMainSettings();
    this.collectionReminder = MainCompositionRoot.createCollectionReminder();
    this.chatAttachments = MainCompositionRoot.createChatAttachmentViewModel(attachmentContext);
    this.agentAttachments = MainCompositionRoot.createChatAttachmentViewModel(attachmentContext);
    this.profileKnockShare = MainCompositionRoot.createProfileKnockShare(context);
    this.voice = MainCompositionRoot.createMainVoiceViewModel(voiceHost);
    this.lifecycle = MainCompositionRoot.createMainPageViewModel(resources);
    this.avatar = MainCompositionRoot.createMainAvatarViewModel(
      (): AvatarCommandPort | null => this.data.dataManager.isReady() ? this.data.createAvatarService() : null,
      (): boolean => this.data.dataManager.isReady(), this.imageEncoder);
  }
}

export class MainCompositionRoot {
  static createSettingsActions(navigation: MainSettingsNavigationViewModel): SettingsPageActions {
    return new SettingsPageActions(navigation);
  }
  static createRecommendationActions(recommendation: MainRecommendationViewModel): RecommendationPageActions {
    return new RecommendationPageActions(recommendation);
  }
  static createAgentPageActions(agent: MainAgentViewModel): AgentPageActions { return new AgentPageActions(agent); }
  static createDataManagerPageActions(data: MainDataLifecyclePort): DataManagerPageActions {
    return new DataManagerPageActions(data);
  }
  static createHomePageActions(home: MainHomeViewModel, bindings: HomePageActionBindings): HomePageActions {
    return new HomePageActions(home, bindings);
  }
  /**
   * 手机能力的统一入口。手机操作与旅游规划共用同一个 Harness 入口：TaskManager 统一管理时限、取消、
   * 执行席位和任务级审计；手机操作占用设备锁（HDC_PHONE，容量 1），旅游规划有自己的席位，两者互不阻塞。
   */
  static createMobileCapability(bindings: MobileCapabilityBindings): MobileCapability {
    let taskManager = MainCompositionRoot.sharedTaskManager(bindings.filesDir);
    let capability = new MobileCapability(taskManager, new PhoneGuiEngine(bindings, new CloudModelClient(), nativeApi),
      new PhoneWorkflowEngine(bindings, new CloudModelClient()), bindings);
    MobileCapabilityBridge.register(capability);
    return capability;
  }
  /** 进程内共享的 Harness 任务入口；第一次调用时按标准装配创建，之后复用同一个实例。 */
  static sharedTaskManager(filesDir: () => string): TaskManager {
    if (MainCompositionRoot.taskManager === null) {
      MainCompositionRoot.taskManager = new TaskManager({
        clock: new OperationMonotonicClock(), scheduler: new OperationScheduler(),
        resources: new ManagedResourceScheduler(), audit: new TaskAuditAdapter(filesDir),
        alerts: new OperationResourceAlertAdapter(), confirmation: new TaskConfirmationAdapter()
      });
    }
    return MainCompositionRoot.taskManager;
  }
  /** 高德 Web 服务 Key：设置里的值优先，未配置或为遮罩值时使用默认值。 */
  static amapWebKey(): string {
    return configuredEndpointSecretOrDefault(AppStorage.get<string>('galleryAmapWebKey') ?? '', DEFAULT_GALLERY_AMAP_WEB_KEY);
  }
  /**
   * 旅游规划服务：主 Agent、旅游 Agent 与首页入口共用这一份。账号归属取自宿主会话；
   * 账号切换时停止当前账号的规划，攻略确认生效后把行程事件发布到个人智能闭环。
   */
  static createTravelPlanningService(filesDir: string): TravelPlanningService {
    const cancellation = new TravelCancellationScope();
    const service = new TravelPlanningService({
      store: new TravelPlanStoreAdapter(filesDir),
      harness: new TravelHarnessAdapter(MainCompositionRoot.sharedTaskManager((): string => filesDir),
        TravelPlanningBridge.accountKey, cancellation),
      map: new AmapTravelMapAdapter((): string => MainCompositionRoot.amapWebKey(), cancellation),
      preferences: new TravelMemoryAdapter(filesDir),
      // 攻略参考使用自己的模型客户端：取消规划任务时只中止这一次模型请求，不影响正在进行的对话。
      guide: new CloudTravelGuideAdapter(MainCompositionRoot.createCloudGateway(), (): CloudModelConfig => readChatCloudConfig()),
      accountKey: TravelPlanningBridge.accountKey,
      now: (): string => new Date().toISOString(),
      nextId: (prefix: string): string => prefix + '-' + Date.now().toString(36) + '-' +
        Math.random().toString(36).slice(2, 8),
      onPlanCancelled: (plan: TripPlan): Promise<void> => PiDomainEventPublisher.publishRecord(filesDir,
        piTripCancelledRecord(plan.id, plan.stays[0].city, plan.stays[0].startDate,
          plan.stays[plan.stays.length - 1].endDate, new Date().toISOString())),
      onPlanConfirmed: (plan: TripPlan): Promise<void> => MainCompositionRoot.publishConfirmedTrip(filesDir, plan)
    });
    personalIntelligenceSession.onInvalidate((): void => { service.suspend(); });
    TravelPlanningBridge.register(service);
    return service;
  }
  private static publishConfirmedTrip(filesDir: string, plan: TripPlan): Promise<void> {
    const first = plan.stays[0];
    const last = plan.stays[plan.stays.length - 1];
    const now = new Date().toISOString();
    return PiDomainEventPublisher.publishRecord(filesDir,
      piTripConfirmedRecord(plan.id, first.city, first.startDate, last.endDate, now, now));
  }
  /** 首页“我的旅程”读取、取消和重试攻略规划的入口；规划服务经 TravelPlanningBridge 取得。 */
  static createTravelJourneyPort(): TravelJourneyPort {
    return new TravelJourneyAdapter();
  }
  /** 攻略页的 ViewModel：读取与修改经规划服务完成，地图地点由调用方提供打开方式。 */
  static createTravelPlanViewModel(openMapLink: (keyword: string, city: string) => Promise<void>): TravelPlanViewModel {
    return new TravelPlanViewModel(new TravelPlanAdapter(), openMapLink);
  }
  /** 把手机 GUI 工具注册进主聊天的工具表：模型即可在对话中调用 run_mobile_gui_task。 */
  static registerPhoneGuiTaskTool(registry: ChatToolRegistry, port: PhoneGuiTaskPort): void {
    registry.registerTool(createPhoneGuiTaskTool(port));
  }
  /** 手机任务控制条（OverlayManager）：用户在任务执行中回到本应用时显示暂停、继续、终止。 */
  static createTaskControlOverlay(uiContext: () => UIContext): TaskControlOverlay {
    return new TaskControlOverlay(uiContext);
  }
  /** 主聊天 system prompt 的路由指引 = 领域 Agent 路由 + 手机操作工具说明。 */
  static mainAgentRoutingBlock(agentRouting: () => string): string {
    let routing = agentRouting();
    let phoneGui = buildPhoneGuiRoutingPromptBlock();
    return routing.length === 0 ? phoneGui : routing + '\n\n' + phoneGui;
  }
  static createHomeDataPageActions(data: MainDataLifecyclePort, initializer: HomeDataInitializerPort,
    home: MainHomeViewModel, foreground: AvatarForegroundViewModel, bindings: HomeDataPageActionBindings): HomeDataPageActions {
    return new HomeDataPageActions(data, initializer, home, foreground, bindings);
  }
  static createAgentNavigationActions(route: AgentRouteViewModel, bindings: AgentNavigationBindings): AgentNavigationActions {
    return new AgentNavigationActions(route, bindings);
  }
  static createSourceSyncActions(source: SourceSyncPort): SourceSyncPageActions { return new SourceSyncPageActions(source); }
  static createStartupSyncActions(setting: StartupSyncSettingViewModel, bindings: StartupSyncActionBindings): StartupSyncActions {
    return new StartupSyncActions(setting, bindings);
  }
  static createAvatarPageActions(avatar: MainAvatarViewModel, bindings: AvatarPageActionBindings): AvatarPageActions {
    return new AvatarPageActions(avatar, bindings);
  }
  static createChatVoiceActions(voice: MainVoiceViewModel, bindings: ChatVoiceActionBindings): ChatVoiceActions {
    return new ChatVoiceActions(voice, bindings);
  }
  static createChatAttachmentActions(attachments: ChatAttachmentViewModel, bindings: ChatAttachmentActionBindings): ChatAttachmentActions {
    return new ChatAttachmentActions(attachments, bindings);
  }
  static createChatSessionActions(sessions: MainChatSessionViewModel, bindings: ChatSessionActionBindings): ChatSessionActions {
    return new ChatSessionActions(sessions, bindings);
  }
  static createChatConversationActions(chat: MainChatViewModel, bindings: ChatConversationActionBindings): ChatConversationActions {
    return new ChatConversationActions(chat, bindings);
  }
  static createTabPresentation(floating: boolean): MainTabPresentationActions {
    return new MainTabPresentationActions(floating);
  }
  private static readonly modelConcurrency: ManagedConcurrencyLimiter = new ManagedConcurrencyLimiter(
    { global: 4, user: 2, agent: 1, maxPending: 32 });
  private static readonly agentRecovery: AgentRecoveryRegistry = new AgentRecoveryRegistry();
  /** 手机操作与旅游规划共用的 Harness 任务入口，进程内只创建一次。 */
  private static taskManager: TaskManager | null = null;
  static createMainPageBundle(context: () => common.UIAbilityContext,
    bootstrapContext: () => common.UIAbilityContext, uiContext: () => UIContext,
    attachmentContext: () => common.Context, voiceHost: () => VoiceHostPort,
    resources: () => PageResourcePort): MainPageBundle {
    return new MainPageBundle(context, bootstrapContext, uiContext, attachmentContext, voiceHost, resources);
  }
  static createPageDependencies(): MainPageDependencies { return new MainPageDependencies(); }
  static initializeMainSettingsStorage(): void { initializeMainSettingsStorage(); }
  static createMainSettings(): MainSettingsPort { return new MainSettingsAdapter(); }
  static createAiAccess(context: () => UIContext): AiAccessPort { return new AiAccessAdapter(context); }
  static createCloudConfig(): CloudConfigPort { return new CloudConfigAdapter(); }
  static createStartupSourceActions(sources: SourceSyncPort, memory: SourceMemoryRefreshPort): StartupSourceActionsUseCase {
    return new StartupSourceActionsUseCase(sources, memory, new SystemWallClock());
  }
  static createStartupSourcePreparation(sources: SourceSyncPort): StartupSourcePreparationUseCase {
    return new StartupSourcePreparationUseCase(sources, new SystemWallClock());
  }
  static createSingleSourceSync(sources: SourceSyncPort, memory: SourceMemoryRefreshPort): SingleSourceSyncUseCase {
    return new SingleSourceSyncUseCase(sources, memory);
  }
  static createStartupConsent(callbacks: StartupConsentCallbacks): StartupConsentUseCase {
    return new StartupConsentUseCase(new StartupConsentBindings(callbacks, new NotificationStatusAdapter(),
      new CollectionReminderAdapter()));
  }
  static createCollectionReminder(): CollectionReminderPort { return new CollectionReminderAdapter(); }
  static createShareImageNavigation(): ShareImageNavigationPort {
    return new ShareImageNavigationCoordinator(new OperationScheduler(), new ShareImageRouteAdapter());
  }
  static createHomeComfortChatStore(): HomeComfortChatStore { return new HomeComfortChatStore(); }
  static createModelBundle(): MainModelBundle {
    return new MainModelBundle(MainCompositionRoot.createCloudGateway(), MainCompositionRoot.createCloudConfig());
  }
  static createAvatarForeground(data: MainDataManagerService): AvatarForegroundViewModel {
    return new AvatarForegroundViewModel(new AvatarForegroundAdapter(data));
  }
  static createConfiguredSourceSync(sources: SourceSyncPort): ConfiguredSourceSyncUseCase {
    return new ConfiguredSourceSyncUseCase(sources);
  }
  static createMemoryRefresh(data: MainDataManagerService, sources: SourceSyncPort): MemoryRefreshUseCase {
    return new MemoryRefreshUseCase(new MemoryRefreshAdapter(data), sources);
  }
  static createManualMemorySync(data: MainDataManagerService, sources: SourceSyncPort): ManualMemorySyncPort {
    return new ManualMemorySyncUseCase(MainCompositionRoot.createConfiguredSourceSync(sources),
      MainCompositionRoot.createMemoryRefresh(data, sources), new DataSyncOutcomePolicy(), new MainSyncMetricsFactory());
  }
  static createChatSystemPrompt(context: () => common.Context, data: MainDataManagerService,
    routing: () => string): ChatSystemPromptPort {
    return new ChatSystemPromptUseCase(new MainChatSystemPromptContext(context, data, routing));
  }
  static createChatStreamViewModel(thinkingEnabled: boolean): MainChatStreamViewModel {
    return new MainChatStreamViewModel(thinkingEnabled);
  }
  static createChatStreamRun(thinkingEnabled: boolean, persistence: ChatStreamPersistencePort,
    sessionId: string, messageId: string, execution: MainChatExecutionPort,
    runState: ChatRunStatePort, generation: number): MainChatStreamRun {
    return new MainChatStreamRun(MainCompositionRoot.createChatStreamViewModel(thinkingEnabled), persistence, sessionId,
      messageId, execution, runState, generation);
  }
  static createVoiceService(): MainVoicePort {
    return new MainVoiceService((host: VoiceHostPort): VoiceSessionPort =>
      new ChatVoiceOrchestrator(host.contract, new OperationScheduler(), new AiAuthorizationAdapter(), new VoiceTtsAssetAdapter(),
        new HarmonySpeechRecognizerAsrProvider(), new HarmonyAudioPlayback(), new HarmonyPcmStreamPlayback(),
        new MimoVoiceClient(), host.microphonePermission, new SystemWallClock()));
  }
  static createVoiceHost(host: ChatVoiceOrchestratorHost, context: () => common.UIAbilityContext): VoiceHostPort {
    return new VoiceHostPort(
      new VoiceRuntimePort(host.filesDir, host.activeSessionId, host.isBusy, host.ttsConfig),
      new VoiceConversationPort(host.activeInputDraftTarget, host.setInputDraftForTarget,
        host.currentChatSessionViewState, host.updateMessageVoiceMetadata),
      new VoiceEventPort(host.onSnapshot, host.showMessage, host.onOperationEvent), new VoiceConfigPort(host.ttsConfig),
      new MicrophonePermissionAdapter(context));
  }
  static createChatContextComposer(client: MainCloudGateway, config: CloudModelConfig, operationId: string,
    settings: ChatContextBudgetSettings, systemMessage: CloudChatMessage, cancelled: () => boolean): ChatContextComposer {
    let fallback = new ChatContextSummaryFallbackUseCase(
      MainCompositionRoot.createChatContextSummaryUseCase(client, config, operationId), cancelled,
      (error: Error): void => AppLogger.warnCause('CloudAgent', 'chat context summary request failed, fallback to local summary', error));
    return new ChatContextComposer({ settings: settings, systemMessage: systemMessage,
      summarize: (previous: string, messages: ChatMessage[]): Promise<string> => fallback.summarize(previous, messages) });
  }
  static createProfileKnockShare(context: () => common.UIAbilityContext): ProfileKnockSharePort {
    return new ProfileKnockShareAdapter(context, new ProfileKnockShareService());
  }
  static createChatStream(onFlush: (sessionId: string, messageId: string, content: string, trace: string[]) => void,
    onDisplay: (snapshot: ChatStreamDisplaySnapshot) => void): ChatStreamPersistencePort {
    return new MainChatStreamPersistenceService(onFlush, onDisplay, new SystemWallClock(), new OperationScheduler());
  }
  static createAgentWorkspace(filesDir: string, storage: DataManagerStorage, client: MainCloudGateway,
    config: () => CloudModelConfig, cloudReady: () => boolean): AgentWorkspaceService {
    let composition = AgentCompositionService.initialize(filesDir, storage, client, config,
      new AgentConcurrencyAdapter(MainCompositionRoot.modelConcurrency),
      (retry: () => Promise<boolean>): (() => void) => MainCompositionRoot.agentRecovery.track(retry),
      MainCompositionRoot.createTravelPlanningService(filesDir));
    return new AgentWorkspaceService(composition.directory, composition.targets,
      { filesDir: filesDir, cloudReady: cloudReady, modelConfig: config, gateway: client }, MainCompositionRoot.createPhotoPicker());
  }
  static createChatSessionViewModel(filesDir: string, mode: string): MainChatSessionViewModel {
    return new MainChatSessionViewModel(filesDir, mode, new ChatSessionAdapter(), new ChatMessageIdAdapter(),
      new SystemWallClock());
  }

  static createCloudLogViewModel(): CloudLogViewModel { return new CloudLogViewModel(new CloudLogAdapter()); }
  static createStartupSyncSettingViewModel(sources: SourceSyncPort): StartupSyncSettingViewModel {
    return new StartupSyncSettingViewModel(new StartupSyncSettingAdapter(sources));
  }
  static createSyncReminderViewModel(data: MainDataLifecyclePort): SyncReminderViewModel {
    return new SyncReminderViewModel(new SyncReminderAdapter(data));
  }
  static createPageBootstrap(context: () => common.UIAbilityContext): PageBootstrapPort {
    return new PageBootstrapAdapter(context);
  }
  static createPageWindowViewModel(context: () => UIContext): PageWindowViewModel {
    return new PageWindowViewModel(new PageWindowAdapter(context));
  }
  static createAgentRouteViewModel(): AgentRouteViewModel { return new AgentRouteViewModel(new AgentRouteAdapter()); }

  static createChatDisplayViewModel(): ChatDisplayViewModel { return new ChatDisplayViewModel(); }
  static createChatAttachmentViewModel(context: () => common.Context): ChatAttachmentViewModel {
    return new ChatAttachmentViewModel((): ChatCameraPort => MainCompositionRoot.createChatCamera(context()),
      MainCompositionRoot.createPhotoPicker());
  }

  static createPrepareAvatarImageUseCase(encoder: ImageEncodingPort): PrepareAvatarImageUseCase {
    return new PrepareAvatarImageUseCase(encoder);
  }

  static createChatImageContextUseCase(encoder: ImageEncodingPort): ChatImageContextUseCase {
    const photoTime: PhotoTimePort = { takenAt: photoTakenAtIso };
    return new ChatImageContextUseCase(encoder, photoTime);
  }

  static createHomeStartupViewModel(): HomeStartupViewModel {
    return new HomeStartupViewModel((callbacks: StartupConsentCallbacks, isCurrent: () => boolean): Promise<void> =>
      MainCompositionRoot.createStartupConsent(callbacks).run(isCurrent));
  }
  static createMainVoiceViewModel(host: () => VoiceHostPort): MainVoiceViewModel {
    return new MainVoiceViewModel(MainCompositionRoot.createVoiceService(), host, 'main-index');
  }
  static createMainAvatarViewModel(service: () => AvatarCommandPort | null, ready: () => boolean,
    encoder: ImageEncodingPort): MainAvatarViewModel {
    return new MainAvatarViewModel(service, ready, MainCompositionRoot.createPrepareAvatarImageUseCase(encoder));
  }
  static createPageLifecycleViewModel(): MainPageLifecycleViewModel { return new MainPageLifecycleViewModel(); }
  static createMainPageViewModel(resources: () => PageResourcePort): MainPageViewModel {
    return new MainPageViewModel(resources);
  }
  static createPageResourceCoordinator(actions: PageResourceActions): PageResourcePort {
    return new PageResourceCoordinator(actions);
  }

  /** 个人记忆页：页面只接触 ViewModel，记忆的读取与管理经端口进入平台适配。 */
  static createPersonalMemoryViewModel(context: () => common.Context): PersonalMemoryViewModel {
    return new PersonalMemoryViewModel(new PersonalMemoryAdapter(context));
  }

  static createSettingsNavigationViewModel(): MainSettingsNavigationViewModel {
    return new MainSettingsNavigationViewModel(isSettingsSectionSelected, settingsParentSection, MainTabIndex.Mine);
  }
  private static createModelOperationRunner(client: MainCloudGateway, ownerId: string): ModelOperationRunnerPort {
    return new ScopedModelOperationRunner(client, ownerId,
      { clock: new OperationMonotonicClock(), scheduler: new OperationScheduler(), deadlineMs: 120000 },
      new OperationResourceAlertAdapter(), MainCompositionRoot.modelConcurrency, 'local-user');
  }
  static createProfileShareSnapshot(): ProfileShareSnapshotService {
    return new ProfileShareSnapshotService(new ProfileShareTextService(), new ProfileShareContextService(),
      new SystemWallClock());
  }
  static createProfileShareStream(onFlush: (sessionId: string, messageId: string, content: string) => void,
    onDisplay: (snapshot: ChatStreamDisplaySnapshot) => void): ProfileShareStreamService {
    return new ProfileShareStreamService(MainCompositionRoot.createChatStream(
      (sessionId: string, messageId: string, content: string, _trace: string[]): void =>
        onFlush(sessionId, messageId, content), onDisplay));
  }
  static createProfileShareAnalysis(client: MainCloudGateway): ProfileShareAnalysisService {
    return new ProfileShareAnalysisService(client, MainCompositionRoot.createModelOperationRunner(client, 'share'));
  }
  static createProfileShareViewModel(client: MainCloudGateway,
    onFlush: (sessionId: string, messageId: string, content: string) => void,
    onDisplay: (snapshot: ChatStreamDisplaySnapshot) => void, onActive: (active: boolean) => void,
    readConfig: () => ProfileShareAnalysisConfig): ProfileShareViewModel {
    return new ProfileShareViewModel(MainCompositionRoot.createProfileShareAnalysis(client),
      MainCompositionRoot.createProfileShareStream(onFlush, onDisplay), onActive,
      MainCompositionRoot.createProfileShareSnapshot(), readConfig, new ChatMessageIdAdapter(), new SystemWallClock());
  }
  static createMainChatRunService(storage: DataManagerStorage, filesDir: () => string): MainChatRunPort {
    return new MainChatRunService(new ChatOrchestrator(new AgentRunService()),
      (): FileStorePort => new DataManagerFileStoreAdapter(storage, filesDir()), new AgentScopeFactory());
  }
  static createRecommendationScenarios(filesDir: string, storage: DataManagerStorage,
    dataManager: MainDataManagerService, context: () => common.Context,
    healthMemory: () => AgentMemoryEntry[]): RecommendationScenarioPort {
    return new RecommendationScenarioAdapter(filesDir, storage, new HomeDataQueryAdapter(dataManager), context, healthMemory,
      (): boolean => HarmonyIntelligenceRuntime.mayImportLocalData(context()),
      (): string => ExpressRecordService.dataDirectory(filesDir, storage, recordOwnerKey(personalIntelligenceSession.require())));
  }
  static createTripProbe(filesDir: string, storage: DataManagerStorage,
    context: () => common.UIAbilityContext, key: () => string): TripProbeService {
    return new TripProbeService(new TripProbeAdapter(filesDir, storage, context, key));
  }
  static createRecommendationPort(storage: DataManagerStorage, filesDir: string,
    deps: (scenarioId: string) => RecScenarioDeps): RecommendationPort {
    let service = new RecService(storage, filesDir, deps);
    service.register(new MealScenario(storage));
    service.register(new ExpressScenario(storage, (): string => filesDir));
    service.register(new TripScenario(storage, (): string => filesDir, (): Promise<void> => TravelJourneyAdapter.reviewWeather()));
    return new RecommendationAdapter(service);
  }
  static createRecommendationService(storage: DataManagerStorage, filesDir: string,
    deps: (scenarioId: string) => RecScenarioDeps, clock: () => number): RecService {
    return new RecService(storage, filesDir, deps, clock);
  }
  static createPhotoPicker(): PhotoPickerPort { return new GalleryPhotoPicker(); }
  static createChatCamera(context: common.Context): ChatCameraPort { return new ChatCameraAdapter(context); }
  static createImageEncoder(): ImageEncodingPort { return new AgentImageEncoder(); }
  static createHomeDateRefreshTimer(): HomeDateRefreshTimer {
    return new HomeDateRefreshTimer(new SystemPeriodicScheduler());
  }
  static createSyncProgressTimer(): SyncProgressTimer {
    return new SyncProgressTimer(new SystemPeriodicScheduler(), new SystemWallClock());
  }
  static createDataBundle(client: MainCloudGateway, conversation: HomeComfortConversationPort,
    context: () => common.UIAbilityContext, access: AiAccessPort): MainDataBundle {
    const intelligence = new IntelligenceDataAdapter(context);
    let dataManager = new MainDataManagerService((filesDir: string): DataManagerFacade =>
      MainCompositionRoot.createDataManagerFacade(filesDir),
      (facade: DataManagerFacade): Promise<void> => intelligence.sync(facade), intelligence.memoryTool());
    let command = DataSyncCommandService.fromConfigPort(new DataSyncConfigPort((): DataSyncRetryPolicy =>
      new DataSyncRetryPolicy()));
    let lifecycle = new DataSyncLifecycleService((id: string): ManagedOperation<void> =>
      new ManagedOperation<void>(id, id, null, new OperationResourceAlertAdapter(), 'data-sync'));
    let sourceSync = new MainSourceSyncService((): CloudModelPort => new CloudModelClient(),
      (): ManagedOperation<void> => MainCompositionRoot.createMailOperation(),
      new CalendarSourceAdapter(context, new OperationResourceAlertAdapter()));
    let sourceMemory = new SourceMemoryRefreshUseCase(new SourceMemoryRefreshAdapter(dataManager));
    return new MainDataBundle(dataManager, MainCompositionRoot.createHomeViewModel(dataManager, client, conversation, access),
      new MainDataSyncViewModel(command, lifecycle, new DataSyncProgressProjector(),
        new DataSyncOutcomePolicy(), new DataSyncStartupOutcomePolicy(), new DataSyncManualOutcomePolicy(), sourceSync,
        sourceSync, MainCompositionRoot.createSingleSourceSync(sourceSync, sourceMemory),
        MainCompositionRoot.createManualMemorySync(dataManager, sourceSync),
        MainCompositionRoot.createStartupSourceActions(sourceSync, sourceMemory),
        MainCompositionRoot.createStartupSourcePreparation(sourceSync)),
      sourceSync,
      sourceMemory);
  }
  static createCloudGateway(): MainCloudGateway { return new CloudModelClient(); }
  private static mailOperationSequence: number = 0;
  static createMailOperation(): ManagedOperation<void> {
    let id = 'mail-' + (++MainCompositionRoot.mailOperationSequence).toString();
    return new ManagedOperation<void>(id, id,
      { clock: new OperationMonotonicClock(), scheduler: new OperationScheduler(), deadlineMs: 300000 },
      new OperationResourceAlertAdapter(), 'mail');
  }
  static createDataManagerFacade(filesDir: string): DataManagerFacade {
    return new DataManagerFacade(filesDir, new DataPipelineModelClient(new CloudModelClient()),
      new OperationResourceAlertAdapter());
  }
  static createGalleryCloudClient(): CloudModelClient { return new CloudModelClient(); }
  static createPersonalMemoryAgent(): PersonalMemoryAgentService {
    return new PersonalMemoryAgentService(new CloudModelClient());
  }
  static createHomeAiPort(client: MainCloudGateway): HomeAiPort {
    return new HomeAiAdapter(client, (): CloudModelConfig => readChatCloudConfig(),
      MainCompositionRoot.createModelOperationRunner(client, 'home-ai'));
  }
  static createChatRunState(client: MainCloudGateway): ChatRunStatePort {
    return new MainChatRunStateService(new ChatRunControlAdapter(client), MainCompositionRoot.modelConcurrency,
      { clock: new OperationMonotonicClock(), scheduler: new OperationScheduler(), deadlineMs: 120000 },
      new OperationResourceAlertAdapter(), (): Promise<void> => MainCompositionRoot.agentRecovery.recoverAll());
  }
  static createHomeViewModel(dataManager: MainDataManagerService, client: MainCloudGateway,
    conversation: HomeComfortConversationPort, access: AiAccessPort): MainHomeViewModel {
    return new MainHomeViewModel(new HomeDataQueryAdapter(dataManager), MainCompositionRoot.createHomeAiPort(client),
      (filesDir: string): HomeComfortCachePort => new HomeComfortConcernStore(filesDir), conversation, new SystemWallClock(),
      MainCompositionRoot.createHomeDateRefreshTimer(), access);
  }

  static createHomeTaskSuggestionUseCase(client: MainCloudGateway, config: CloudModelConfig): HomeTaskSuggestionUseCase {
    return new HomeTaskSuggestionUseCase(new HomePlannerAdapter(client, config));
  }

  static createAvatarService(dataManager: MainDataManagerService): AvatarCommandPort {
    return new MainAvatarService(new AvatarDataAdapter(dataManager),
      { clock: new OperationMonotonicClock(), scheduler: new OperationScheduler(), deadlineMs: 120000 },
      new OperationResourceAlertAdapter(), MainCompositionRoot.modelConcurrency);
  }

  static createHomeComfortConcernUseCase(client: MainCloudGateway, config: CloudModelConfig): HomeComfortConcernUseCase {
    return new HomeComfortConcernUseCase(new HomePlannerAdapter(client, config));
  }

  static createHomeComfortChatUseCase(client: MainCloudGateway, config: CloudModelConfig): HomeComfortChatUseCase {
    return new HomeComfortChatUseCase(new HomePlannerAdapter(client, config));
  }

  static createChatContextSummaryUseCase(client: MainCloudGateway, config: CloudModelConfig,
    operationId: string): ChatContextSummaryUseCase {
    return new ChatContextSummaryUseCase(new ChatSummaryAdapter(client, config, operationId));
  }

  static createPlannerConnectionTestUseCase(client: MainCloudGateway, config: CloudModelConfig): PlannerConnectionTestUseCase {
    return new PlannerConnectionTestUseCase(new HomePlannerAdapter(client, config));
  }
  static createPlannerTestViewModel(client: MainCloudGateway, config: () => CloudModelConfig,
    preflight: PlannerTestPreflight): PlannerTestViewModel {
    return new PlannerTestViewModel(MainCompositionRoot.createModelOperationRunner(client, 'planner-test'),
      (operationId: string): Promise<string> =>
        new PlannerConnectionTestUseCase(new HomePlannerAdapter(client, config(), operationId)).test(), preflight);
  }
}
