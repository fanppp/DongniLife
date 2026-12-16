import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AppTheme } from '../../utils/AppTheme';
import { FrostedPage } from '../../components/FrostedPage';
import { AppHeader } from '../../components/AppHeader';
import { applyPageStatusBar } from '../../utils/PageStatusBar';
import { showToastSafely } from '../../utils/PromptSafe';
import { MainCompositionRoot } from '../../composition/MainCompositionRoot';
import { TravelJourneyAdapter } from '../../adapters/home/TravelJourneyAdapter';
import { TravelMapLink } from '../../utils/travel/TravelMapLink';
import { emptyTravelPlanPageState } from '../../services/travel/TravelPlanViewModel';
import type { TravelPlanViewModel } from '../../services/travel/TravelPlanViewModel';
import type { TravelPlanDayPageView, TravelPlanPageView, TravelPlanStepPageView } from '../../domain/travel/TravelJourneyView';
import type { TravelPlanPageState } from '../../services/travel/TravelPlanViewModel';
import { TRAVEL_PLAN_CHANGE_KEY } from '../../ports/travel/TravelPlanPort';
import type { TravelPlanRouteParams } from '../../ports/travel/TravelPlanPort';

// 旅行攻略页（docs/superpowers/specs/2026-12-14-travel-planning-design.md §7）。
// 按天展示城市、天气、交通、路线、景点、饮食、预约线索和费用；每一步可以查看地图地点、依据和执行状态。
// 草稿在这里确认后才会生效；修订草稿确认前，页面上标明它是修订，原版本继续可用。

const PAGE_BACKGROUND_COLOR: string = '#F7FAFE';
const TEXT_PRIMARY: string = '#11182F';
const TEXT_SECONDARY: string = '#5B6472';
const TEXT_HINT: string = '#7B8290';
const ACCENT: string = '#4F68FF';
const ACCENT_SOFT: string = '#EEF0FF';
const DANGER: string = '#E5484D';
const REQUIRED_TEXT: string = '#8A5100';
const REQUIRED_BACKGROUND: string = '#FFF4E0';
/** 页面内容宽度占屏幕的比例，与首页各分区一致。 */
const CONTENT_WIDTH: string = '92%';
const CARD_RADIUS: number = 18;
const TAG_RADIUS: number = 10;
/** 打开地图失败时的提示停留时长（毫秒）。 */
const TOAST_DURATION_MS: number = 2400;
const MAP_OPEN_FAILED_PREFIX: string = '打开地图失败：';
/** 步骤状态：草稿、已生效、已取消。 */
const PLAN_STATUS_DRAFT: string = 'draft';
const PLAN_STATUS_CONFIRMED: string = 'confirmed';

@Entry
@Component
struct TravelPlanPage {
  private pageScroller: Scroller = new Scroller();
  @State private view: TravelPlanPageState = emptyTravelPlanPageState();
  @State private editingTitle: boolean = false;
  @State private titleDraft: string = '';
  // 规划任务在后台完成或别处修改了攻略时，重新读取页面内容。
  @StorageLink(TRAVEL_PLAN_CHANGE_KEY) @Watch('onTravelDataChanged') private changeRevision: number = 0;
  private planId: string = '';
  @State private focusedStepId: string = '';
  private viewModel: TravelPlanViewModel = MainCompositionRoot.createTravelPlanViewModel(
    (keyword: string, city: string): Promise<void> => TravelMapLink.open(this.hostContext(), keyword, city));

  onPageShow(): void {
    if (this.planId) void TravelJourneyAdapter.reviewWeather(this.planId);
    applyPageStatusBar(this.getUIContext(), PAGE_BACKGROUND_COLOR);
  }

  aboutToAppear(): void {
    const params = router.getParams() as TravelPlanRouteParams;
    this.planId = params?.planId ?? '';
    this.focusedStepId = params?.stepId ?? '';
    this.reload();
  }

