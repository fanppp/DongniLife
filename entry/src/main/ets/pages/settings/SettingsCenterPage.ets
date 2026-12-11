import { AppTheme } from '../../utils/AppTheme';
import { StartupSourceSync, STARTUP_SOURCE_SYNC_ENABLED_KEY } from '../../utils/StartupSourceSync';
import { CalendarMemoryPanel } from '../../components/CalendarMemoryPanel';
import { MailSettingsPanel } from '../../components/MailSettingsPanel';
import { FrostedPage } from '../../components/FrostedPage';
import { FrameCallback, promptAction, router } from '@kit.ArkUI';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { APP_HEADER_CONTENT_GAP, AppHeader } from '../../components/AppHeader';
import { DEFAULT_ENDPOINT_CONFIG } from '../../config/DefaultEndpointConfig';
import { CloudModelConfig } from '../../utils/CloudModelClient';
import { defaultChatCloudConfig } from '../../utils/ChatCloudConfig';
import {
  cloudSettingValuesDiffer, cloudSettingsUseSeparateValues, sharedCloudSettingEditorValue, updateUnifiedCloudSetting
} from '../../utils/CloudSettingsConfig';
import {
  CHAT_CONTEXT_COMPRESSION_THRESHOLD_PERCENT_DEFAULT,
  CHAT_CONTEXT_RECENT_ROUNDS_DEFAULT,
  normalizeChatContextCompressionThresholdPercent,
  normalizeChatContextRecentRounds
} from '../chat/ChatContextBudget';
import {
  DEFAULT_GALLERY_AMAP_WEB_KEY,
  DEFAULT_GALLERY_API_BASE_URL,
  DEFAULT_GALLERY_API_KEY,
  DEFAULT_GALLERY_EMBEDDING_API_KEY,
  DEFAULT_GALLERY_EMBEDDING_BASE_URL,
  DEFAULT_GALLERY_EMBEDDING_CONCURRENCY,
  DEFAULT_GALLERY_EMBEDDING_MODE,
  DEFAULT_GALLERY_EMBEDDING_MODEL,
  DEFAULT_GALLERY_IMAGE_SCALE,
  DEFAULT_GALLERY_MODEL,
  DEFAULT_GALLERY_MODEL_CONCURRENCY,
  DEFAULT_GALLERY_OCR_CONCURRENCY,
  DEFAULT_GALLERY_PARALLEL_FIELD_REQUESTS,
  DEFAULT_GALLERY_SKIP_OCR,
  DEFAULT_GALLERY_USE_OCR_KEYWORD_FILTER,
  GALLERY_AMAP_WEB_KEY_DEFAULT_SNAPSHOT,
  GALLERY_API_BASE_URL_DEFAULT_SNAPSHOT,
  GALLERY_API_KEY_DEFAULT_SNAPSHOT,
  GALLERY_EMBEDDING_API_KEY_DEFAULT_SNAPSHOT,
  GALLERY_MODEL_DEFAULT_SNAPSHOT,
  galleryApiUsesLegacyDefaults,
  registerGallerySettingsDefaults
} from '../../utils/gallery/GallerySettingsDefaults';
import {
  hiddenDefaultSettingEditorValue,
  hiddenDefaultSettingPlaceholder,
  migrateDefaultSettingValue
} from '../../utils/DefaultSettingVisibility';
import { showToastSafely } from '../../utils/PromptSafe';
import { RecLocationService } from '../../utils/RecLocationService';
import { DEBUG_ENABLED_STORAGE_KEY, DebugSettings } from '../../utils/DebugSettings';
import {
  MIMO_CHINESE_VOICE_PRESETS,
  VOICE_TTS_ROLE_PRESETS,
  VoiceTtsRolePreset,
  VoiceTtsRoleSelection,
  VoiceTtsVoicePreset,
  voiceTtsSelectionFromRolePreset
} from '../../utils/voice/VoiceTtsPresets';
import {
  isSettingsSectionSelected,
  normalizeSettingsSectionId,
  restoreMaskedSensitiveSettingDefault,
  SETTINGS_SECTION_ITEMS,
  SETTINGS_SECTION_NONE,
  SettingsActionKind,
  SettingsConfirmConfig,
  SettingsSectionItem,
  SettingsSectionId,
  SettingsScrollTarget,
  settingsSectionSubtitle,
  settingsSectionTitle,
  settingsParentSection
} from './SettingsCenterTypes';
import {
  SETTINGS_BUTTON_HEIGHT,
  SETTINGS_CONTROL_RADIUS,
  SETTINGS_FIELD_HEIGHT,
  SETTINGS_INPUT_BACKGROUND_COLOR,
  SETTINGS_MUTED_TEXT_COLOR,
  SETTINGS_PAGE_BACKGROUND_COLOR,
  SETTINGS_PAGE_HORIZONTAL_PADDING,
  SETTINGS_SECONDARY_TEXT_COLOR,
  settingsActionColor
} from './SettingsCenterTheme';
import {
  SensitiveSettingInput,
  SettingInput,
  SettingsActionButton,
  SettingsActionRow,
  SettingsGroupCard,
  SettingsOutputPanel,
  SettingToggle as SettingToggleControl
} from './SettingsCenterControls';
import { CollectionFormGroup, CollectionFormDivider, CollectionFormInput, CollectionFormSwitch,
  CollectionFormAction, CollectionSourceRow } from '../../components/CollectionFormControls';
import { HuaweiAccountCard } from './HuaweiAccountCard';
import { HUAWEI_ACCOUNT_SESSION_KEY } from '../../utils/AiServiceAccess';
import { PRIVACY_STATE_KEY } from '../../utils/PrivacyConsent';
import { HuaweiPrivacyAccess } from '../../utils/HuaweiPrivacyAccess';
import { PERSONAL_MEMORY_A2A_STATE_KEY, PersonalMemoryAccess } from '../../agents/personal-memory/PersonalMemoryAccess';

registerGallerySettingsDefaults();

const LEGACY_MIMO_TTS_BASE_URL = 'https://api.xiaomimimo.com';

class SettingsScrollFrame extends FrameCallback {
  private action: () => void;
  constructor(action: () => void) { super(); this.action = action; }
  onFrame(_frameTimeInNano: number): void {}
  onIdle(_timeLeftInNano: number): void { this.action(); }
}

