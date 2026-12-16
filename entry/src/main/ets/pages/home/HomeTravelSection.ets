import { AppTheme } from '../../utils/AppTheme';
import type { TravelJourneyState, TravelJourneyStepView, TravelJourneyView } from '../../domain/travel/TravelJourneyView';
import { travelDateLabel } from '../../domain/travel/TravelText';
import { travelJourneyStateLabel } from '../../domain/travel/TravelJourneyView';

// 首页的旅程区（docs/superpowers/specs/2026-12-14-travel-planning-design.md §7）。
// “新建攻略”常驻；每条旅程按规划进度给出下一步：继续补充、查看进度、取消、重试、查看攻略或调整。
// 这里只负责展示和分流，读取、取消、重试以及回到旅游助手都由页面宿主完成。

/** 旅程卡片上可以回到旅游助手的几种操作。 */
export type TravelJourneyChatAction = 'continue' | 'progress' | 'adjust';

const TEXT_PRIMARY: string = '#11182F';
const TEXT_SECONDARY: string = '#5B6472';
const TEXT_HINT: string = '#7B8290';
const ACCENT: string = '#4F68FF';
const ACCENT_SOFT: string = '#EEF0FF';
const DANGER: string = '#E5484D';
const DANGER_SOFT: string = '#FDECEC';
const CONTROL_BACKGROUND: string = '#F3F4F8';
const DIVIDER_COLOR: string = '#EAE6F2';
/** 分区宽度占屏幕的比例，与首页其它分区一致。 */
const SECTION_WIDTH: string = '92%';
const CARD_RADIUS: number = 22;
const TAG_RADIUS: number = 10;
const CONTROL_HEIGHT: number = 32;
const CONTROL_RADIUS: number = 16;
const STATE_ERROR: TravelJourneyState = 'failed';
const STATE_QUEUED: TravelJourneyState = 'queued';
const STATE_RUNNING: TravelJourneyState = 'running';
const STATE_WAITING: TravelJourneyState = 'waiting_input';

@Component
export struct HomeTravelSection {
  @Prop journeys: TravelJourneyView[] = [];
  @Prop loading: boolean = false;
  @Prop errorMessage: string = '';
  onNewPlan: () => void = (): void => {};
  onOpenPlan: (planId: string) => void = (): void => {};
  onCancel: (taskId: string) => void = (): void => {};
  onRetry: (taskId: string) => void = (): void => {};
  onDismissFailed: (taskId: string) => void = (): void => {};
  onChat: (journey: TravelJourneyView, action: TravelJourneyChatAction) => void = (): void => {};

  private isActive(journey: TravelJourneyView): boolean {
    return journey.state === STATE_QUEUED || journey.state === STATE_RUNNING || journey.state === STATE_WAITING;
  }

  private hasDraft(journey: TravelJourneyView): boolean {
    return journey.state === 'draft' || journey.state === 'confirmed';
  }

  @Builder StatusTag(journey: TravelJourneyView) {
    Text(travelJourneyStateLabel(journey.state))
      .fontSize(11)
      .fontColor(AppTheme.text(journey.state === STATE_ERROR ? DANGER : ACCENT))
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .backgroundColor(AppTheme.background(journey.state === STATE_ERROR ? DANGER_SOFT : ACCENT_SOFT))
      .borderRadius(TAG_RADIUS)
  }

  @Builder Control(label: string, primary: boolean, danger: boolean, onTap: () => void) {
    Button(label, { type: ButtonType.Normal })
      .height(CONTROL_HEIGHT)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(AppTheme.text(primary ? Color.White : (danger ? DANGER : ACCENT)))
      .padding({ left: 13, right: 13 })
      .backgroundColor(danger ? AppTheme.background(DANGER_SOFT) :
        (primary ? AppTheme.filledBackground(ACCENT) : AppTheme.background(ACCENT_SOFT)))
      .borderRadius(CONTROL_RADIUS)
      .onClick((): void => {
        onTap();
      })
  }

