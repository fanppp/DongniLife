# -*- coding: utf-8 -*-
import io, re
p = r"D:\000agent\DongniLife\entry\src\main\ets\pages\gallery\GalleryPage.ets"
t = io.open(p, encoding="utf-8").read()
orig = len(t)

def rep(old, new, must=True):
    global t
    if old not in t:
        if must: raise SystemExit("NOT FOUND: " + old[:80])
        return 0
    n = t.count(old)
    t = t.replace(old, new)
    return n

def cut(start, end, keep_end=False, must=True):
    global t
    i = t.find(start)
    if i < 0:
        if must: raise SystemExit("START NOT FOUND: " + start[:80])
        return
    j = t.find(end, i)
    if j < 0: raise SystemExit("END NOT FOUND: " + end[:80])
    t = t[:i] + (t[j:] if keep_end else t[j+len(end):])

# 1) imports
rep("import { GalleryHdcReader } from '../../utils/gallery/GalleryHdcReader';\n", "")
rep("import { GalleryHdcBatchOptions } from '../../components/GalleryHdcBatchOptions';\n", "")
rep("import { SelfHdcSetupGuard } from '../../utils/selfhdc/SelfHdcSetupGuard';\n", "")

# 2) onPageHide
rep("    if (this.hdcReader !== null) { this.pauseRequested = true; this.hdcReader.pause(); }\n", "")

# 3) state fields
rep("""  @State private hdcSheetOpen: boolean = false;
  @State private hdcStarting: boolean = false;
  @State private hdcBatch: boolean = false;
  @State private hdcStatus: string = '';
  @State private hdcError: string = '';
  private hdcReader: GalleryHdcReader | null = null;
""", "")
rep("  private originalReader: GalleryHdcReader | null = null;\n", "")

# 4) runHdcBatch 整个方法
cut("  private async runHdcBatch(count: number, saved: GalleryScanSession | null = null): Promise<void> {",
    "  private async continueAutoAnalyze(): Promise<void> {", keep_end=True)

# 5) continueAutoAnalyze 的 hdc 分支
rep("""    let saved = GalleryStorage.loadScanSession(this.filesDir);
    if (saved !== null && saved.source === 'hdc') {
      await this.runHdcBatch(saved.requestedCount || 20, saved);
      return;
    }
""", "")

# 6) requestPauseAutoAnalyze 中 hdcReader.pause
rep("    if (this.hdcReader !== null) { this.hdcReader.pause(); }\n", "")

# 7) runScanSession 回调
rep("this.buildAnalyzerConfig(session.source !== 'hdc')", "this.buildAnalyzerConfig(true)")
rep("""      prepareInput: async (input: GalleryPhotoInput): Promise<void> => {
        if (session.source !== 'hdc') { return; }
        let reader = this.hdcReader;
        if (reader === null) { throw new Error('手机 HDC 读取器未连接，请点击继续批量读图'); }
        await reader.prepareImage(input);
        let item = session.items.find((candidate: GalleryScanItem): boolean => candidate.hdcSourcePath === input.hdcSourcePath);
        if (item) { item.id = input.id || item.id; item.uri = input.uri; item.hdcChecksum = input.hdcChecksum; }
        GalleryStorage.saveScanSession(this.filesDir, session);
      },
""", "")
rep("""      onPrepareError: (input: GalleryPhotoInput, error: string): void => {
        this.hdcError = error;
        if (this.hdcReader !== null) { this.hdcReader.note('READ_FAILED error=' + error); }
        this.markScanItem(session, input, false, error, false);
""", """      onPrepareError: (input: GalleryPhotoInput, error: string): void => {
        this.markScanItem(session, input, false, error, false);
""")

# 8) clear cache 中 hdcBatch
rep("    this.hdcBatch = false;\n", "")

# 9) autoActionTitle / hasPausedScan 保留（hasPausedScan 仍被 runScanSession 等用? 检查）
cut("  private autoActionTitle(): string {", "  @Builder PrimaryActionButton() {", keep_end=True)