@Component
export struct SettingsCenterPage {
  private pageScroller: Scroller = new Scroller();
  @StorageProp(DEBUG_ENABLED_STORAGE_KEY) @Watch('onDebugSettingChanged') private debugEnabled: boolean = false;
  @State private debugSwitchValue: boolean = false;
  @StorageProp(PRIVACY_STATE_KEY) privacyConsentState: string = 'unselected';
  @Link autoConfirm: boolean;
  @Link cloudAutoConfirm: boolean;
  @Prop @Watch('onSelectedSectionChanged') selectedSectionId: number = SETTINGS_SECTION_NONE;
  @Prop @Watch('onScrollTargetChanged') scrollTarget: number = SettingsScrollTarget.None;
  onSelectSection: (section: number) => void = (_section: number): void => {};
  onScrollTargetChange: (target: number) => void = (_target: number): void => {};
  private detailScrollRevision: number = 0;
  onBackRequest: () => boolean = (): boolean => false;
  @Link cloudOutput: string;
  @StorageLink('cloudPlannerBaseUrl') cloudPlannerBaseUrl: string = DEFAULT_ENDPOINT_CONFIG.cloudPlannerBaseUrl;
  @StorageLink('cloudPlannerModel') cloudPlannerModel: string = DEFAULT_ENDPOINT_CONFIG.cloudPlannerModel;
  @StorageLink('cloudPlannerApiKey') cloudPlannerApiKey: string = DEFAULT_ENDPOINT_CONFIG.cloudPlannerApiKey;
  @StorageLink('cloudDeciderBaseUrl') cloudDeciderBaseUrl: string = DEFAULT_ENDPOINT_CONFIG.cloudDeciderBaseUrl;
  @StorageLink('cloudDeciderApiKey') cloudDeciderApiKey: string = DEFAULT_ENDPOINT_CONFIG.cloudDeciderApiKey;
  @StorageLink('cloudApiKey') cloudApiKey: string = DEFAULT_ENDPOINT_CONFIG.cloudApiKey;
  @StorageLink('cloudDeciderModel') cloudDeciderModel: string = DEFAULT_ENDPOINT_CONFIG.cloudDeciderModel;
  @StorageLink('mcpBaseUrl') mcpBaseUrl: string = '';
  @StorageLink('mcpApiKey') mcpApiKey: string = '';
  @StorageLink('voiceTtsBaseUrl') voiceTtsBaseUrl: string = DEFAULT_ENDPOINT_CONFIG.voiceTtsBaseUrl;
  @StorageLink('voiceTtsApiKey') voiceTtsApiKey: string = DEFAULT_ENDPOINT_CONFIG.voiceTtsApiKey;
  @StorageLink('voiceTtsModel') voiceTtsModel: string = DEFAULT_ENDPOINT_CONFIG.voiceTtsModel;
  @StorageLink('voiceTtsVoice') voiceTtsVoice: string = DEFAULT_ENDPOINT_CONFIG.voiceTtsVoice;
  @StorageLink('voiceTtsStylePrompt') voiceTtsStylePrompt: string = DEFAULT_ENDPOINT_CONFIG.voiceTtsStylePrompt;
  @StorageLink('voiceTtsRolePreset') voiceTtsRolePreset: string = DEFAULT_ENDPOINT_CONFIG.voiceTtsRolePreset;
  @StorageLink('voiceTtsStreamingEnabled') voiceTtsStreamingEnabled: boolean =
    DEFAULT_ENDPOINT_CONFIG.voiceTtsStreamingEnabled;
  @StorageLink('chatContextCompressionThresholdPercent') chatContextCompressionThresholdPercent: string =
    String(CHAT_CONTEXT_COMPRESSION_THRESHOLD_PERCENT_DEFAULT);
  @StorageLink('chatContextRecentRounds') chatContextRecentRounds: string =
    String(CHAT_CONTEXT_RECENT_ROUNDS_DEFAULT);
  @StorageLink('avatarImageBaseUrl') avatarImageBaseUrl: string = DEFAULT_ENDPOINT_CONFIG.avatarImageBaseUrl;
  @StorageLink('avatarImageApiKey') avatarImageApiKey: string = DEFAULT_ENDPOINT_CONFIG.avatarImageApiKey;
  @StorageLink('avatarTextToImageModel') avatarTextToImageModel: string = DEFAULT_ENDPOINT_CONFIG.avatarImageModel;
  @StorageLink('avatarImageToImageModel') avatarImageToImageModel: string = DEFAULT_ENDPOINT_CONFIG.avatarImageModel;
  @StorageLink('avatarImageSize') avatarImageSize: string = DEFAULT_ENDPOINT_CONFIG.avatarImageSize;
  @StorageLink('galleryApiBaseUrl') galleryApiBaseUrl: string = DEFAULT_GALLERY_API_BASE_URL;
  @StorageLink('galleryApiKey') galleryApiKey: string = DEFAULT_GALLERY_API_KEY;
  @StorageLink('galleryModel') galleryModel: string = DEFAULT_GALLERY_MODEL;
  @StorageLink('gallerySkipOcr') gallerySkipOcr: string = DEFAULT_GALLERY_SKIP_OCR;
  @StorageLink('galleryUseOcrKeywordFilter') galleryUseOcrKeywordFilter: string = DEFAULT_GALLERY_USE_OCR_KEYWORD_FILTER;
  @StorageLink('galleryParallelFieldRequests') galleryParallelFieldRequests: string = DEFAULT_GALLERY_PARALLEL_FIELD_REQUESTS;
  @StorageLink('galleryOcrConcurrency') galleryOcrConcurrency: string = DEFAULT_GALLERY_OCR_CONCURRENCY;
  @StorageLink('galleryModelConcurrency') galleryModelConcurrency: string = DEFAULT_GALLERY_MODEL_CONCURRENCY;
  @StorageLink('galleryEmbeddingConcurrency') galleryEmbeddingConcurrency: string = DEFAULT_GALLERY_EMBEDDING_CONCURRENCY;
  @StorageLink('galleryEmbeddingMode') galleryEmbeddingMode: string = DEFAULT_GALLERY_EMBEDDING_MODE;
  @StorageLink('galleryEmbeddingBaseUrl') galleryEmbeddingBaseUrl: string = DEFAULT_GALLERY_EMBEDDING_BASE_URL;
  @StorageLink('galleryEmbeddingApiKey') galleryEmbeddingApiKey: string = DEFAULT_GALLERY_EMBEDDING_API_KEY;
  @StorageLink('galleryEmbeddingModel') galleryEmbeddingModel: string = DEFAULT_GALLERY_EMBEDDING_MODEL;
  @StorageLink('galleryImageScale') galleryImageScale: string = DEFAULT_GALLERY_IMAGE_SCALE;
  @StorageLink('galleryAmapWebKey') galleryAmapWebKey: string = DEFAULT_GALLERY_AMAP_WEB_KEY;
  @State private activeSensitiveInputId: string = '';
  @StorageLink(PERSONAL_MEMORY_A2A_STATE_KEY) private personalMemoryA2aEnabled: boolean = false;
  @StorageLink(HUAWEI_ACCOUNT_SESSION_KEY) private huaweiAccountSessionActive: boolean = false;
  private detailScroller: Scroller = new Scroller();
  @State private voiceTtsStylePromptEditorRevision: number = 0;
  onTestCloudPlanner: () => Promise<void> = async () => {};
  @Prop calendarMemoryRefreshing: boolean = false;
  @Prop calendarSourceSyncReady: boolean = false;
  @Prop mailSourceSyncReady: boolean = false;
  @Prop sourceSyncPending: string = '';
  onQuickSyncCalendar: () => void = (): void => {};
  onQuickSyncMail: () => void = (): void => {};
  onSyncCalendarMemory: () => Promise<void> = async (): Promise<void> => {};
  onReadCalendarMemory: () => Promise<void> = async (): Promise<void> => {};
  onMailChanged: () => void = (): void => {};
  onSyncMail: () => Promise<void> = async (): Promise<void> => {};
  @StorageLink(STARTUP_SOURCE_SYNC_ENABLED_KEY) private startupSyncEnabled: boolean = true;
  @State private locationServiceEnabled: boolean = false;
  @State private locationDegraded: boolean = false; // 只授权模糊定位（精确拒绝）

  aboutToAppear(): void {
    this.scheduleDetailScroll();
    this.startupSyncEnabled = new StartupSourceSync((getContext(this) as common.Context).filesDir).isEnabled();
    this.locationServiceEnabled = RecLocationService.isEnabled((getContext(this) as common.Context).filesDir);
    try { DebugSettings.initialize(getContext(this) as common.Context); } catch (e) {
      showToastSafely('读取 Debug 设置失败：' + (e as Error).message, 2500);
    }
    this.debugSwitchValue = DebugSettings.isEnabled();
    PersonalMemoryAccess.isEnabled(getContext(this) as common.Context).then((enabled: boolean): void => {
      this.personalMemoryA2aEnabled = enabled;
    }).catch((): void => {
      this.personalMemoryA2aEnabled = false;
    });
    this.migrateGalleryDefaultValues();
    this.restoreMaskedDefaultSecrets();
    this.upgradeLegacyVoiceTtsBaseUrl();
  }

  private migrateGalleryDefaultValues(): void {
    if (galleryApiUsesLegacyDefaults(this.galleryApiBaseUrl, this.galleryModel)) {
      this.galleryApiBaseUrl = DEFAULT_GALLERY_API_BASE_URL;
      this.galleryApiKey = DEFAULT_GALLERY_API_KEY;
      this.galleryModel = DEFAULT_GALLERY_MODEL;
      AppStorage.setOrCreate(GALLERY_API_BASE_URL_DEFAULT_SNAPSHOT, DEFAULT_GALLERY_API_BASE_URL);
      AppStorage.setOrCreate(GALLERY_API_KEY_DEFAULT_SNAPSHOT, DEFAULT_GALLERY_API_KEY);
      AppStorage.setOrCreate(GALLERY_MODEL_DEFAULT_SNAPSHOT, DEFAULT_GALLERY_MODEL);
    } else {
      this.galleryApiBaseUrl = this.migrateGalleryDefaultValue(this.galleryApiBaseUrl,
        DEFAULT_GALLERY_API_BASE_URL, [''], GALLERY_API_BASE_URL_DEFAULT_SNAPSHOT);
      this.galleryApiKey = this.migrateGalleryDefaultValue(this.galleryApiKey,
        DEFAULT_GALLERY_API_KEY, [''], GALLERY_API_KEY_DEFAULT_SNAPSHOT);
      this.galleryModel = this.migrateGalleryDefaultValue(this.galleryModel,
        DEFAULT_GALLERY_MODEL, [''], GALLERY_MODEL_DEFAULT_SNAPSHOT);
    }
    this.galleryEmbeddingApiKey = this.migrateGalleryDefaultValue(this.galleryEmbeddingApiKey,
      DEFAULT_GALLERY_EMBEDDING_API_KEY, [''], GALLERY_EMBEDDING_API_KEY_DEFAULT_SNAPSHOT);
    this.galleryAmapWebKey = this.migrateGalleryDefaultValue(this.galleryAmapWebKey,
      DEFAULT_GALLERY_AMAP_WEB_KEY, [''], GALLERY_AMAP_WEB_KEY_DEFAULT_SNAPSHOT);
  }

