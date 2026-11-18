import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AppTheme } from '../../utils/AppTheme';
import { AppHeader } from '../../components/AppHeader';
import { FrostedPage } from '../../components/FrostedPage';
import { GalleryPreviewImage } from '../../components/GalleryPreviewImage';
import { AiLoginGuard } from '../../components/AiLoginGuard';
import { AiGeneratedBadge } from '../../components/AiGeneratedBadge';
import { applyPageStatusBar } from '../../utils/PageStatusBar';
import { showToastSafely } from '../../utils/PromptSafe';
import { AppLogger } from '../../utils/AppLogger';
import { CloudModelClient } from '../../utils/CloudModelClient';
import { configuredEndpointSecretOrDefault } from '../../config/DefaultEndpointConfig';
import { GalleryAnalyzer } from '../../utils/gallery/GalleryAnalyzer';
import { GalleryImageStore } from '../../utils/gallery/GalleryImageStore';
import { GalleryStorage } from '../../utils/gallery/GalleryStorage';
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
import { GalleryAnalysisResult, GalleryAnalyzerConfig, GalleryProgress } from '../../utils/gallery/GalleryTypes';
import {
  SHARE_MEMORY_SAVE_REQUEST_KEY,
  ShareImageBridge
} from '../../utils/ShareImageBridge';

const PAGE_BACKGROUND_COLOR: string = '#F7FAFE';

// 截图分享结果页：接收系统分享的图片，复用图库分析器（OCR + 云端视觉模型），
// 展示摘要与关键信息；用户确认后才触发个人记忆同步（分析结果本身按图库缓存落盘，
// 是否进入长期 Memory 由“保存为记忆”按钮决定）。
@Entry
@Component
struct ShareResultPage {
  private pageScroller: Scroller = new Scroller();
  private cloudClient: CloudModelClient = new CloudModelClient();
  private filesDir: string = '';
  private uris: string[] = [];
  private token: string = '';
  private dismissed: boolean = false;

  @State analyzing: boolean = true;
  @State progressText: string = '正在分析…';
  @State results: GalleryAnalysisResult[] = [];
  @State errorText: string = '';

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

  onPageShow(): void {
    applyPageStatusBar(this.getUIContext(), PAGE_BACKGROUND_COLOR);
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

  private async runAnalysis(): Promise<void> {
    this.analyzing = true;
    this.errorText = '';
    this.results = [];
    try {
      let analyzer = new GalleryAnalyzer(this.filesDir, this.cloudClient);
      let finalResults = await analyzer.analyzeUris(this.uris, this.buildAnalyzerConfig(),
        (next: GalleryProgress) => {
          this.progressText = next.current.length > 0 ? next.current :
            ('分析中 ' + next.processed.toString() + '/' + next.selected.toString());
        });
      this.results = finalResults.filter((item: GalleryAnalysisResult): boolean => item.error.length === 0);
      let failed = finalResults.length - this.results.length;
      if (this.results.length === 0) {
        this.errorText = failed > 0 ? '图片分析失败，请检查云端模型配置后重试' : '没有可展示的分析结果';
      }
      this.analyzing = false;
      // 用户在分析期间离开：按“仅本次查看”清理刚落盘的结果。
      if (this.dismissed) { this.discardResults(); }
    } catch (e) {
      AppLogger.errorCause('Share', 'Share image analysis failed', e as Error);
      this.errorText = '分析失败：' + (e as Error).message;
      this.analyzing = false;
    }
  }

  private discardResults(): void {
    for (let i = 0; i < this.results.length; i++) {
      try { GalleryStorage.deleteResult(this.filesDir, this.results[i]); } catch (e) {
        AppLogger.warnCause('Share', 'Discard share result failed', e as Error);
      }
    }
    this.results = [];
  }

  private close(): void {
    if (this.dismissed) { return; }
    this.dismissed = true;
    // “仅本次查看”：分析器已把结果按图库缓存落盘，这里删除结果与缩略图，
    // 保证不保存的内容不会在后续同步中进入长期记忆。
    if (!this.analyzing) { this.discardResults(); }
    ShareImageBridge.clearRequest();
    router.back();
  }

  private saveToMemory(): void {
    if (this.dismissed) { return; }
    this.dismissed = true;
    // Index 页监听该请求，触发一次采集同步（GalleryMemorySync 将分析结果导出进个人记忆）。
    AppStorage.setOrCreate(SHARE_MEMORY_SAVE_REQUEST_KEY, this.token.length > 0 ? this.token : String(Date.now()));
    ShareImageBridge.clearRequest();
    showToastSafely('已提交，正在写入个人记忆', 1800);
    router.back();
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

  @Builder ResultCard(item: GalleryAnalysisResult) {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        GalleryPreviewImage({
          source: GalleryImageStore.previewUri(item),
          imageId: item.id,
          fit: ImageFit.Cover
        })
          .width(76)
          .height(76)
          .borderRadius(12)
        Column({ space: 4 }) {
          Text(item.title.length > 0 ? item.title : '截图')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppTheme.text('#11182F'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row({ space: 6 }) {
            Text(item.category)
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

      if (item.summary.length > 0) {
        Text(item.summary)
          .fontSize(14)
          .lineHeight(22)
          .fontColor(AppTheme.text('#3D4351'))
          .width('100%')
      }
      ForEach(item.details, (detail: string) => {
        Text('· ' + detail)
          .fontSize(13)
          .lineHeight(20)
          .fontColor(AppTheme.text('#7B8290'))
          .width('100%')
      }, (detail: string, index: number) => item.id + '-' + index.toString())
    }
    .alignItems(HorizontalAlign.Start)
    .width('92%')
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(18)
    .margin({ top: 12 })
  }

  @Builder ActionBar() {
    Row({ space: 12 }) {
      Button('仅本次查看')
        .fontSize(15)
        .fontColor(AppTheme.text('#3D4351'))
        .backgroundColor(AppTheme.background('#E9EDF5'))
        .borderRadius(22)
        .height(44)
        .layoutWeight(1)
        .onClick(() => { this.close(); })
      Button('保存为记忆')
        .fontSize(15)
        .fontColor(Color.White)
        .backgroundColor('#4F68FF')
        .borderRadius(22)
        .height(44)
        .layoutWeight(1)
        .onClick(() => { this.saveToMemory(); })
    }
    .width('92%')
    .padding({ top: 16, bottom: 24 })
  }

  @Builder ContentBuilder() {
    Column() {
      if (this.analyzing) {
        this.AnalyzingView()
      } else if (this.results.length === 0) {
        this.ErrorView()
      } else {
        Text('以下是识别结果，确认后可保存为个人记忆。')
          .fontSize(13)
          .fontColor(AppTheme.text('#7B8290'))
          .width('92%')
          .margin({ top: 8 })
        ForEach(this.results, (item: GalleryAnalysisResult) => {
          this.ResultCard(item)
        }, (item: GalleryAnalysisResult) => item.id)
        this.ActionBar()
      }
    }
    .width('100%')
  }

  build() {
    Stack() {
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
