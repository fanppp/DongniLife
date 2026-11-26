import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { AppTheme } from '../../utils/AppTheme';
import { AppHeader } from '../../components/AppHeader';
import { FrostedPage } from '../../components/FrostedPage';
import { DuplicateRecordHost } from '../../components/DuplicateRecordHost';
import { RunCancellationToken } from '../../agent-core/runtime/CancellationToken';
import { HarmonyIntelligenceRuntime } from '../../intelligence/HarmonyIntelligenceRuntime';
import { HealthMealService } from '../../services/health/HealthMealService';
import { RecordSaveCancelledError } from '../../domain/records/RecordSaveCancelledError';
import { ExpressRecordService } from '../../services/records/ExpressRecordService';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { personalIntelligenceSession } from '../../intelligence/IntelligenceSession';
import { recordOwnerKey } from '../../domain/records/RecordOwnerKey';
import { GalleryPreviewImage } from '../../components/GalleryPreviewImage';
import { AiLoginGuard } from '../../components/AiLoginGuard';
import { AiGeneratedBadge } from '../../components/AiGeneratedBadge';
import { applyPageStatusBar } from '../../utils/PageStatusBar';
import { showToastSafely } from '../../utils/PromptSafe';
import { AppLogger } from '../../utils/AppLogger';
import { publishAgentRouteIntent } from '../../services/agent/AgentRouteIntent';
import { CloudModelClient, CloudModelConfig } from '../../utils/CloudModelClient';
import { configuredEndpointSecretOrDefault } from '../../config/DefaultEndpointConfig';
import { GalleryAnalyzer } from '../../utils/gallery/GalleryAnalyzer';
import { GalleryImageStore } from '../../utils/gallery/GalleryImageStore';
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
  registerGallerySettingsDefaults
} from '../../utils/gallery/GallerySettingsDefaults';
import { GalleryAnalysisResult, GalleryAnalyzerConfig, GalleryPhotoInput,
  GalleryProgress } from '../../utils/gallery/GalleryTypes';
import {
  SHARE_MEMORY_SAVE_REQUEST_KEY,
  ShareImageBridge
} from '../../utils/ShareImageBridge';
import {
  ShareInsight,
  ShareInsightService,
  createEmptyShareInsight,
  fallbackShareInsight
} from '../../utils/ShareInsightService';
import { ShareMemoryWriter } from '../../utils/ShareMemoryWriter';
import { ShareIntentProposal, ShareIntentRouter } from '../../utils/ShareIntentRouter';
import { MainCompositionRoot } from '../../composition/MainCompositionRoot';

const PAGE_BACKGROUND_COLOR: string = '#F7FAFE';

interface ShareResultItem {
  result: GalleryAnalysisResult;
  insight: ShareInsight;
  proposals: ShareIntentProposal[];
  savedAs: string;
}

// 截图分享结果页（PRD 8.5）：接收系统分享的图片，复用图库分析器（OCR + 云端视觉模型）
// 得到摘要/分类/细节，再用云端模型提取结构化信息、领域关联、敏感标记、下一步建议和待办信号。
// 保存分档：仅本次查看（删除落盘结果）/ 保存为事实 / 创建待办，写入 daily-log 后触发采集同步。
@Entry
@Component
struct ShareResultPage {
  private pageScroller: Scroller = new Scroller();
  private cloudClient: CloudModelClient = MainCompositionRoot.createGalleryCloudClient();
  private filesDir: string = '';
  private uris: string[] = [];
  private token: string = '';
  private requestRaw: string = '';
  private dismissed: boolean = false;
  private analyzer: GalleryAnalyzer | null = null;

  @State analyzing: boolean = true;
  @State progressText: string = '正在分析…';
  @State items: ShareResultItem[] = [];
  @State errorText: string = '';
  @State sensitiveConfirmed: boolean = false;
  // 意图卡状态：一律按 proposal.uid 增删（稳定键，不依赖可变 index）
  @State executedUids: string[] = [];
  @State dismissedUids: string[] = [];
  @State executingUid: string = '';