  private migrateGalleryDefaultValue(currentValue: string, configuredDefault: string, legacyDefaults: string[],
    snapshotKey: string): string {
    let storedSnapshot = AppStorage.get(snapshotKey) as string;
    let lastAppliedDefault = storedSnapshot === undefined ? '' : storedSnapshot;
    let nextValue = migrateDefaultSettingValue(currentValue, configuredDefault, legacyDefaults, lastAppliedDefault);
    AppStorage.setOrCreate(snapshotKey, configuredDefault);
    return nextValue;
  }

  private restoreMaskedDefaultSecrets(): void {
    this.cloudApiKey = restoreMaskedSensitiveSettingDefault(this.cloudApiKey, DEFAULT_ENDPOINT_CONFIG.cloudApiKey);
    this.cloudPlannerApiKey = restoreMaskedSensitiveSettingDefault(this.cloudPlannerApiKey,
      DEFAULT_ENDPOINT_CONFIG.cloudPlannerApiKey);
    this.cloudDeciderApiKey = restoreMaskedSensitiveSettingDefault(this.cloudDeciderApiKey,
      DEFAULT_ENDPOINT_CONFIG.cloudDeciderApiKey);
    this.avatarImageApiKey = restoreMaskedSensitiveSettingDefault(this.avatarImageApiKey,
      DEFAULT_ENDPOINT_CONFIG.avatarImageApiKey);
    this.voiceTtsApiKey = restoreMaskedSensitiveSettingDefault(this.voiceTtsApiKey,
      DEFAULT_ENDPOINT_CONFIG.voiceTtsApiKey);
    this.galleryApiKey = restoreMaskedSensitiveSettingDefault(this.galleryApiKey, DEFAULT_GALLERY_API_KEY);
    this.galleryEmbeddingApiKey =
      restoreMaskedSensitiveSettingDefault(this.galleryEmbeddingApiKey, DEFAULT_GALLERY_EMBEDDING_API_KEY);
    this.galleryAmapWebKey = restoreMaskedSensitiveSettingDefault(this.galleryAmapWebKey,
      DEFAULT_GALLERY_AMAP_WEB_KEY);
  }

  private upgradeLegacyVoiceTtsBaseUrl(): void {
    // 只迁移旧默认值；用户手动配置的其他 OpenAI-compatible 地址保持不变。
    if (this.voiceTtsBaseUrl.trim() === LEGACY_MIMO_TTS_BASE_URL) {
      this.voiceTtsBaseUrl = DEFAULT_ENDPOINT_CONFIG.voiceTtsBaseUrl;
    }
  }

  private closeSensitiveInputs(): void {
    if (this.activeSensitiveInputId.length > 0) {
      this.activeSensitiveInputId = '';
    }
  }

  private setActiveSensitiveInput(id: string): void {
    this.activeSensitiveInputId = id;
  }

  private resetDetailScroll(): void {
    if (!isSettingsSectionSelected(this.selectedSectionId)) { return; }
    try {
      this.detailScroller.scrollEdge(Edge.Top);
      this.onScrollTargetChange(SettingsScrollTarget.None);
    } catch (e) {}
  }

  private scheduleDetailScroll(): void {
    let revision = ++this.detailScrollRevision;
    let section = this.selectedSectionId;
    if (!isSettingsSectionSelected(section)) { return; }
    // Wait for the detail layout, including the downloaded-model list, before
    // scrolling. A newer navigation invalidates earlier frame callbacks.
    this.getUIContext().postFrameCallback(new SettingsScrollFrame((): void => {
      if (revision !== this.detailScrollRevision || section !== this.selectedSectionId) { return; }
      this.resetDetailScroll();
    }));
  }

  private onScrollTargetChanged(): void {
    if (this.scrollTarget !== SettingsScrollTarget.None) { this.scheduleDetailScroll(); }
  }

  aboutToDisappear(): void { this.detailScrollRevision++; }

  private openSection(id: SettingsSectionId): void {
    this.onScrollTargetChange(SettingsScrollTarget.None);
    this.onSelectSection(normalizeSettingsSectionId(id));
  }

  private onSelectedSectionChanged(): void {
    this.closeSensitiveInputs();
    if (this.selectedSectionId !== SettingsSectionId.ModelAgents) { this.onScrollTargetChange(SettingsScrollTarget.None); }
    this.scheduleDetailScroll();
  }

  private closeSection(): void {
    this.closeSensitiveInputs();
    if (this.onBackRequest()) { return; }
    this.onSelectSection(settingsParentSection(this.selectedSectionId));
  }

  private sectionInitial(id: SettingsSectionId): string {
    if (id === SettingsSectionId.PersonalPrivacy) {
      return 'P';
    }
    if (id === SettingsSectionId.DataCollection) {
      return 'D';
    }
    if (id === SettingsSectionId.ModelAgents) {
      return 'M';
    }
    return 'S';
  }

  private activeSectionTitle(): string {
    return settingsSectionTitle(this.selectedSectionId as SettingsSectionId);
  }

  private isCollectionSection(): boolean {
    return this.selectedSectionId === SettingsSectionId.DataCollection ||
      settingsParentSection(this.selectedSectionId) === SettingsSectionId.DataCollection;
  }

  private confirmDanger(config: SettingsConfirmConfig, action: () => void): void {
    promptAction.showDialog({
      title: config.title,
      message: config.message,
      buttons: [
        { text: '取消', color: settingsActionColor(SettingsActionKind.Secondary) },
        { text: config.confirmText, color: settingsActionColor(SettingsActionKind.Danger) }
      ]
    }).then((data: promptAction.ShowDialogSuccessResponse) => {
      if (data.index === 1) {
        action();
      }
    }).catch(() => {});
  }

  @Builder SectionTitle(id: SettingsSectionId) {
    Column() {
      Text(settingsSectionTitle(id))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.text('#11182F'))
        .width('100%')
      Text(settingsSectionSubtitle(id))
        .fontSize(12)
        .fontColor(AppTheme.text('#7B8290'))
        .width('100%')
        .margin({ top: 4 })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .margin({ bottom: 14 })
    .onClick(() => { this.closeSensitiveInputs(); })
  }

  @Builder FieldLabel(label: string) {
    Text(label)
      .fontSize(13)
      .fontColor(AppTheme.text(SETTINGS_MUTED_TEXT_COLOR))
      .width('100%')
      .margin({ top: 8, bottom: 6 })
      .onClick(() => { this.closeSensitiveInputs(); })
  }

  @Builder SettingsTextInput(label: string, value: string, placeholder: string,
    onValueChange: (value: string) => void, onNormalize: () => void) {
    CollectionFormDivider()
    CollectionFormInput({ label: label, value: value, placeholder: placeholder,
      onChangeValue: onValueChange, onBlurValue: onNormalize })
  }

  @Builder SettingToggle(label: string, desc: string, selected: boolean, onValueChange: (value: boolean) => void) {
    SettingToggleControl({
      label: label,
      desc: desc,
      selected: selected,
      onValueChange: (value: boolean) => {
        this.closeSensitiveInputs();
        onValueChange(value);
      }
    })
  }

  @Builder VoiceTtsStylePromptTextArea() {
    TextArea({ placeholder: '留空则不发送 user 风格消息', text: this.voiceTtsStylePrompt })
      .placeholderColor($r('app.color.ui_text_placeholder'))
      .caretColor($r('app.color.ui_accent_blue'))
      .height(96)
      .width('100%')
      .maxLines(5)
      .fontSize(13)
      .lineHeight(20)
      .fontColor(AppTheme.text(SETTINGS_MUTED_TEXT_COLOR))
      .backgroundColor(AppTheme.background(SETTINGS_INPUT_BACKGROUND_COLOR))
      .borderRadius(SETTINGS_CONTROL_RADIUS)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .onClick(() => { this.closeSensitiveInputs(); })
      .onFocus(() => { this.closeSensitiveInputs(); })
      .onChange((val: string) => {
        this.voiceTtsStylePrompt = val;
      })
  }