  @Builder StepLine(step: TravelJourneyStepView) {
    Row({ space: 8 }) {
      Text(travelDateLabel(step.date))
        .fontSize(11)
        .fontColor(AppTheme.text(TEXT_HINT))
        .width(40)
      Text(step.clock)
        .fontSize(11)
        .fontColor(AppTheme.text(TEXT_HINT))
        .width(76)
      Text(step.title + (step.required ? ' · 必去' : '') + (step.completed ? ' · 已完成' : ''))
        .fontSize(12)
        .fontColor(AppTheme.text(step.completed ? TEXT_HINT : TEXT_SECONDARY))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder JourneyCard(journey: TravelJourneyView) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(journey.title)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text(TEXT_PRIMARY))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        this.StatusTag(journey)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      Text(journey.cities.join('、') + ' · ' + journey.dateText)
        .fontSize(12)
        .fontColor(AppTheme.text(TEXT_SECONDARY))
        .width('100%')
      if (journey.notes) {
        Text(journey.notes)
          .fontSize(12)
          .fontColor(AppTheme.text(TEXT_SECONDARY))
          .width('100%')
      }
      if (journey.detail.length > 0) {
        Text(journey.detail)
          .fontSize(12)
          .fontColor(AppTheme.text(journey.state === STATE_ERROR ? DANGER : TEXT_SECONDARY))
          .width('100%')
      }
      Row({ space: 8 }) {
        if (this.hasDraft(journey)) {
          this.Control('查看攻略', true, false, (): void => {
            this.onOpenPlan(journey.planId);
          })
          this.Control('调整', false, false, (): void => {
            this.onChat(journey, 'adjust');
          })
        } else if (this.isActive(journey)) {
          this.Control('查看进度', false, false, (): void => {
            this.onChat(journey, 'progress');
          })
          this.Control('取消', false, true, (): void => {
            this.onCancel(journey.taskId);
          })
        } else {
          if (journey.state === STATE_ERROR) {
            this.Control('重试', true, false, (): void => {
              this.onRetry(journey.taskId);
            })
            if (journey.planRevision === undefined) {
              this.Control('删除记录', false, true, (): void => {
                this.getUIContext().showAlertDialog({ title: '删除失败记录', message: '从首页移除「' + journey.title + '」？',
                  primaryButton: { value: '返回', action: (): void => {} },
                  secondaryButton: { value: '删除', action: (): void => { this.onDismissFailed(journey.taskId); } } });
              })
            }
          }
          this.Control(journey.state === STATE_WAITING ? '去补充' : '继续补充', false, false, (): void => {
            this.onChat(journey, 'continue');
          })
        }
      }
      .width('100%')
      if (journey.steps.length > 0) {
        Column({ space: 5 }) {
          ForEach(journey.steps, (step: TravelJourneyStepView) => {
            this.StepLine(step)
          }, (step: TravelJourneyStepView) => step.id + ':' + step.clock + ':' + String(step.completed))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
  }

  @Builder EmptyState() {
    Row({ space: 10 }) {
      Text('还没有旅行攻略。新建一份，告诉旅游助手想去哪里、玩几天，它会整理成逐日安排。')
        .fontSize(13)
        .lineHeight(20)
        .fontColor(AppTheme.text(TEXT_SECONDARY))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
  }

  build() {
    Column() {
      Row() {
        Text('我的旅程')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppTheme.text(TEXT_PRIMARY))
          .layoutWeight(1)
        Button('新建攻略', { type: ButtonType.Normal })
          .height(CONTROL_HEIGHT)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .padding({ left: 14, right: 14 })
          .backgroundColor(AppTheme.filledBackground(ACCENT))
          .borderRadius(CONTROL_RADIUS)
          .onClick((): void => {
            this.onNewPlan();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column() {
        if (this.loading && this.journeys.length === 0) {
          LoadingProgress()
            .width(24)
            .height(24)
            .color(AppTheme.text(ACCENT))
            .margin({ top: 12, bottom: 12 })
        }
        if (!this.loading && this.journeys.length === 0) {
          this.EmptyState()
        }
        ForEach(this.journeys, (journey: TravelJourneyView, index: number) => {
          this.JourneyCard(journey)
          if (index < this.journeys.length - 1) {
            Divider()
              .strokeWidth(1)
              .color(AppTheme.border(DIVIDER_COLOR))
              .margin({ left: 14, right: 14 })
          }
        }, (journey: TravelJourneyView) => journey.id + ':' + journey.state + ':' + journey.updatedAt + ':' +
          journey.steps.map((step: TravelJourneyStepView): string => step.id + String(step.completed)).join('|'))
        if (this.errorMessage.length > 0) {
          Text(this.errorMessage)
            .fontSize(12)
            .fontColor(AppTheme.text(DANGER))
            .width('100%')
            .padding({ left: 14, right: 14, bottom: 12 })
        }
      }
      .width('100%')
      .margin({ top: 8 })
      .backgroundColor(AppTheme.background('#FCFBFF'))
      .borderRadius(CARD_RADIUS)
    }
    .alignItems(HorizontalAlign.Start)
    .width(SECTION_WIDTH)
    .margin({ top: 30 })
  }
}