  @StorageLink('galleryApiBaseUrl') galleryApiBaseUrl: string = DEFAULT_GALLERY_API_BASE_URL;
  @StorageLink('galleryApiKey') galleryApiKey: string = DEFAULT_GALLERY_API_KEY;
  @StorageLink('galleryModel') galleryModel: string = DEFAULT_GALLERY_MODEL;
  @StorageLink('gallerySkipOcr') gallerySkipOcr: string = DEFAULT_GALLERY_SKIP_OCR;
  @StorageLink('galleryOcrConcurrency') galleryOcrConcurrency: string = DEFAULT_GALLERY_OCR_CONCURRENCY;
  @StorageLink('galleryModelConcurrency') galleryModelConcurrency: string = DEFAULT_GALLERY_MODEL_CONCURRENCY;
  @StorageLink('galleryEmbeddingConcurrency') galleryEmbeddingConcurrency: string = DEFAULT_GALLERY_EMBEDDING_CONCURRENCY;
  @StorageLink('galleryParallelFieldRequests') galleryParallelFieldRequests: string = DEFAULT_GALLERY_PARALLEL_FIELD_REQUESTS;
  @StorageLink('galleryEmbeddingMode') galleryEmbeddingMode: string = DEFAULT_GALLERY_EMBEDDING_MODE;
  @StorageLink('galleryEmbeddingBaseUrl') galleryEmbeddingBaseUrl: string = DEFAULT_GALLERY_EMBEDDING_BASE_URL;
  @StorageLink('galleryEmbeddingApiKey') galleryEmbeddingApiKey: string = DEFAULT_GALLERY_EMBEDDING_API_KEY;
  @StorageLink('galleryEmbeddingModel') galleryEmbeddingModel: string = DEFAULT_GALLERY_EMBEDDING_MODEL;
  @StorageLink('galleryImageScale') galleryImageScale: string = DEFAULT_GALLERY_IMAGE_SCALE;
  @StorageLink('galleryAmapWebKey') galleryAmapWebKey: string = DEFAULT_GALLERY_AMAP_WEB_KEY;
  @StorageLink('cloudPlannerBaseUrl') cloudPlannerBaseUrl: string = '';
  @StorageLink('cloudPlannerModel') cloudPlannerModel: string = '';
  @StorageLink('cloudPlannerApiKey') cloudPlannerApiKey: string = '';
  @StorageLink('cloudApiKey') cloudApiKey: string = '';

  onPageShow(): void {
    applyPageStatusBar(this.getUIContext(), PAGE_BACKGROUND_COLOR);
  }

  private readonly recordCancellation: RunCancellationToken = new RunCancellationToken();
  @State private savingRecords: boolean = false;
  aboutToDisappear(): void {
    this.recordCancellation.cancel();
    this.dismissWithoutSaving();
  }

  // 系统返回键等同于“仅本次查看”。
  onBackPress(): boolean {
    this.close();
    return true;
  }

  aboutToAppear(): void {
    registerGallerySettingsDefaults();
    let ctx = getContext(this) as common.UIAbilityContext;
    this.filesDir = ctx.filesDir;
    this.readParams();
    if (this.uris.length === 0) {
      this.errorText = '没有收到图片';
      this.analyzing = false;
      return;
    }
    if (!AiLoginGuard.ensure(this.getUIContext())) {
      this.errorText = '需要登录后才能分析图片';
      this.analyzing = false;
      return;
    }
    this.runAnalysis();
  }

  private readParams(): void {
    let params = router.getParams() as Record<string, Object>;
    if (!params) { return; }
    let rawUris = params['uris'];
    if (Array.isArray(rawUris)) {
      let items = rawUris as Object[];
      for (let i = 0; i < items.length; i++) {
        if (typeof items[i] === 'string') { this.uris.push(items[i] as string); }
      }
    }
    this.token = typeof params['token'] === 'string' ? params['token'] as string : '';
    this.requestRaw = typeof params['requestRaw'] === 'string' ? params['requestRaw'] as string : '';
  }