  @Builder VoiceTtsStylePromptInput() {
    this.FieldLabel('语音风格提示')
    if (this.voiceTtsStylePromptEditorRevision % 2 === 0) {
      this.VoiceTtsStylePromptTextArea()
    } else {
      // 角色预设切换会改变外部状态；输入组件自身有编辑态，切换分支可确保文本重建同步。
      this.VoiceTtsStylePromptTextArea()
    }
  }

  @Builder VoiceTtsRolePresetButton(preset: VoiceTtsRolePreset) {
    Button(preset.label)
      .height(36)
      .width('48%')
      .fontSize(12)
      .fontColor(AppTheme.text(this.voiceTtsRolePreset === preset.id ? Color.White : settingsActionColor(SettingsActionKind.Primary)))
      .backgroundColor(AppTheme.background(this.voiceTtsRolePreset === preset.id ? settingsActionColor(SettingsActionKind.Primary) :
        '#EEF3FF'))
      .borderRadius(10)
      .margin({ right: 6, bottom: 8 })
      .onClick(() => {
        this.closeSensitiveInputs();
        let selection: VoiceTtsRoleSelection = voiceTtsSelectionFromRolePreset(preset);
        this.voiceTtsRolePreset = selection.rolePreset;
        this.voiceTtsVoice = selection.voice;
        this.voiceTtsStylePrompt = selection.stylePrompt;
        this.voiceTtsStylePromptEditorRevision++;
      })
  }

  @Builder VoiceTtsVoicePresetButton(voice: VoiceTtsVoicePreset) {
    Button(voice)
      .height(34)
      .width('31%')
      .fontSize(11)
      .fontColor(AppTheme.text(this.voiceTtsVoice === voice ? Color.White : settingsActionColor(SettingsActionKind.Primary)))
      .backgroundColor(AppTheme.background(this.voiceTtsVoice === voice ? settingsActionColor(SettingsActionKind.Primary) : '#EEF3FF'))
      .borderRadius(10)
      .margin({ right: 6, bottom: 8 })
      .onClick(() => {
        this.closeSensitiveInputs();
        this.voiceTtsVoice = voice;
      })
  }