  private hostContext(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  private reload(): void {
    void this.viewModel.load(this.planId).then((): void => { this.view = this.viewModel.state(); });
  }

  private onTravelDataChanged(): void {
    if (this.view.loaded && !this.view.busy && !this.editingTitle) this.reload();
  }

  /** 执行一项修改并刷新页面；失败的原因留在页面状态里，由页面底部显示。 */
  private async run(action: () => Promise<void>): Promise<void> {
    const pending = action();
    this.view = this.viewModel.state();
    try {
      await pending;
    } finally {
      this.view = this.viewModel.state();
    }
  }

  private startRename(page: TravelPlanPageView): void {
    this.titleDraft = page.title;
    this.editingTitle = true;
  }

  private async saveRename(): Promise<void> {
    this.editingTitle = false;
    await this.run((): Promise<void> => this.viewModel.rename(this.titleDraft));
  }

  private toggleStep(step: TravelPlanStepPageView): void {
    void this.run((): Promise<void> => this.viewModel.setStepCompleted(step.id, !step.completed));
  }

  private openMap(step: TravelPlanStepPageView): void {
    this.viewModel.openMap(step).catch((error: Error): void => {
      showToastSafely(MAP_OPEN_FAILED_PREFIX + error.message, TOAST_DURATION_MS);
    });
  }

  private adjust(): void {
    this.viewModel.requestAdjustment();
    router.back();
  }

  private async changePlan(remove: boolean): Promise<void> {
    await this.run((): Promise<void> => this.viewModel.cancel(remove));
    if (this.view.message.length > 0) showToastSafely(this.view.message, TOAST_DURATION_MS);
    if (remove && this.view.page === null && this.view.message === '攻略已删除') router.back();
  }

  private confirmPlanChange(page: TravelPlanPageView, remove: boolean): void {
    const label = remove ? '删除攻略' : '取消行程';
    const detail = remove ? '这份攻略将从旅游记录中移除。' : '行程将停止生效，攻略仍保留在旅游记录中。';
    this.getUIContext().showAlertDialog({ title: label, message: '「' + page.title + '」' + '\n' + detail,
      buttons: [{ value: '返回', action: (): void => {} },
        { value: remove ? '确认删除' : '确认取消', action: (): void => { void this.changePlan(remove); } }] });
  }

  @Builder StatusTag(text: string) {
    Text(text)
      .fontSize(11)
      .fontColor(AppTheme.text(ACCENT))
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .backgroundColor(AppTheme.background(ACCENT_SOFT))
      .borderRadius(TAG_RADIUS)
  }

  @Builder TitleCard(page: TravelPlanPageView) {
    Column({ space: 8 }) {
      if (this.editingTitle) {
        TextInput({ text: this.titleDraft, placeholder: '输入新的攻略标题' })
          .fontSize(16)
          .backgroundColor(AppTheme.inputBackground())
          .borderRadius(12)
          .onChange((value: string) => {
            this.titleDraft = value;
          })
        Row({ space: 10 }) {
          Button('取消', { type: ButtonType.Normal })
            .fontSize(13)
            .height(34)
            .fontColor(AppTheme.text(TEXT_SECONDARY))
            .backgroundColor(AppTheme.background('#F3F4F8'))
            .borderRadius(17)
            .onClick((): void => {
              this.editingTitle = false;
            })
          Button('保存', { type: ButtonType.Normal })
            .fontSize(13)
            .height(34)
            .fontColor(Color.White)
            .backgroundColor(AppTheme.filledBackground(ACCENT))
            .borderRadius(17)
            .onClick((): void => {
              void this.saveRename();
            })
        }
        .width('100%')
      } else {
        Row({ space: 8 }) {
          Text(page.title)
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.text(TEXT_PRIMARY))
            .layoutWeight(1)
          this.StatusTag(page.statusLabel)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      Text(page.dateText)
        .fontSize(13)
        .fontColor(AppTheme.text(TEXT_SECONDARY))
        .width('100%')
      Text(page.cities.join('、'))
        .fontSize(13)
        .fontColor(AppTheme.text(TEXT_SECONDARY))
        .width('100%')
      Text(page.costText)
        .fontSize(13)
        .fontColor(AppTheme.text(TEXT_SECONDARY))
        .width('100%')
      if (page.revisionNotes && page.revisionNotes.length > 0) {
        this.JourneyNote(page.pendingRevision ? '调整预览' : '最近调整', page.revisionNotes.join('\n'))
      }
      if (page.canUndo) {
        Button('预览撤回上次调整').height(34).fontSize(13).enabled(!this.view.busy)
          .fontColor(AppTheme.text(ACCENT)).backgroundColor(AppTheme.background('#F3F4F8'))
          .onClick((): void => { void this.run((): Promise<void> => this.viewModel.previewUndo()); })
      }
      if (page.pendingRevision) {
        Text('这是一份修订草稿，确认后才会替换正在使用的版本。')
          .fontSize(12)
          .fontColor(AppTheme.text(REQUIRED_TEXT))
          .width('100%')
      }
      Row({ space: 10 }) {
        Button('修改标题', { type: ButtonType.Normal })
          .fontSize(13)
          .height(34)
          .enabled(!this.view.busy)
          .fontColor(AppTheme.text(TEXT_SECONDARY))
          .backgroundColor(AppTheme.background('#F3F4F8'))
          .borderRadius(17)
          .onClick((): void => {
            this.startRename(page);
          })
        if (page.status === PLAN_STATUS_DRAFT && page.canConfirm !== false) {
          Button(this.view.busy ? '处理中' : '确认攻略', { type: ButtonType.Normal })
            .fontSize(13)
            .height(34)
            .enabled(!this.view.busy)
            .fontColor(Color.White)
            .backgroundColor(AppTheme.filledBackground(ACCENT))
            .borderRadius(17)
            .onClick((): void => {
              void this.run((): Promise<void> => this.viewModel.confirm());
            })
        }
        if (page.status === PLAN_STATUS_DRAFT || page.status === PLAN_STATUS_CONFIRMED) {
          Button('调整安排', { type: ButtonType.Normal })
            .fontSize(13)
            .height(34)
            .fontColor(Color.White)
            .backgroundColor(AppTheme.filledBackground(ACCENT))
            .borderRadius(17)
            .onClick((): void => {
              this.adjust();
            })
        }
      }
      .width('100%')
      Row({ space: 10 }) {
        if (page.status === PLAN_STATUS_DRAFT || page.status === PLAN_STATUS_CONFIRMED) {
          Button('取消行程').height(34).fontSize(13).enabled(!this.view.busy)
            .fontColor(AppTheme.text(TEXT_SECONDARY)).backgroundColor(AppTheme.background('#F3F4F8'))
            .onClick((): void => { this.confirmPlanChange(page, false); })
        }
        Button('删除攻略').height(34).fontSize(13).enabled(!this.view.busy)
          .fontColor(AppTheme.text(DANGER)).backgroundColor(AppTheme.background('#FDECEC'))
          .onClick((): void => { this.confirmPlanChange(page, true); })
      }.width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width(CONTENT_WIDTH)
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(CARD_RADIUS)
  }

  @Builder StepRow(step: TravelPlanStepPageView, stepCompleted: boolean) {
    if ((step.routeChoices?.length ?? 0) > 0) {
      Column({ space: 6 }) {
        Text(step.routeHeading ?? '前往此处').fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.text(ACCENT)).width('100%')
        ForEach(step.routeChoices ?? [], (choice: string) => {
          Text(choice).fontSize(12).lineHeight(18).fontColor(AppTheme.text(TEXT_SECONDARY)).width('100%')
        }, (choice: string): string => choice)
      }.width('100%').padding(12).borderRadius(12).backgroundColor(AppTheme.background('#F1F4FF'))
    }
    Row({ space: 10 }) {
      if (this.view.page?.status === PLAN_STATUS_CONFIRMED && step.kind !== 'transfer') {
        Checkbox()
          .select(stepCompleted)
          .selectedColor(AppTheme.filledBackground(ACCENT))
          .onChange((value: boolean) => {
            if (value !== stepCompleted) this.toggleStep(step);
          })
      }
      Column({ space: 4 }) {
        if (step.clock.length > 0) {
          Text(step.clock).fontSize(12).fontWeight(FontWeight.Medium).fontColor(AppTheme.text(ACCENT))
        }
        Row({ space: 6 }) {
          Text(step.title)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.text(stepCompleted ? TEXT_HINT : TEXT_PRIMARY))
            .layoutWeight(1)
            .decoration({ type: stepCompleted ? TextDecorationType.LineThrough : TextDecorationType.None })
          if (step.required) {
            Text('必去')
              .fontSize(10)
              .fontColor(AppTheme.text(REQUIRED_TEXT))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(AppTheme.background(REQUIRED_BACKGROUND))
              .borderRadius(TAG_RADIUS)
          }
        }
        .width('100%')
        ForEach(step.lines, (line: string) => {
          Text(line)
            .fontSize(12)
            .fontColor(AppTheme.text(TEXT_SECONDARY))
            .width('100%')
        }, (line: string, index: number) => index.toString() + ':' + line)
        if (step.canFlag && this.view.page?.status === PLAN_STATUS_CONFIRMED) {
          Row({ space: 8 }) {
            if (!step.locked) {
              Button(step.skipped ? '取消跳过' : '跳过').height(28).fontSize(12).enabled(!this.view.busy)
                .onClick((): void => {
                  void this.run((): Promise<void> => this.viewModel.setStepFlag(step.id, 'skip', !step.skipped));
                })
            }
            if (!step.skipped) {
              Button(step.locked ? '解除锁定' : '锁定').height(28).fontSize(12).enabled(!this.view.busy)
                .onClick((): void => {
                  void this.run((): Promise<void> => this.viewModel.setStepFlag(step.id, 'lock', !step.locked));
                })
            }
          }
        }
        if (step.canOpenMap) {
          Button('在高德查看', { type: ButtonType.Normal })
            .fontSize(12)
            .height(28)
            .padding({ left: 10, right: 10 })
            .fontColor(AppTheme.text(ACCENT))
            .backgroundColor(Color.Transparent)
            .borderRadius(14)
            .onClick((): void => {
              this.openMap(step);
            })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .alignItems(VerticalAlign.Top)
    .width('100%')
  }

  @Builder FocusedVisit(step: TravelPlanStepPageView | undefined) {
    if (step !== undefined) {
      Column({ space: 10 }) {
        Text('今日推荐').fontSize(13).fontWeight(FontWeight.Medium).fontColor(AppTheme.text(ACCENT)).width('100%')
        this.StepRow(step, step.completed)
      }.width(CONTENT_WIDTH).margin({ top: 12 }).padding(16).borderRadius(CARD_RADIUS)
        .backgroundColor(AppTheme.background('#E8EDFF'))
    }
  }

  @Builder JourneyNote(label: string, note: string) {
    Column({ space: 5 }) {
      Text(label).fontSize(13).fontWeight(FontWeight.Medium).fontColor(AppTheme.text(ACCENT)).width('100%')
      Text(note).fontSize(13).lineHeight(20).fontColor(AppTheme.text(TEXT_SECONDARY)).width('100%')
    }.width('100%').padding(12).borderRadius(12).backgroundColor(AppTheme.background('#F1F4FF'))
  }

  @Builder DayCard(day: TravelPlanDayPageView) {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(day.label)
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text(TEXT_PRIMARY))
        Text(day.city)
          .fontSize(13)
          .fontColor(AppTheme.text(TEXT_SECONDARY))
      }
      .width('100%')
      if (day.weather.length > 0) {
        Text(day.weather)
          .fontSize(13)
          .fontColor(AppTheme.text(TEXT_SECONDARY))
          .width('100%')
      }
      if (day.advice.length > 0) {
        Text('提示：' + day.advice)
          .fontSize(13)
          .fontColor(AppTheme.text(REQUIRED_TEXT))
          .width('100%')
      }
      if (day.transport.length > 0) {
        Text(day.transport)
          .fontSize(13)
          .fontColor(AppTheme.text(TEXT_SECONDARY))
          .width('100%')
      }
      if (day.arrivalNote) {
        this.JourneyNote('抵达与接驳', day.arrivalNote)
      }
      ForEach(day.steps, (step: TravelPlanStepPageView, index: number) => {
        this.StepRow(step, step.completed)
        if (index < day.steps.length - 1) {
          Divider()
            .strokeWidth(1)
            .color(AppTheme.border('#EAE6F2'))
        }
      }, (step: TravelPlanStepPageView) => step.id + ':' + String(step.completed))
      if (day.departureNote) {
        this.JourneyNote('返程与接驳', day.departureNote)
      }
      if (day.costText.length > 0) {
        Text(day.costText)
          .fontSize(12)
          .fontColor(AppTheme.text(TEXT_HINT))
          .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width(CONTENT_WIDTH)
    .margin({ top: 12 })
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(CARD_RADIUS)
  }

  @Builder HeaderBuilder() {
    AppHeader({
      title: '旅行攻略', showBackButton: true,
      onBackClick: (): void => { router.back(); }
    })
  }

  @Builder ContentBuilder() {
    Scroll(this.pageScroller) {
      Column() {
        if (!this.view.loaded || this.view.busy) {
          LoadingProgress()
            .width(28)
            .height(28)
            .color(AppTheme.text(ACCENT))
            .margin({ top: 24 })
        }
        if (this.view.loaded && this.view.page === null) {
          Text(this.view.message)
            .fontSize(14)
            .fontColor(AppTheme.text(TEXT_SECONDARY))
            .width(CONTENT_WIDTH)
            .textAlign(TextAlign.Center)
            .margin({ top: 32 })
        }
        if (this.view.page !== null) {
          this.TitleCard(this.view.page)
          this.FocusedVisit(this.viewModel.activeVisit(this.focusedStepId))
          if (this.view.page.status === PLAN_STATUS_CONFIRMED) {
            Button('刷新未来三天天气')
              .backgroundColor(AppTheme.text(ACCENT))
              .fontSize(13)
              .onClick(() => {
                void TravelJourneyAdapter.reviewWeather(this.planId, true).then((): void => this.reload());
              })
          }
          ForEach(this.view.page.days, (day: TravelPlanDayPageView) => {
            this.DayCard(day)
          }, (day: TravelPlanDayPageView) => day.date + ':' + day.city + ':' + day.weather + ':' + day.advice +
            ':' + (this.view.page?.revision ?? 0) + ':' + day.steps.map((step: TravelPlanStepPageView): string =>
            step.id + String(step.completed)).join('|'))
          ForEach(this.view.page.notes, (note: string) => {
            Text(note)
              .fontSize(12)
              .fontColor(AppTheme.text(TEXT_HINT))
              .width(CONTENT_WIDTH)
          }, (note: string, index: number) => index.toString() + ':' + note)
        }
        if (this.view.message.length > 0 && this.view.page !== null && this.view.message !== '行程已取消') {
          Text(this.view.message)
            .fontSize(12)
            .fontColor(AppTheme.text(DANGER))
            .width(CONTENT_WIDTH)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .constraintSize({ minHeight: '100%' })
      .padding({ bottom: 60 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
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