  private buildAnalyzerConfig(): GalleryAnalyzerConfig {
    let scale = parseFloat(this.galleryImageScale);
    if (isNaN(scale) || scale <= 0) { scale = parseFloat(DEFAULT_GALLERY_IMAGE_SCALE); }
    let ocrConcurrency = parseInt(this.galleryOcrConcurrency);
    if (isNaN(ocrConcurrency) || ocrConcurrency < 1) { ocrConcurrency = parseInt(DEFAULT_GALLERY_OCR_CONCURRENCY); }
    let modelConcurrency = parseInt(this.galleryModelConcurrency);
    if (isNaN(modelConcurrency) || modelConcurrency < 1) { modelConcurrency = parseInt(DEFAULT_GALLERY_MODEL_CONCURRENCY); }
    let embeddingConcurrency = parseInt(this.galleryEmbeddingConcurrency);
    if (isNaN(embeddingConcurrency) || embeddingConcurrency < 1) {
      embeddingConcurrency = parseInt(DEFAULT_GALLERY_EMBEDDING_CONCURRENCY);
    }
    return {
      apiBaseUrl: this.galleryApiBaseUrl.trim().length > 0 ? this.galleryApiBaseUrl.trim() : DEFAULT_GALLERY_API_BASE_URL,
      apiKey: configuredEndpointSecretOrDefault(this.galleryApiKey, DEFAULT_GALLERY_API_KEY),
      model: this.galleryModel.trim().length > 0 ? this.galleryModel.trim() : DEFAULT_GALLERY_MODEL,
      amapWebKey: configuredEndpointSecretOrDefault(this.galleryAmapWebKey, DEFAULT_GALLERY_AMAP_WEB_KEY),
      skipOcr: this.gallerySkipOcr === 'true',
      useOcrKeywordFilter: false,
      ocrConcurrency: ocrConcurrency,
      modelConcurrency: modelConcurrency,
      embeddingConcurrency: embeddingConcurrency,
      parallelFieldRequests: this.galleryParallelFieldRequests === 'true',
      embeddingMode: this.galleryEmbeddingMode === 'remote' ? 'remote' : 'huawei_local',
      embeddingBaseUrl: this.galleryEmbeddingBaseUrl.trim().length > 0 ? this.galleryEmbeddingBaseUrl.trim() : DEFAULT_GALLERY_EMBEDDING_BASE_URL,
      embeddingApiKey: configuredEndpointSecretOrDefault(this.galleryEmbeddingApiKey,
        DEFAULT_GALLERY_EMBEDDING_API_KEY),
      embeddingModel: this.galleryEmbeddingModel.trim().length > 0 ? this.galleryEmbeddingModel.trim() : DEFAULT_GALLERY_EMBEDDING_MODEL,
      imageScale: scale
    };
  }

  private insightModelConfig(): CloudModelConfig {
    let baseUrl = this.cloudPlannerBaseUrl.trim().length > 0 ? this.cloudPlannerBaseUrl.trim() :
      this.galleryApiBaseUrl.trim();
    let plannerKey = this.cloudPlannerApiKey.trim().length > 0 ? this.cloudPlannerApiKey.trim() : this.cloudApiKey.trim();
    if (plannerKey.length === 0) {
      plannerKey = configuredEndpointSecretOrDefault(this.galleryApiKey, DEFAULT_GALLERY_API_KEY);
    }
    let config: CloudModelConfig = {
      plannerBaseUrl: baseUrl,
      plannerModel: this.cloudPlannerModel.trim().length > 0 ? this.cloudPlannerModel.trim() : this.galleryModel.trim(),
      plannerApiKey: plannerKey,
      deciderBaseUrl: baseUrl,
      deciderModel: '',
      apiKey: plannerKey
    };
    return config;
  }