  @Builder VoiceTtsPresetSettings() {
    this.SettingToggle('流式语音合成', '开启后首批 PCM 到达即播放，失败时回退 WAV 合成',
      this.voiceTtsStreamingEnabled, (value: boolean) => { this.voiceTtsStreamingEnabled = value; })
    this.FieldLabel('助手朗读角色')
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(VOICE_TTS_ROLE_PRESETS, (preset: VoiceTtsRolePreset) => {
        this.VoiceTtsRolePresetButton(preset)
      }, (preset: VoiceTtsRolePreset) => preset.id)
    }
    .width('100%')
    this.FieldLabel('语音合成音色')
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(MIMO_CHINESE_VOICE_PRESETS, (voice: VoiceTtsVoicePreset) => {
        this.VoiceTtsVoicePresetButton(voice)
      }, (voice: VoiceTtsVoicePreset) => voice)
    }
    .width('100%')
    this.VoiceTtsStylePromptInput()
  }

  @Builder SettingsListItem(item: SettingsSectionItem) {
    Row() {
      Text(this.sectionInitial(item.id))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.text(Color.White))
        .width(44)
        .height(44)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppTheme.filledBackground('#4F68FF'))
        .borderRadius(14)
      Column() {
        Text(item.title)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text('#11182F'))
          .width('100%')
        Text(item.subtitle)
          .fontSize(12)
          .fontColor(AppTheme.text('#7B8290'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 4 })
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
    .onClick(() => { this.openSection(item.id); })
  }

  private setDebugEnabled(enabled: boolean): void {
    this.debugSwitchValue = enabled;
    try { DebugSettings.setEnabled(getContext(this) as common.Context, enabled); } catch (e) {
      showToastSafely('保存 Debug 设置失败：' + (e as Error).message, 2500);
    }
    this.debugSwitchValue = DebugSettings.isEnabled();
  }

  private onDebugSettingChanged(): void {
    this.debugSwitchValue = this.debugEnabled;
  }

  @Builder DebugSwitch() {
    Row() {
      Column() {
        Text('开启 Debug').fontSize(16).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F')).width('100%')
        Text('开启后显示并记录聊天调试日志')
          .fontSize(12).fontColor(AppTheme.text('#7B8290')).width('100%').maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ top: 4 })
      }.alignItems(HorizontalAlign.Start).layoutWeight(1).margin({ right: 12 })
      Toggle({ type: ToggleType.Switch, isOn: this.debugSwitchValue })
        .selectedColor(AppTheme.background('#4F68FF'))
        .onChange((enabled: boolean): void => { this.setDebugEnabled(enabled); })
    }.width('92%').padding(16).backgroundColor(AppTheme.background(Color.White)).borderRadius(18).margin({ top: 12 })
  }

  @Builder SelfHdcTestEntry() {
    Row() {
      Text('HDC')
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.text(Color.White))
        .width(44)
        .height(44)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppTheme.filledBackground('#287D75'))
        .borderRadius(14)
      Column() {
        Text('手机 HDC')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text('#11182F'))
          .width('100%')
        Text(this.debugEnabled ? '连接设置 · 自控测试 · 手机任务日志' : '连接设置 · 自控测试')
          .fontSize(12)
          .fontColor(AppTheme.text('#7B8290'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 4 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12, right: 10 })
      Text('›').fontSize(28).fontColor(AppTheme.text('#8A93A3'))
    }
    .width('92%')
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(18)
    .margin({ top: 12 })
    .onClick(() => { router.pushUrl({ url: 'pages/settings/SelfHdcTestPage' }); })
  }

  private userProfileEntrySubtitle(): string {
    return '姓名、年龄、籍贯、职业等基本信息（选填）';
  }

  @Builder UserProfileEntryCard() {
    Row() {
      Text('资')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.text(Color.White))
        .width(44)
        .height(44)
        .textAlign(TextAlign.Center)
        .backgroundColor(AppTheme.filledBackground('#4F68FF'))
        .borderRadius(14)
      Column() {
        Text('补齐资料')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text('#11182F'))
          .width('100%')
        Text(this.userProfileEntrySubtitle())
          .fontSize(12)
          .fontColor(AppTheme.text('#7B8290'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 4 })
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
    .onClick(() => {
      router.pushUrl({ url: 'pages/settings/UserProfilePage' });
    })
  }

  // 个人记忆入口：独立页面呈现服务状态、全部记忆、待确认候选和目标，可确认、忽略或选择不再记住。
  @Builder PersonalMemoryEntryCard() {
    Row() {
      Stack({ alignContent: Alignment.Center }) {
        Text('记')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text(Color.White))
      }
      .width(44)
      .height(44)
      .backgroundColor(AppTheme.filledBackground('#0F9D58'))
      .borderRadius(14)

      Column() {
        Text('个人记忆')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text('#11182F'))
          .width('100%')
        Text('查看应用为你保留的全部记忆，确认候选，或选择不再记住')
          .fontSize(12)
          .fontColor(AppTheme.text('#7B8290'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 4 })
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
    .onClick(() => {
      router.pushUrl({ url: 'pages/settings/PersonalMemoryPage' });
    })
  }

  @Builder SettingsSectionList() {
    Column() {
      this.UserProfileEntryCard()
      HuaweiAccountCard({ sessionActive: this.huaweiAccountSessionActive })
      this.PersonalMemoryEntryCard()
      this.DebugSwitch()
      this.SelfHdcTestEntry()
      Text('设置与服务')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppTheme.text(SETTINGS_SECONDARY_TEXT_COLOR))
        .width('92%')
        .margin({ top: 22, bottom: 2 })
      ForEach(SETTINGS_SECTION_ITEMS, (item: SettingsSectionItem) => {
        this.SettingsListItem(item)
      }, (item: SettingsSectionItem) => String(item.id))
    }
    .width('100%')
    .padding({ top: APP_HEADER_CONTENT_GAP, bottom: 110 })
  }

  @Builder SettingsDetailHeader() {
    AppHeader({ title: this.activeSectionTitle(), showBackButton: true,
      onBackClick: (): void => { this.closeSection(); } })
  }

  @Builder SelectedSectionContent() {
    Column() {
      if (this.selectedSectionId === SettingsSectionId.CloudModelAdvanced) {
        this.CloudModelAdvancedSection()
      } else if (this.selectedSectionId === SettingsSectionId.PersonalPrivacy) {
        this.PrivacySection()
      } else if (this.selectedSectionId === SettingsSectionId.DataCollection) {
        this.DataCollectionSection()
      } else if (settingsParentSection(this.selectedSectionId) === SettingsSectionId.DataCollection) {
        this.CollectionSourceSection()
      } else if (this.selectedSectionId === SettingsSectionId.ModelAgents) {
        this.ModelAgentsSection()
      } else if (this.selectedSectionId === SettingsSectionId.StorageAbout) {
        this.StorageAboutSection()
      }
    }
    .width('100%')
  }

  @Builder PrivacySection() {
    Column() {
      this.SectionTitle(SettingsSectionId.PersonalPrivacy)
      this.PrivacyDeclarationEntry()
      SettingsGroupCard({
        title: '小艺读取个人记忆',
        subtitle: '需要 API 24 或更新系统；可查询已同步的各类记忆摘要',
        contentBuilder: () => { this.XiaoyiPersonalMemoryGroup() }
      })
      SettingsGroupCard({
        title: 'Agent 确认策略',
        subtitle: '控制本地与云端 Agent 动作是否需要人工确认',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.AgentConfirmPolicyGroup() }
      })
    }
    .width(SETTINGS_PAGE_HORIZONTAL_PADDING)
    .margin({ top: 16, bottom: 110 })
  }

  @Builder AgentConfirmPolicyGroup() {
    this.SettingToggle('本地 Agent 自动同意', '关闭后每次端侧模型动作都会弹窗确认', this.autoConfirm,
      (value: boolean) => { this.autoConfirm = value; })
    this.SettingToggle('云端 Agent 自动同意', '关闭后云端模型动作需要手动确认后发给 PC', this.cloudAutoConfirm,
      (value: boolean) => { this.cloudAutoConfirm = value; })
  }

  @Builder XiaoyiPersonalMemoryGroup() {
    this.SettingToggle('允许小艺查询个人记忆',
      '使用已配置的云端 Agent 查询外卖、微信等记忆；需登录及联网；不提供证件号码、详细住址',
      this.personalMemoryA2aEnabled && this.privacyConsentState === 'accepted',
      (enabled: boolean): void => {
        PersonalMemoryAccess.setEnabled(getContext(this) as common.Context, enabled).then((saved: boolean): void => {
          this.personalMemoryA2aEnabled = saved;
        }).catch((e: Error): void => {
          this.personalMemoryA2aEnabled = false;
          showToastSafely(e.message || '设置保存失败', 1800);
        });
      })
  }

  @Builder PrivacyDeclarationEntry() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        Column({ space: 5 }) {
          Text('隐私政策')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppTheme.text($r('sys.color.ohos_id_color_text_primary')))
          Text('查看应用隐私政策')
            .fontSize(12)
            .fontColor(AppTheme.text($r('sys.color.ohos_id_color_text_secondary')))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text('›').fontSize(24).fontColor(AppTheme.text($r('sys.color.ohos_id_color_text_secondary')))
      }
      .width('100%')
    }
    .width('92%')
    .padding(18)
    .borderRadius(20)
    .backgroundColor(AppTheme.background($r('sys.color.ohos_id_color_dialog_bg')))
    .margin({ top: 16 })
    .onClick(() => { HuaweiPrivacyAccess.openPolicy(this.getUIContext()); })
  }

  @Builder AvatarImageServiceGroup() {
    SettingInput({
      label: '数字分身图片服务',
      value: hiddenDefaultSettingEditorValue(this.avatarImageBaseUrl, DEFAULT_ENDPOINT_CONFIG.avatarImageBaseUrl),
      placeholder: hiddenDefaultSettingPlaceholder(this.avatarImageBaseUrl,
        DEFAULT_ENDPOINT_CONFIG.avatarImageBaseUrl, '输入图片服务 URL'),
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.avatarImageBaseUrl = value; }
    })
    SensitiveSettingInput({
      sensitiveId: 'avatarImageApiKey',
      activeSensitiveId: this.activeSensitiveInputId,
      label: '数字分身图片 API Key',
      value: this.avatarImageApiKey,
      defaultValue: DEFAULT_ENDPOINT_CONFIG.avatarImageApiKey,
      placeholder: '图片服务密钥',
      onActiveSensitiveChange: (value: string) => { this.setActiveSensitiveInput(value); },
      onValueChange: (value: string) => { this.avatarImageApiKey = value; }
    })
    SettingInput({
      label: '文生图模型',
      value: this.avatarTextToImageModel,
      placeholder: DEFAULT_ENDPOINT_CONFIG.avatarImageModel,
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.avatarTextToImageModel = value; }
    })
    SettingInput({
      label: '图生图模型',
      value: this.avatarImageToImageModel,
      placeholder: DEFAULT_ENDPOINT_CONFIG.avatarImageModel,
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.avatarImageToImageModel = value; }
    })
    SettingInput({
      label: '图片尺寸',
      value: this.avatarImageSize,
      placeholder: '默认 ' + DEFAULT_ENDPOINT_CONFIG.avatarImageSize,
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.avatarImageSize = value; }
    })
  }

  @Builder CollectionSourceEntries() {
    CollectionSourceRow({ title: '日历分析', detail: '同步日程与个人记忆', icon: $r('app.media.source_calendar'),
      showSync: true, syncEnabled: this.calendarSourceSyncReady && !this.calendarMemoryRefreshing && !this.sourceSyncPending,
      syncing: this.sourceSyncPending === 'calendar', onSync: this.onQuickSyncCalendar,
      tint: '#FF9500', onOpen: (): void => { this.openSection(SettingsSectionId.CalendarAnalysis); } })
    CollectionFormDivider()
    CollectionSourceRow({ title: '邮箱分析', detail: '账号设置与近三天邮件筛选', icon: $r('app.media.source_mail'),
      showSync: true, syncEnabled: this.mailSourceSyncReady && !this.calendarMemoryRefreshing && !this.sourceSyncPending,
      syncing: this.sourceSyncPending === 'mail', onSync: this.onQuickSyncMail,
      onOpen: (): void => { this.openSection(SettingsSectionId.MailAnalysis); } })
    CollectionFormDivider()
    CollectionSourceRow({ title: '图库分析', detail: '读取照片、截图并理解内容', icon: $r('app.media.source_gallery'),
      tint: '#AF52DE', onOpen: (): void => { router.pushUrl({ url: 'pages/gallery/GalleryPage' }); } })
  }

  @Builder CollectionAuxiliaryEntries() {
    CollectionSourceRow({ title: '文字识别', detail: 'OCR 预筛与并发', icon: $r('app.media.source_gallery'),
      tint: '#8E8E93', onOpen: (): void => { this.openSection(SettingsSectionId.OcrCollection); } })
    CollectionFormDivider()
    CollectionSourceRow({ title: '图片位置', detail: '拍摄位置解析与图片缩放', icon: $r('app.media.source_gallery'),
      tint: '#8E8E93', onOpen: (): void => { this.openSection(SettingsSectionId.MapCollection); } })
  }

  private changeStartupSyncEnabled(enabled: boolean): void {
    try {
      new StartupSourceSync((getContext(this) as common.Context).filesDir).setEnabled(enabled);
      this.startupSyncEnabled = enabled;
    } catch (e) { showToastSafely('自动更新设置未保存，请重试'); }
  }

  // P3 位置服务开关（TripScenarioDesign §8）：打开时申请权限；关闭时清缓存+删基线。
  private async changeLocationServiceEnabled(enabled: boolean): Promise<void> {
    let ctx = getContext(this) as common.UIAbilityContext;
    let filesDir = ctx.filesDir;
    if (!enabled) {
      RecLocationService.clearCache(filesDir);
      RecLocationService.setEnabled(filesDir, false);
      this.locationServiceEnabled = false;
      this.locationDegraded = false;
      return;
    }
    let permissions: Permissions[] = ['ohos.permission.APPROXIMATELY_LOCATION', 'ohos.permission.LOCATION'];
    let approxGranted = false;
    let preciseGranted = false;
    try {
      let result = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(ctx, permissions);
      let authResults = result.authResults;
      // 两个权限顺序与 permissions 数组一致：[0]=模糊 [1]=精确
      approxGranted = authResults.length > 0 && authResults[0] === 0;
      preciseGranted = authResults.length > 1 && authResults[1] === 0;
    } catch (e) {
      showToastSafely('定位授权失败，请重试');
      return;
    }
    if (!approxGranted) {
      // 连模糊定位都拒绝 → 开关回弹关
      showToastSafely('未获得定位授权，位置相关推荐不可用');
      return;
    }
    RecLocationService.setEnabled(filesDir, true);
    this.locationServiceEnabled = true;
    this.locationDegraded = !preciseGranted;
  }

  @Builder StartupSyncSettings() {
    CollectionFormSwitch({ label: '每日自动更新', selected: this.startupSyncEnabled,
      detail: '距离上次成功满24小时后，检查已开启的邮件、日历和新增聊天',
      onChangeValue: (enabled: boolean): void => { this.changeStartupSyncEnabled(enabled); } })
  }

  @Builder DataCollectionSection() {
    Column() {
      CollectionFormGroup({ title: '同步', footer: '距上次成功处理满24小时后，打开应用时检查已开启的来源。未授权或未配置的来源会跳过；失败可手动重试。关闭不影响手动操作。',
        contentBuilder: (): void => { this.StartupSyncSettings(); } })
      CollectionFormGroup({ title: '采集来源', contentBuilder: (): void => { this.CollectionSourceEntries(); } })
      CollectionFormGroup({ title: '辅助设置', contentBuilder: (): void => { this.CollectionAuxiliaryEntries(); } })
    }.width('92%').constraintSize({ maxWidth: 720 }).margin({ top: 12, bottom: 110 })
  }

  @Builder CollectionSourceSection() {
    Column() {
      if (this.selectedSectionId === SettingsSectionId.CalendarAnalysis) {
        CalendarMemoryPanel({ memoryRefreshing: this.calendarMemoryRefreshing,
          onSync: async (): Promise<void> => { await this.onReadCalendarMemory(); },
          onMemoryChanged: async (): Promise<void> => { await this.onSyncCalendarMemory(); } })
      } else if (this.selectedSectionId === SettingsSectionId.MailAnalysis) {
        MailSettingsPanel({ memoryRefreshing: this.calendarMemoryRefreshing,
          onChanged: (): void => { this.onMailChanged(); },
          onSync: async (): Promise<void> => { await this.onSyncMail(); } })
      } else if (this.selectedSectionId === SettingsSectionId.OcrCollection) {
        CollectionFormGroup({ title: '文字识别', footer: '设置自动保存，用于图库分析的本地文字识别。',
          contentBuilder: (): void => { this.OcrSettingsGroup(); } })
      } else if (this.selectedSectionId === SettingsSectionId.MapCollection) {
        CollectionFormGroup({ title: '图片位置', footer: '设置自动保存，位置解析需要有效的地图服务 Key。',
          contentBuilder: (): void => { this.MapSettingsGroup(); } })
      }
    }.width('92%').constraintSize({ maxWidth: 720 }).margin({ top: 12, bottom: 110 })
  }

  @Builder GalleryAnalysisGroup() {
    SettingInput({
      label: '图库 API Base URL',
      value: hiddenDefaultSettingEditorValue(this.galleryApiBaseUrl, DEFAULT_GALLERY_API_BASE_URL),
      placeholder: hiddenDefaultSettingPlaceholder(this.galleryApiBaseUrl, DEFAULT_GALLERY_API_BASE_URL,
        '输入图库 API Base URL'),
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.galleryApiBaseUrl = value; }
    })
    SensitiveSettingInput({
      sensitiveId: 'galleryApiKey',
      activeSensitiveId: this.activeSensitiveInputId,
      label: '图库 API Key',
      value: this.galleryApiKey,
      defaultValue: DEFAULT_GALLERY_API_KEY,
      placeholder: '图库分析服务密钥',
      onActiveSensitiveChange: (value: string) => { this.setActiveSensitiveInput(value); },
      onValueChange: (value: string) => { this.galleryApiKey = value; }
    })
    SettingInput({
      label: '图库大模型',
      value: this.galleryModel,
      placeholder: '留空则不发送 model 字段',
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.galleryModel = value; }
    })
    this.SettingToggle('字段级并发请求', '同一张图并发请求各分析字段，降低整包 JSON 解析失败概率',
      this.galleryParallelFieldRequests === 'true',
      (value: boolean) => { this.galleryParallelFieldRequests = value ? 'true' : 'false'; })
    SettingInput({
      label: '大模型并发请求数',
      value: this.galleryModelConcurrency,
      placeholder: DEFAULT_GALLERY_MODEL_CONCURRENCY,
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.galleryModelConcurrency = value; }
    })
  }

  @Builder OcrSettingsGroup() {
    CollectionFormSwitch({ label: '跳过本地 OCR', detail: '设备不支持本地 OCR 时开启',
      selected: this.gallerySkipOcr === 'true',
      onChangeValue: (value: boolean): void => { this.gallerySkipOcr = value ? 'true' : 'false'; } })
    CollectionFormDivider()
    CollectionFormSwitch({ label: 'OCR 关键词预筛', detail: '自动分析前先用关键词过滤图片',
      selected: this.galleryUseOcrKeywordFilter === 'true',
      onChangeValue: (value: boolean): void => { this.galleryUseOcrKeywordFilter = value ? 'true' : 'false'; } })
    CollectionFormDivider()
    CollectionFormInput({ label: 'OCR 并发请求数', value: this.galleryOcrConcurrency,
      placeholder: DEFAULT_GALLERY_OCR_CONCURRENCY, inputType: InputType.Number,
      onChangeValue: (value: string): void => { this.galleryOcrConcurrency = value; } })
  }

  @Builder EmbeddingSettingsGroup() {
    SettingInput({
      label: 'Embedding 并发请求数',
      value: this.galleryEmbeddingConcurrency,
      placeholder: DEFAULT_GALLERY_EMBEDDING_CONCURRENCY,
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.galleryEmbeddingConcurrency = value; }
    })
    this.SettingToggle('使用云端 Embedding API', '关闭时使用华为端侧 Embedding',
      this.galleryEmbeddingMode === 'remote',
      (value: boolean) => { this.galleryEmbeddingMode = value ? 'remote' : 'huawei_local'; })
    SettingInput({
      label: 'Embedding Base URL',
      value: hiddenDefaultSettingEditorValue(this.galleryEmbeddingBaseUrl, DEFAULT_GALLERY_EMBEDDING_BASE_URL),
      placeholder: hiddenDefaultSettingPlaceholder(this.galleryEmbeddingBaseUrl, DEFAULT_GALLERY_EMBEDDING_BASE_URL,
        '输入 Embedding Base URL'),
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.galleryEmbeddingBaseUrl = value; }
    })
    SensitiveSettingInput({
      sensitiveId: 'galleryEmbeddingApiKey',
      activeSensitiveId: this.activeSensitiveInputId,
      label: 'Embedding API Key',
      value: this.galleryEmbeddingApiKey,
      defaultValue: DEFAULT_GALLERY_EMBEDDING_API_KEY,
      placeholder: 'Embedding 服务密钥',
      onActiveSensitiveChange: (value: string) => { this.setActiveSensitiveInput(value); },
      onValueChange: (value: string) => { this.galleryEmbeddingApiKey = value; }
    })
    SettingInput({
      label: 'Embedding 模型',
      value: this.galleryEmbeddingModel,
      placeholder: DEFAULT_GALLERY_EMBEDDING_MODEL,
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.galleryEmbeddingModel = value; }
    })
  }

  @Builder MapSettingsGroup() {
    CollectionFormSwitch({ label: '位置服务', selected: this.locationServiceEnabled,
      detail: '开启后在首页可见时单次定位，用于到家提醒与行程到达推荐；关闭即清除本地位置缓存',
      onChangeValue: (enabled: boolean): void => { this.changeLocationServiceEnabled(enabled); } })
    if (this.locationServiceEnabled && this.locationDegraded) {
      Text('未获得精确定位：到家/离家围栏提醒不可用，行程城市级到达推荐仍可用。')
        .fontSize(12).lineHeight(18).fontColor(AppTheme.text('#B26A00'))
        .width('100%').padding({ left: 16, right: 16, bottom: 8 })
    }
    CollectionFormDivider()
    CollectionFormInput({ label: '图片分析缩放比例', value: this.galleryImageScale, placeholder: DEFAULT_GALLERY_IMAGE_SCALE,
      onChangeValue: (value: string): void => { this.galleryImageScale = value; } })
    CollectionFormDivider()
    CollectionFormInput({ label: '高德 Web 服务 Key', value: this.galleryAmapWebKey, secret: true,
      placeholder: '用于拍摄位置逆地理编码',
      onChangeValue: (value: string): void => { this.galleryAmapWebKey = value; } })
  }

  @Builder ModelAgentsSection() {
    Column() {
      this.SectionTitle(SettingsSectionId.ModelAgents)
      SettingsGroupCard({
        title: '云端模型',
        subtitle: '留空使用默认配置，填写后同时用于 Planner 和 Decider',
        purpose: '提供云端对话、任务规划和手机截图决策能力。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.UnifiedCloudModelGroup() }
      })
    }
    .width(SETTINGS_PAGE_HORIZONTAL_PADDING)
    .margin({ top: 16, bottom: 110 })
  }

  @Builder CloudModelAdvancedSection() {
    Column() {
      this.SectionTitle(SettingsSectionId.CloudModelAdvanced)
      SettingsGroupCard({
        title: 'Planner · 任务规划',
        purpose: '用于云端对话、任务规划、个人记忆查询与信息整理。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.CloudPlannerGroup() }
      })
      SettingsGroupCard({
        title: 'Decider · 看图决策',
        purpose: '读取手机截图并决定点击、滑动、输入等操作，需要支持图片输入的模型。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.CloudDeciderGroup() }
      })
      SettingsGroupCard({
        title: 'MCP 工具服务',
        purpose: '连接支持 MCP JSON-RPC/Streamable HTTP 的工具服务；与 Planner/Decider URL 独立。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.McpServiceGroup() }
      })
      SettingsGroupCard({
        title: '语音合成服务',
        purpose: '把 AI 回复合成为语音，用于助手朗读和语音聊天。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.VoiceTtsServiceGroup() }
      })
      SettingsGroupCard({
        title: '数字分身图片服务',
        purpose: '根据个人画像生成数字分身头像，可分别配置文生图和图生图模型。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.AvatarImageServiceGroup() }
      })
      SettingsGroupCard({
        title: '图库分析模型',
        purpose: '识别照片和截图，提取主题、内容摘要与生活记忆，需要支持图片输入的模型。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.GalleryAnalysisGroup() }
      })
      SettingsGroupCard({
        title: 'Embedding · 语义检索',
        purpose: '把图库内容摘要和搜索词转为向量，支持按含义查找图片，可选端侧或云端模式。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.EmbeddingSettingsGroup() }
      })
      SettingsGroupCard({
        title: '上下文压缩',
        purpose: '控制聊天历史何时压缩、保留多少轮对话，减少上下文占用。',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.ContextCompressionGroup() }
      })
    }
    .width(SETTINGS_PAGE_HORIZONTAL_PADDING)
    .margin({ top: 16, bottom: 110 })
  }

  private storedCloudSettings(): CloudModelConfig {
    return {
      plannerBaseUrl: this.cloudPlannerBaseUrl, plannerModel: this.cloudPlannerModel,
      plannerApiKey: this.cloudPlannerApiKey, deciderBaseUrl: this.cloudDeciderBaseUrl,
      deciderModel: this.cloudDeciderModel, deciderApiKey: this.cloudDeciderApiKey, apiKey: this.cloudApiKey,
      mcpBaseUrl: this.mcpBaseUrl, mcpApiKey: this.mcpApiKey
    };
  }

  private updateUnifiedCloudField(field: string, value: string): void {
    let next = updateUnifiedCloudSetting(this.storedCloudSettings(), field, value);
    this.cloudPlannerBaseUrl = next.plannerBaseUrl;
    this.cloudDeciderBaseUrl = next.deciderBaseUrl;
    this.cloudPlannerModel = next.plannerModel;
    this.cloudDeciderModel = next.deciderModel;
    this.cloudPlannerApiKey = next.plannerApiKey || '';
    this.cloudDeciderApiKey = next.deciderApiKey || '';
    this.cloudApiKey = next.apiKey;
  }

  @Builder UnifiedCloudModelGroup() {
    SettingInput({
      label: '云端模型 URL',
      value: sharedCloudSettingEditorValue(this.cloudPlannerBaseUrl, this.cloudDeciderBaseUrl,
        DEFAULT_ENDPOINT_CONFIG.cloudPlannerBaseUrl, DEFAULT_ENDPOINT_CONFIG.cloudDeciderBaseUrl),
      placeholder: cloudSettingValuesDiffer(this.cloudPlannerBaseUrl, this.cloudDeciderBaseUrl,
        DEFAULT_ENDPOINT_CONFIG.cloudPlannerBaseUrl, DEFAULT_ENDPOINT_CONFIG.cloudDeciderBaseUrl) ?
        '已分别配置，填写后同时覆盖两者' : '留空使用默认 URL，可填服务地址或 chat/completions 地址',
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.updateUnifiedCloudField('url', value); }
    })
    SettingInput({
      label: '模型名',
      value: sharedCloudSettingEditorValue(this.cloudPlannerModel, this.cloudDeciderModel,
        DEFAULT_ENDPOINT_CONFIG.cloudPlannerModel, DEFAULT_ENDPOINT_CONFIG.cloudDeciderModel),
      placeholder: cloudSettingValuesDiffer(this.cloudPlannerModel, this.cloudDeciderModel,
        DEFAULT_ENDPOINT_CONFIG.cloudPlannerModel, DEFAULT_ENDPOINT_CONFIG.cloudDeciderModel) ?
        '已分别配置，填写后同时覆盖两者' : '留空使用默认模型，或输入服务商提供的模型 ID',
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.updateUnifiedCloudField('model', value); }
    })
    SensitiveSettingInput({
      sensitiveId: 'unifiedCloudApiKey', activeSensitiveId: this.activeSensitiveInputId,
      label: 'API Key',
      configuredPreviewText: '*****',
      value: sharedCloudSettingEditorValue(this.cloudPlannerApiKey, this.cloudDeciderApiKey,
        DEFAULT_ENDPOINT_CONFIG.cloudPlannerApiKey, DEFAULT_ENDPOINT_CONFIG.cloudDeciderApiKey),
      placeholder: '自定义服务的 API Key',
      defaultPreviewText: cloudSettingValuesDiffer(this.cloudPlannerApiKey, this.cloudDeciderApiKey,
        DEFAULT_ENDPOINT_CONFIG.cloudPlannerApiKey, DEFAULT_ENDPOINT_CONFIG.cloudDeciderApiKey) ? '已分别配置' : '默认',
      onActiveSensitiveChange: (value: string) => { this.setActiveSensitiveInput(value); },
      onValueChange: (value: string) => { this.updateUnifiedCloudField('key', value); }
    })
    Text('支持 DeepSeek、OpenRouter、OpenAI。自定义服务请填写模型 ID 和 API Key，截图操控需选择支持图片的模型。')
      .fontSize(12).lineHeight(18).fontColor(AppTheme.text(SETTINGS_SECONDARY_TEXT_COLOR))
      .width('100%').margin({ top: 10 })
    if (cloudSettingsUseSeparateValues(this.storedCloudSettings(), defaultChatCloudConfig())) {
      Text('当前已分别配置 Planner / Decider，可进入更多设置查看；修改上方对应字段会同步覆盖两者。')
        .fontSize(12).lineHeight(18).fontColor(AppTheme.text(SETTINGS_SECONDARY_TEXT_COLOR))
        .width('100%').margin({ top: 6 })
    }
    Button('更多设置  ›')
      .width('100%').height(42).fontSize(14)
      .fontColor(AppTheme.text('#5B68FF')).backgroundColor(AppTheme.background('#F0EEFC'))
      .borderRadius(SETTINGS_CONTROL_RADIUS).margin({ top: 12 })
      .onClick((): void => {
        this.closeSensitiveInputs();
        this.openSection(SettingsSectionId.CloudModelAdvanced);
      })
  }

  @Builder McpServiceGroup() {
    SettingInput({
      label: 'MCP Endpoint', value: this.mcpBaseUrl,
      placeholder: '例如 https://host/mcp',
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.mcpBaseUrl = value; }
    })
    SensitiveSettingInput({
      sensitiveId: 'mcpApiKey', label: 'MCP API Key', value: this.mcpApiKey,
      defaultValue: '', placeholder: '可留空',
      activeSensitiveId: this.activeSensitiveInputId,
      onActiveSensitiveChange: (value: string) => { this.activeSensitiveInputId = value; },
      onValueChange: (value: string) => { this.mcpApiKey = value; }
    })
    Text('保存后由 Agent Runtime 使用；MCP 服务必须实现 initialize、tools/list、tools/call。')
      .fontSize(12).fontColor('#8A94A6').margin({ top: 8 })
  }

  @Builder CloudPlannerGroup() {
    SettingInput({
      label: 'Planner 服务',
      value: hiddenDefaultSettingEditorValue(this.cloudPlannerBaseUrl, DEFAULT_ENDPOINT_CONFIG.cloudPlannerBaseUrl),
      placeholder: hiddenDefaultSettingPlaceholder(this.cloudPlannerBaseUrl,
        DEFAULT_ENDPOINT_CONFIG.cloudPlannerBaseUrl, '输入 Planner 服务 URL'),
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.cloudPlannerBaseUrl = value; }
    })
    SettingInput({
      label: 'Planner Model',
      value: this.cloudPlannerModel,
      placeholder: DEFAULT_ENDPOINT_CONFIG.cloudPlannerModel.length > 0 ?
        DEFAULT_ENDPOINT_CONFIG.cloudPlannerModel : '留空则不传 model',
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.cloudPlannerModel = value; }
    })
    SensitiveSettingInput({
      sensitiveId: 'cloudPlannerApiKey',
      activeSensitiveId: this.activeSensitiveInputId,
      label: 'Planner API Key',
      value: this.cloudPlannerApiKey,
      defaultValue: DEFAULT_ENDPOINT_CONFIG.cloudPlannerApiKey,
      placeholder: 'Planner 服务密钥',
      onActiveSensitiveChange: (value: string) => { this.setActiveSensitiveInput(value); },
      onValueChange: (value: string) => { this.cloudPlannerApiKey = value; }
    })
    SettingsActionRow({ contentBuilder: () => { this.CloudPlannerActionRow() } })
    SettingsOutputPanel({ title: 'Planner 测试结果', content: this.cloudOutput, aiGenerated: true })
  }

  @Builder CloudDeciderGroup() {
    SettingInput({
      label: 'Decider 服务',
      value: hiddenDefaultSettingEditorValue(this.cloudDeciderBaseUrl, DEFAULT_ENDPOINT_CONFIG.cloudDeciderBaseUrl),
      placeholder: hiddenDefaultSettingPlaceholder(this.cloudDeciderBaseUrl,
        DEFAULT_ENDPOINT_CONFIG.cloudDeciderBaseUrl, '输入 Decider 服务 URL'),
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.cloudDeciderBaseUrl = value; }
    })
    SensitiveSettingInput({
      sensitiveId: 'cloudDeciderApiKey',
      activeSensitiveId: this.activeSensitiveInputId,
      label: 'Decider API Key',
      value: this.cloudDeciderApiKey,
      defaultValue: DEFAULT_ENDPOINT_CONFIG.cloudDeciderApiKey,
      placeholder: 'Decider 服务密钥',
      onActiveSensitiveChange: (value: string) => { this.setActiveSensitiveInput(value); },
      onValueChange: (value: string) => { this.cloudDeciderApiKey = value; }
    })
    SettingInput({
      label: 'Decider Model',
      value: this.cloudDeciderModel,
      placeholder: '留空则不传 model',
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.cloudDeciderModel = value; }
    })
  }

  @Builder CloudPlannerActionRow() {
    SettingsActionButton({
      label: '测试 Planner',
      kind: SettingsActionKind.Success,
      onActionClick: async () => {
        this.closeSensitiveInputs();
        await this.onTestCloudPlanner();
      }
    })
  }

  @Builder VoiceTtsServiceGroup() {
    SettingInput({
      label: '语音合成服务',
      value: hiddenDefaultSettingEditorValue(this.voiceTtsBaseUrl, DEFAULT_ENDPOINT_CONFIG.voiceTtsBaseUrl),
      placeholder: hiddenDefaultSettingPlaceholder(this.voiceTtsBaseUrl,
        DEFAULT_ENDPOINT_CONFIG.voiceTtsBaseUrl, '输入语音合成服务 URL'),
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.voiceTtsBaseUrl = value; }
    })
    SensitiveSettingInput({
      sensitiveId: 'voiceTtsApiKey',
      activeSensitiveId: this.activeSensitiveInputId,
      label: '语音合成 API Key',
      value: this.voiceTtsApiKey,
      defaultValue: DEFAULT_ENDPOINT_CONFIG.voiceTtsApiKey,
      placeholder: 'MiMO TTS 服务密钥，格式 tp-xxxxx',
      onActiveSensitiveChange: (value: string) => { this.setActiveSensitiveInput(value); },
      onValueChange: (value: string) => { this.voiceTtsApiKey = value; }
    })
    SettingInput({
      label: '语音合成模型',
      value: this.voiceTtsModel,
      placeholder: DEFAULT_ENDPOINT_CONFIG.voiceTtsModel,
      onInputFocus: () => { this.closeSensitiveInputs(); },
      onValueChange: (value: string) => { this.voiceTtsModel = value; }
    })
    this.VoiceTtsPresetSettings()
  }

  @Builder ContextCompressionGroup() {
    this.SettingsTextInput('上下文压缩阈值(%)', this.chatContextCompressionThresholdPercent, '默认 85，范围 50-95',
      (value: string) => { this.chatContextCompressionThresholdPercent = value; },
      () => {
        this.chatContextCompressionThresholdPercent =
          String(normalizeChatContextCompressionThresholdPercent(this.chatContextCompressionThresholdPercent));
      })
    this.SettingsTextInput('压缩保留轮数', this.chatContextRecentRounds, '默认 8，范围 2-20',
      (value: string) => { this.chatContextRecentRounds = value; },
      () => {
        this.chatContextRecentRounds = String(normalizeChatContextRecentRounds(this.chatContextRecentRounds));
      })
  }

  @Builder StorageAboutSection() {
    Column() {
      this.SectionTitle(SettingsSectionId.StorageAbout)
      SettingsGroupCard({
        title: '关于',
        subtitle: '当前应用与设置说明',
        onHeaderClick: () => { this.closeSensitiveInputs(); },
        contentBuilder: () => { this.AboutSettingsGroup() }
      })
    }
    .width(SETTINGS_PAGE_HORIZONTAL_PADDING)
    .margin({ top: 16, bottom: 110 })
  }

  @Builder AboutSettingsGroup() {
    Text('懂你 Life')
      .fontSize(13)
      .fontColor(AppTheme.text(SETTINGS_SECONDARY_TEXT_COLOR))
      .width('100%')
      .textAlign(TextAlign.Center)
      .margin({ top: 6, bottom: 4 })
  }

  @Builder SettingsMainHeader() {
    AppHeader({ title: '我的' })
  }

  @Builder SettingsMainContent() {
    Scroll(this.pageScroller) {
      this.SettingsSectionList()
    }
    .width('100%')
    .height('100%')
    .clip(false)
  }

  @Builder SettingsDetailContent() {
    Scroll(this.detailScroller) {
      Column() {
        this.SelectedSectionContent()
      }
      .width('100%')
      .constraintSize({ minHeight: '100%' })
      .justifyContent(FlexAlign.Start)
      .padding({ top: APP_HEADER_CONTENT_GAP })
    }
    .width('100%')
    .height('100%')
    .clip(false)
    .onAppear((): void => { this.scheduleDetailScroll(); })
  }

  build() {
    if (isSettingsSectionSelected(this.selectedSectionId)) {
      FrostedPage({
        pageBackgroundColor: this.isCollectionSection() ? '#F2F2F7' : SETTINGS_PAGE_BACKGROUND_COLOR,
        scrollers: [this.detailScroller],
        headerBuilder: (): void => { this.SettingsDetailHeader(); },
        contentBuilder: (): void => { this.SettingsDetailContent(); }
      })
    } else {
      FrostedPage({
        pageBackgroundColor: SETTINGS_PAGE_BACKGROUND_COLOR,
        scrollers: [this.pageScroller],
        headerBuilder: (): void => { this.SettingsMainHeader(); },
        contentBuilder: (): void => { this.SettingsMainContent(); }
      })
    }
  }
}