# 10) runAction 简化
rep("""  private runAction(actionId: number): void {
    if (this.hdcStarting && actionId !== 3) { return; }
    if (actionId === 0) {
      if (this.hasPausedScan()) {
        this.continueAutoAnalyze();
      } else {
        if (!this.analyzing && !this.hdcStarting) { this.hdcSheetOpen = true; }
      }
      return;
    }
    if (actionId === 1) {""", """  private runAction(actionId: number): void {
    if (actionId === 1) {""")

# 11) GalleryActionFields: 删“批量读图”行，简化 enabled
rep("""    CollectionSourceRow({ title: '选择照片', detail: '从相册选择需要理解的图片', icon: $r('app.media.source_gallery'),
      tint: '#AF52DE', onOpen: (): void => { this.runAction(1); } })
      .enabled(!this.analyzing && !this.hdcStarting)
    CollectionFormDivider()
    CollectionSourceRow({ title: this.autoActionTitle(), detail: '通过手机 HDC 读取最近的图片',
      icon: $r('app.media.source_gallery'), onOpen: (): void => { this.runAction(0); } })
      .enabled(!this.analyzing && !this.hdcStarting)
    CollectionFormDivider()
""", """    CollectionSourceRow({ title: '选择照片', detail: '从相册选择需要理解的图片', icon: $r('app.media.source_gallery'),
      tint: '#AF52DE', onOpen: (): void => { this.runAction(1); } })
      .enabled(!this.analyzing)
    CollectionFormDivider()
""")
rep("""      CollectionFormAction({ label: '清空分析结果', destructive: true,
        onAction: (): void => { this.runAction(2); } }).enabled(!this.hdcStarting)""",
    """      CollectionFormAction({ label: '清空分析结果', destructive: true,
        onAction: (): void => { this.runAction(2); } }).enabled(!this.analyzing)""")

# 12) shouldShowProgressStrip
rep("""    return this.analyzing || this.hasPausedScan() || this.scanTotal > 0 ||
      (this.hdcBatch && (this.hdcStatus.length > 0 || this.hdcError.length > 0));""",
    "    return this.analyzing || this.hasPausedScan() || this.scanTotal > 0;")

# 13) progressTitle
rep("    if (!this.analyzing && this.hdcError.length > 0 && this.scanTotal === 0) { return '读取失败'; }\n", "")

# 14) ProgressStrip 中 hdc 显示块
rep("""          this.ScanStatsPanel()
          if (this.hdcBatch && this.hdcStatus.length > 0) {
            Text(this.hdcStatus).fontSize(12).fontColor(AppTheme.text('#667085')).width('100%').margin({ top: 8 })
          }
          if (this.hdcError.length > 0) {
            Text(this.hdcError).fontSize(12).fontColor(AppTheme.text('#B42318')).width('100%').margin({ top: 8 })
          }
          if (!this.analyzing && !this.hdcStarting && this.hdcBatch) {
            Button('重新选择数量')
              .height(32).fontSize(12).fontColor(AppTheme.text('#2F5BEA'))
              .backgroundColor(Color.Transparent).margin({ top: 4 })
              .onClick((): void => { this.hdcSheetOpen = true; })
          }
        }.width('100%')""", """          this.ScanStatsPanel()
        }.width('100%')""")

# 15) loadDetailOriginal：去掉 HDC 原图重读路径
rep("""    if (this.analyzing || this.hdcStarting || this.originalReader !== null) {
      showToastSafely('请等待图库读取和分析结束后查看原图', 1800); return;
    }""", """    if (this.analyzing) {
      showToastSafely('请等待图库分析结束后查看原图', 1800); return;
    }""")