  private async runAnalysis(): Promise<void> {
    this.analyzing = true;
    this.errorText = '';
    this.items = [];
    let visibleResults: GalleryAnalysisResult[] = [];
    try {
      let analyzer = new GalleryAnalyzer(this.filesDir, this.cloudClient);
      this.analyzer = analyzer;
      this.progressText = '正在识别图片内容…';
      let inputs: GalleryPhotoInput[] = this.uris.map((uri: string): GalleryPhotoInput =>
        ({ uri: uri, id: 'share_' + util.generateRandomUUID(true) }));
      await analyzer.analyzeInputs(inputs, this.buildAnalyzerConfig(),
        (next: GalleryProgress) => {
          if (this.dismissed) return;
          this.progressText = next.current.length > 0 ? next.current :
            ('分析中 ' + next.processed.toString() + '/' + next.selected.toString());
        }, (result: GalleryAnalysisResult): void => { visibleResults.push(result); },
        { shouldPause: (): boolean => this.dismissed, persistResults: false });
      if (this.dismissed) return;
      let valid = visibleResults.filter((item: GalleryAnalysisResult): boolean => item.error.length === 0);
      let failed = visibleResults.length - valid.length;
      if (valid.length === 0) {
        this.errorText = failed > 0 ? '图片分析失败，请检查云端模型配置后重试' : '没有可展示的分析结果';
        this.analyzing = false;
        return;
      }
      // PRD 8.5 步骤 3-5：结构化信息、领域关联、敏感标记、下一步建议、待办信号。
      this.progressText = '正在理解内容…';
      let insightConfig = this.insightModelConfig();
      let collected: ShareResultItem[] = [];
      for (let i = 0; i < valid.length; i++) {
        if (this.dismissed) return;
        let insight: ShareInsight = createEmptyShareInsight();
        if (insightConfig.plannerBaseUrl.length > 0) {
          insight = await ShareInsightService.analyze(valid[i], insightConfig, this.cloudClient);
          if (this.dismissed) return;
        } else {
          insight = fallbackShareInsight(valid[i]);
        }
        collected.push({
          result: valid[i],
          insight: insight,
          proposals: ShareIntentRouter.buildProposals(valid[i], insight),
          savedAs: ''
        });
      }
      this.items = collected;
      this.executedUids = [];
      this.dismissedUids = [];
      this.analyzing = false;
    } catch (e) {
      if (this.dismissed) return;
      AppLogger.errorCause('Share', 'Share image analysis failed', e as Error);
      this.errorText = '分析失败：' + (e as Error).message;
      this.analyzing = false;
    } finally {
      this.analyzer = null;
      if (this.dismissed) this.discardResults();
    }
  }

  private hasSensitiveUnconfirmed(): boolean {
    return !this.sensitiveConfirmed &&
      this.items.some((item: ShareResultItem): boolean => item.insight.sensitive);
  }

  private discardResults(): void {
    this.items = [];
  }

  private close(): void {
    if (this.dismissed) { return; }
    this.dismissWithoutSaving();
    router.back();
  }

  private dismissWithoutSaving(): void {
    this.recordCancellation.cancel();
    if (this.dismissed) return;
    this.dismissed = true;
    if (this.analyzer !== null) this.analyzer.cancelLocationRequests();
    this.cloudClient.cancelActiveRequests();
    if (!this.analyzing) { this.discardResults(); }
    ShareImageBridge.clearRequestIfMatches(this.requestRaw);
  }

  private saveAll(asTodo: boolean): void {
    if (this.dismissed) { return; }
    if (this.hasSensitiveUnconfirmed()) {
      this.showSensitiveConfirm(asTodo);
      return;
    }
    this.doSave(asTodo);
  }

