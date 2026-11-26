import { ComponentContent } from '@kit.ArkUI';
import { fileUri } from '@kit.CoreFileKit';
import { DuplicateRecordPreview, DuplicateRecordRequest } from '../domain/records/DuplicateRecordModels';
import { duplicateRecordConfirmation } from '../services/records/DuplicateRecordConfirmation';
import { AppTheme } from '../utils/AppTheme';

interface DuplicateRecordDialogParams {
  request: DuplicateRecordRequest;
  choose: (confirmed: boolean) => void;
}

function duplicateRecordDate(value: string): string {
  const date = new Date(value);
  return isNaN(date.getTime()) ? value : date.toLocaleString();
}

@Component
struct DuplicateRecordContent {
  params: DuplicateRecordDialogParams = {
    request: { title: '', matches: [] },
    choose: (_confirmed: boolean): void => {}
  };

  build() {
    Column({ space: 14 }) {
      Text(this.params.request.title).fontSize(22).fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.text('#172033')).width('100%')
      if ((this.params.request.draftSummary ?? '').length > 0) {
        Text('本次记录　' + (this.params.request.draftSummary ?? '')).fontSize(14)
          .fontColor(AppTheme.text('#465168')).width('100%')
      }
      Scroll() {
        Column({ space: 10 }) {
          ForEach(this.params.request.matches, (record: DuplicateRecordPreview) => {
            Column({ space: 7 }) {
              Text(record.title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#172033'))
              Text(record.detail).fontSize(14).fontColor(AppTheme.text('#465168'))
              Text(duplicateRecordDate(record.recordedAt)).fontSize(13).fontColor(AppTheme.text('#465168'))
              Text(record.reason).fontSize(13).fontColor(AppTheme.text('#4B58A9'))
              ForEach(record.imagePaths, (path: string) => {
                Image(path.startsWith('/') ? fileUri.getUriFromPath(path) : path)
                  .width('100%').height(144).objectFit(ImageFit.Contain).borderRadius(10)
                  .accessibilityText('已有记录图片')
              }, (path: string): string => path)
            }.alignItems(HorizontalAlign.Start).padding(12).width('100%')
              .backgroundColor(AppTheme.background(Color.White)).borderRadius(14)
          }, (record: DuplicateRecordPreview): string => record.id)
        }.width('100%')
      }.width('100%').constraintSize({ maxHeight: '55%' }).scrollBar(BarState.Auto)
      Row({ space: 8 }) {
        Button() {
          Text('取消本次记录').fontSize(14).fontColor(AppTheme.text('#465168'))
        }.layoutWeight(1).height(44).backgroundColor(AppTheme.background(Color.White))
          .onClick((): void => this.params.choose(false))
        Button('仍然记录').fontSize(14).height(44).layoutWeight(1)
          .backgroundColor(AppTheme.filledBackground('#6372D8'))
          .onClick((): void => this.params.choose(true))
      }.width('100%')
    }.width('92%').constraintSize({ maxWidth: 500 }).padding(18)
      .alignItems(HorizontalAlign.Start).borderRadius(24).backgroundColor(AppTheme.pageBackground())
  }
}

@Builder
function duplicateRecordBuilder(params: DuplicateRecordDialogParams) {
  DuplicateRecordContent({ params })
}

@Component
export struct DuplicateRecordHost {
  private unsubscribe?: () => void;
  private dialogChain: Promise<void> = Promise.resolve();

  aboutToAppear(): void {
    this.unsubscribe = duplicateRecordConfirmation.subscribe((request: DuplicateRecordRequest,
      decide: (confirmed: boolean) => void): () => void => this.present(request, decide));
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
    this.unsubscribe = undefined;
  }

  private present(request: DuplicateRecordRequest, decide: (confirmed: boolean) => void): () => void {
    const uiContext = this.getUIContext();
    const prompt = uiContext.getPromptAction();
    let closed = false;
    let opened = false;
    let content: ComponentContent<DuplicateRecordDialogParams> | undefined;
    let finish: () => void = (): void => {};
    const disappeared = new Promise<void>((resolve): void => { finish = resolve; });
    let close = (): void => {
      if (!opened || content === undefined) { return; }
      opened = false;
      prompt.closeCustomDialog(content).catch((): void => { finish(); });
    };
    this.dialogChain = this.dialogChain.then(async (): Promise<void> => {
      if (closed) { return; }
      try {
        const params: DuplicateRecordDialogParams = { request, choose: decide };
        content = new ComponentContent(uiContext, wrapBuilder(duplicateRecordBuilder), params);
        await prompt.openCustomDialog(content, {
          alignment: DialogAlignment.Center, autoCancel: true,
          onDidDisappear: (): void => {
            opened = false;
            finish();
            decide(false);
          }
        });
        opened = true;
        if (closed) { close(); }
        await disappeared;
      } catch (_error) {
        decide(false);
      } finally {
        content?.dispose();
      }
    });
    return (): void => {
      closed = true;
      close();
    };
  }

  build() {
    Column().width(0).height(0).hitTestBehavior(HitTestMode.None)
  }
}