rep("""    let reader: GalleryHdcReader | null = null;
    let temporary = '';
""", """    let temporary = '';
""")
rep("""      let path = GalleryImageStore.localCopy(this.filesDir, item);
      let input: GalleryPhotoInput | undefined = undefined;
      if (galleryHdcMediaPath(item.hdcSourcePath || '') || !GalleryImageStore.exists(path)) {
        if (!await SelfHdcSetupGuard.ensure(this.getUIContext(), this.filesDir, 'gallery-original', false)) { return; }
        if (request !== this.originalRequest || !this.pageActive) { return; }
        let ctx = getContext(this) as common.UIAbilityContext;
        reader = new GalleryHdcReader(ctx,
          (): boolean => request !== this.originalRequest || !this.pageActive,
          (status: string): void => { if (request === this.originalRequest) { this.hdcStatus = status; } },
          (): void => { this.closeResultDetail(); });
        this.originalReader = reader;
        await reader.open('查看图库原图');
        input = GalleryImageStore.sourceInput(item);
        // Re-read and verify the original, rather than trusting a possibly broken legacy full copy.
        await reader.prepareImage(input, true);
        path = input.uri;
        temporary = path;
        if (item.hdcChecksum && item.hdcChecksum !== input.hdcChecksum) {
          throw new Error('原图已发生变化，请重新批量读图分析；当前保留的是此前分析时的缩略图');
        }
      }
      decoded = await GalleryImageStore.decode(path, 2048);
      if (request !== this.originalRequest || !this.pageActive) { return; }
      if (input !== undefined) {
        let latest = GalleryStorage.loadResult(this.filesDir, item.date, item.id) || item;
        let saved = await GalleryImageStore.persist(this.filesDir, input, latest,
          (): boolean => request !== this.originalRequest || !this.pageActive);
        if (request !== this.originalRequest || !this.pageActive) { return; }
        this.mergeResult(saved);
      }
""", """      let path = GalleryImageStore.localCopy(this.filesDir, item);
      if (!GalleryImageStore.exists(path)) {
        path = item.uri;
      }
      decoded = await GalleryImageStore.decode(path, 2048);
      if (request !== this.originalRequest || !this.pageActive) { return; }
""")
rep("""      if (request === this.originalRequest) {
        this.originalError = '读取原图失败：' + message + '。请确认原图仍在相册中且无线调试可用。';
""", """      if (request === this.originalRequest) {
        this.originalError = '读取原图失败：' + message + '。请确认原图文件仍可访问。';
""")
rep("""      if (request !== this.originalRequest) { outcome = 'cancelled'; message = '已关闭原图预览'; }
      try { if (reader !== null) { reader.finish(outcome, message); } }
      catch (e) { AppLogger.errorCause('Gallery.Images', 'Original log finalization failed', e as Error); }
      if (this.originalReader === reader) { this.originalReader = null; }
      if (request === this.originalRequest) { this.originalLoading = false; }""",
    """      if (request !== this.originalRequest) { outcome = 'cancelled'; message = '已关闭原图预览'; }
      if (request === this.originalRequest) { this.originalLoading = false; }""")

# 16) HdcBatchSheet + bindSheet
cut("  @Builder HdcBatchSheet() {", "  build() {", keep_end=True)
rep("""    .width('100%')
    .height('100%')
    .bindSheet($$this.hdcSheetOpen, this.HdcBatchSheet(), {
      height: SheetSize.FIT_CONTENT,
      title: { title: '批量读图' },
      backgroundColor: AppTheme.pageBackground(),
      showClose: true
    })
  }
}""", """    .width('100%')
    .height('100%')
  }
}""")

io.open(p, "w", encoding="utf-8", newline="\n").write(t)
left = [(n, l.rstrip()) for n, l in enumerate(t.splitlines(), 1)
        if re.search(r"hdcReader|hdcStarting|hdcSheetOpen|hdcBatch|GalleryHdcReader|GalleryHdcBatchOptions|SelfHdcSetupGuard|autoActionTitle|originalReader|hdcStatus|hdcError", l)]
print(f"orig={orig} new={len(t)}")
print("残留:", len(left))
for n, l in left[:30]: print(" ", n, l)