  private showSensitiveConfirm(asTodo: boolean): void {
    this.getUIContext().showAlertDialog({
      title: '包含敏感内容',
      message: '识别到截图可能包含个人敏感资料（证件、住址、病历等）。确认要写入个人记忆吗？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '确认保存',
        fontColor: '#E5484D',
        action: () => {
          this.sensitiveConfirmed = true;
          this.doSave(asTodo);
        }
      }
    });
  }

  private async doSave(asTodo: boolean): Promise<void> {
    if (this.savingRecords) return;
    this.savingRecords = true;
    let savedCount = 0;
    try {
      const allowLegacyWrite = await this.prepareRecordServices();
      for (let i = 0; i < this.items.length; i++) {
        await ShareMemoryWriter.saveChecked(this.filesDir, this.items[i].result, this.items[i].insight, asTodo, this.recordCancellation, allowLegacyWrite);
        savedCount += 1;
      }
    } catch (e) {
      this.savingRecords = false;
      if (e instanceof RecordSaveCancelledError) { showToastSafely(e.message, 1800); return; }
      AppLogger.errorCause('Share', 'Save share memory failed', e as Error);
      showToastSafely('保存失败：' + (e as Error).message, 2500);
      this.dismissed = false;
      return;
    }
    this.dismissed = true;
    this.savingRecords = false;
    // 通知 Index 触发采集同步：daily-log 新条目由索引管线提取事实/待办并更新推荐。
    AppStorage.setOrCreate(SHARE_MEMORY_SAVE_REQUEST_KEY, this.token.length > 0 ? this.token : String(Date.now()));
    ShareImageBridge.clearRequestIfMatches(this.requestRaw);
    showToastSafely(asTodo ? '已创建待办，正在同步个人记忆' : '已保存 ' + savedCount.toString() + ' 条记录，正在同步个人记忆', 2000);
    router.back();
  }

  private agentPlaceholder(domain: string): void {
    publishAgentRouteIntent(domain);
    showToastSafely('已转到 ' + domain + ' Agent', 1500);
    router.back();
  }

  // —— 意图卡（IntentRoutingDesign §3.4）：用户点「确认」才执行，防重复只认 uid ——

  private isProposalHandled(proposal: ShareIntentProposal): boolean {
    return this.dismissedUids.indexOf(proposal.uid) >= 0;
  }

  private isProposalExecuted(proposal: ShareIntentProposal): boolean {
    return this.executedUids.indexOf(proposal.uid) >= 0;
  }

  private confirmIntent(proposal: ShareIntentProposal): void {
    if (this.isProposalExecuted(proposal) || this.executingUid.length > 0) { return; }
    if (this.hasSensitiveUnconfirmed()) {
      this.showSensitiveIntentConfirm(proposal);
      return;
    }
    this.runIntent(proposal);
  }

  private showSensitiveIntentConfirm(proposal: ShareIntentProposal): void {
    this.getUIContext().showAlertDialog({
      title: '包含敏感内容',
      message: '识别到截图可能包含个人敏感资料（证件、住址、病历等）。确认执行「' + proposal.title + '」吗？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '确认执行',
        fontColor: '#E5484D',
        action: () => {
          this.sensitiveConfirmed = true;
          this.runIntent(proposal);
        }
      }
    });
  }

  private async runIntent(proposal: ShareIntentProposal): Promise<void> {
    this.executingUid = proposal.uid;
    try {
      const allowLegacyWrite = await this.prepareRecordServices();
      if (proposal.intentType === 'trip' && !allowLegacyWrite) throw new Error('本机旧行程归属于另一个账号，未写入公共行程目录。');
      let message = await ShareIntentRouter.execute(this.filesDir, proposal, this.recordCancellation);
      this.executedUids = this.executedUids.concat(proposal.uid);
      showToastSafely(message, 2000);
    } catch (e) {
      if (e instanceof RecordSaveCancelledError) { showToastSafely(e.message, 1800); this.executingUid = ''; return; }
      AppLogger.errorCause('Share', 'Execute share intent failed', e as Error);
      showToastSafely('执行失败：' + (e as Error).message, 2500);
    }
    this.executingUid = '';
  }
  private async prepareRecordServices(): Promise<boolean> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await HarmonyIntelligenceRuntime.open(context);
    const allowLegacy = HarmonyIntelligenceRuntime.mayImportLocalData(context);
    if (allowLegacy) {
      HealthMealService.authorizeLegacyMigration(this.filesDir);
      ExpressRecordService.importLegacy(this.filesDir, new DataManagerStorage(), recordOwnerKey(personalIntelligenceSession.require()));
    }
    return allowLegacy;
  }

  private dismissIntent(proposal: ShareIntentProposal): void {
    if (this.isProposalExecuted(proposal) || this.isProposalHandled(proposal)) { return; }
    this.dismissedUids = this.dismissedUids.concat(proposal.uid);
  }

  @Builder HeaderBuilder() {
    AppHeader({ title: '截图分析', showBackButton: true,
      onBackClick: (): void => { this.close(); } })
  }

  @Builder AnalyzingView() {
    Column({ space: 14 }) {
      LoadingProgress()
        .width(52)
        .height(52)
        .color('#4F68FF')
      Text(this.progressText)
        .fontSize(14)
        .fontColor(AppTheme.text('#7B8290'))
        .textAlign(TextAlign.Center)
        .width('80%')
    }
    .width('100%')
    .padding({ top: 120, bottom: 120 })
    .justifyContent(FlexAlign.Center)
  }

  @Builder ErrorView() {
    Column({ space: 16 }) {
      Text(this.errorText)
        .fontSize(14)
        .fontColor(AppTheme.text('#7B8290'))
        .textAlign(TextAlign.Center)
        .width('80%')
      Button('重新分析')
        .fontSize(15)
        .fontColor('#4F68FF')
        .backgroundColor('#EAF1FF')
        .borderRadius(20)
        .height(40)
        .onClick(() => {
          if (this.errorText === '需要登录后才能分析图片') {
            this.close();
            return;
          }
          this.runAnalysis();
        })
    }
    .width('100%')
    .padding({ top: 120, bottom: 120 })
    .justifyContent(FlexAlign.Center)
  }

  @Builder DomainChips(item: ShareResultItem) {
    Row({ space: 6 }) {
      ForEach(item.insight.domains, (domain: string) => {
        Text(domain)
          .fontSize(11)
          .fontColor(domain === '健康' ? '#0F9D58' : domain === '旅游' ? '#B26A00' : '#4F68FF')
          .backgroundColor(domain === '健康' ? '#EAF8F3' : domain === '旅游' ? '#FFF1E7' : '#EAF1FF')
          .borderRadius(8)
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
          .onClick(() => { this.agentPlaceholder(domain); })
      }, (domain: string, index: number) => item.result.id + '-d' + index.toString())
      if (item.insight.sensitive) {
        Text('敏感')
          .fontSize(11)
          .fontColor('#E5484D')
          .backgroundColor('#FDECEC')
          .borderRadius(8)
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
      }
    }
  }

  @Builder StructuredRows(item: ShareResultItem) {
    Column({ space: 3 }) {
      if (item.insight.structured.time.length > 0) {
        this.StructuredRow('时间', item.insight.structured.time)
      }
      if (item.insight.structured.place.length > 0) {
        this.StructuredRow('地点', item.insight.structured.place)
      }
      if (item.insight.structured.persons.length > 0) {
        this.StructuredRow('人物', item.insight.structured.persons)
      }
      if (item.insight.structured.amount.length > 0) {
        this.StructuredRow('金额', item.insight.structured.amount)
      }
      if (item.insight.structured.order.length > 0) {
        this.StructuredRow('订单', item.insight.structured.order)
      }
      if (item.insight.structured.travel.length > 0) {
        this.StructuredRow('行程', item.insight.structured.travel)
      }
    }
    .width('100%')
  }

  @Builder StructuredRow(label: string, value: string) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(12)
        .fontColor(AppTheme.text('#A2A8B5'))
        .width(34)
      Text(value)
        .fontSize(12)
        .fontColor(AppTheme.text('#3D4351'))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder NextStepCard(item: ShareResultItem) {
    if (item.insight.nextSteps.length > 0) {
      Column({ space: 4 }) {
        Text('下一步建议')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.text('#7B8290'))
          .width('100%')
        ForEach(item.insight.nextSteps, (step: string) => {
          Text('· ' + step)
            .fontSize(13)
            .lineHeight(20)
            .fontColor(AppTheme.text('#3D4351'))
            .width('100%')
        }, (step: string, index: number) => item.result.id + '-s' + index.toString())
      }
      .width('100%')
      .padding(10)
      .backgroundColor('#F5F8FF')
      .borderRadius(12)
    }
  }

  @Builder IntentCards(item: ShareResultItem) {
    if (item.proposals.length > 0) {
      Column({ space: 8 }) {
        ForEach(item.proposals, (proposal: ShareIntentProposal) => {
          if (!this.isProposalHandled(proposal)) {
            Column({ space: 8 }) {
              Row({ space: 6 }) {
                Text(proposal.title)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#4F68FF')
                  .backgroundColor('#EAF1FF')
                  .borderRadius(8)
                  .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                Text('识别到的意图')
                  .fontSize(11)
                  .fontColor(AppTheme.text('#A2A8B5'))
              }
              .width('100%')
              Text(proposal.summary)
                .fontSize(13)
                .lineHeight(20)
                .fontColor(AppTheme.text('#3D4351'))
                .width('100%')
              if (this.isProposalExecuted(proposal)) {
                Text('已添加 ✓')
                  .fontSize(12)
                  .fontColor('#0F9D58')
                  .width('100%')
              } else {
                Row({ space: 10 }) {
                  Button('忽略')
                    .fontSize(12)
                    .fontColor(AppTheme.text('#7B8290'))
                    .backgroundColor(AppTheme.background('#E9EDF5'))
                    .borderRadius(14)
                    .height(28)
                    .layoutWeight(1)
                    .enabled(this.executingUid.length === 0)
                    .onClick(() => { this.dismissIntent(proposal); })
                  Button(this.executingUid === proposal.uid ? '执行中…' : proposal.actionLabel)
                    .fontSize(12)
                    .fontColor(Color.White)
                    .backgroundColor('#4F68FF')
                    .borderRadius(14)
                    .height(28)
                    .layoutWeight(2)
                    .enabled(this.executingUid.length === 0)
                    .onClick(() => { this.confirmIntent(proposal); })
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding(10)
            .backgroundColor('#F5F8FF')
            .borderRadius(12)
            .alignItems(HorizontalAlign.Start)
          }
        }, (proposal: ShareIntentProposal) => proposal.uid)
      }
      .width('100%')
    }
  }

  @Builder ResultCard(item: ShareResultItem) {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        GalleryPreviewImage({
          source: GalleryImageStore.previewUri(item.result),
          imageId: item.result.id,
          fit: ImageFit.Cover
        })
          .width(76)
          .height(76)
          .borderRadius(12)
        Column({ space: 4 }) {
          Text(item.result.title.length > 0 ? item.result.title : '截图')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppTheme.text('#11182F'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row({ space: 6 }) {
            Text(item.result.category)
              .fontSize(11)
              .fontColor('#4F68FF')
              .backgroundColor('#EAF1FF')
              .borderRadius(8)
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            AiGeneratedBadge()
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (item.result.summary.length > 0) {
        Text(item.result.summary)
          .fontSize(14)
          .lineHeight(22)
          .fontColor(AppTheme.text('#3D4351'))
          .width('100%')
      }
      this.DomainChips(item)
      this.IntentCards(item)
      this.StructuredRows(item)
      ForEach(item.result.details, (detail: string) => {
        Text('· ' + detail)
          .fontSize(13)
          .lineHeight(20)
          .fontColor(AppTheme.text('#7B8290'))
          .width('100%')
      }, (detail: string, index: number) => item.result.id + '-' + index.toString())
      this.NextStepCard(item)
    }
    .alignItems(HorizontalAlign.Start)
    .width('92%')
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(18)
    .margin({ top: 12 })
  }

  private hasTodoSignal(): boolean {
    return this.items.some((item: ShareResultItem): boolean => item.insight.todo !== null);
  }

  @Builder ActionBar() {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Button('仅本次查看')
          .fontSize(15)
          .fontColor(AppTheme.text('#3D4351'))
          .backgroundColor(AppTheme.background('#E9EDF5'))
          .borderRadius(22)
          .height(44)
          .layoutWeight(1)
          .onClick(() => { this.close(); })
        Button('保存为事实')
          .fontSize(15)
          .fontColor(Color.White)
          .backgroundColor('#4F68FF')
          .borderRadius(22)
          .height(44)
          .layoutWeight(1)
          .onClick(() => { this.saveAll(false); })
      }
      .width('92%')
      if (this.hasTodoSignal()) {
        Button('创建待办')
          .fontSize(15)
          .fontColor('#4F68FF')
          .backgroundColor('#EAF1FF')
          .borderRadius(22)
          .height(44)
          .width('92%')
          .onClick(() => { this.saveAll(true); })
      }
    }
    .width('100%')
    .padding({ top: 16, bottom: 24 })
  }

  @Builder ContentBuilder() {
    Scroll(this.pageScroller) {
    Column() {
      if (this.analyzing) {
        this.AnalyzingView()
      } else if (this.items.length === 0) {
        this.ErrorView()
      } else {
        Text('以下是识别结果。保存用途由你决定：仅本次查看不会写入记忆。')
          .fontSize(13)
          .fontColor(AppTheme.text('#7B8290'))
          .width('92%')
          .margin({ top: 8 })
        ForEach(this.items, (item: ShareResultItem) => {
          this.ResultCard(item)
        }, (item: ShareResultItem) => item.result.id)
        this.ActionBar()
      }
    }
    .width('100%')
    .padding({ top: 12, bottom: 32 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Auto)
  }

  build() {
    Stack() {
      DuplicateRecordHost()
      FrostedPage({
        pageBackgroundColor: PAGE_BACKGROUND_COLOR,
        scrollers: [this.pageScroller],
        headerBuilder: (): void => { this.HeaderBuilder(); },
        contentBuilder: (): void => { this.ContentBuilder(); }
      })
    }
    .width('100%')
    .height('100%')
  }
}
