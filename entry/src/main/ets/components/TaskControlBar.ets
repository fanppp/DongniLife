import { AppTheme } from '../utils/AppTheme';

// 手机任务控制条的状态。手机上普通应用无法在其他应用上方显示悬浮窗，
// 因此用户在任务执行中回到本应用时，用这条控制条提供暂停、继续和终止。
@Observed
export class TaskControlBarState {
  goal: string = '';
  paused: boolean = false;
  // 正在切换暂停/继续：期间按钮不可点，避免连续点击造成重复切换。
  busy: boolean = false;
  onPauseResume: () => void = (): void => {};
  onStop: () => void = (): void => {};
}

@Builder
export function buildTaskControlBar(state: TaskControlBarState) {
  TaskControlBarContent({ barState: state })
}

@Component
struct TaskControlBarContent {
  @ObjectLink barState: TaskControlBarState;

  build() {
    // OverlayManager 的新节点默认居中；外层用满屏容器把控制条顶到页面顶部，
    // 并让空白区域不拦截触摸，下面的页面照常可点。
    Column() {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('手机任务' + (this.barState.paused ? '已暂停' : '执行中'))
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.text('#172033'))
            .maxLines(1)
          Text(this.barState.goal)
            .fontSize(11)
            .fontColor(AppTheme.text('#6E7687'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button(this.barState.paused ? '继续' : '暂停')
          .height(30)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.text('#FFFFFF'))
          .backgroundColor(AppTheme.filledBackground(this.barState.busy ? '#B6BDD0' : '#6658DC'))
          .borderRadius(15)
          .padding({ left: 14, right: 14 })
          .enabled(!this.barState.busy)
          .onClick((): void => { this.barState.onPauseResume(); })

        Button('终止')
          .height(30)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.text('#FFFFFF'))
          .backgroundColor(AppTheme.filledBackground('#D94841'))
          .borderRadius(15)
          .padding({ left: 14, right: 14 })
          .onClick((): void => { this.barState.onStop(); })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
      .backgroundColor(AppTheme.background('#F1F3FA'))
      .border({ width: { bottom: 1 }, color: AppTheme.border('#E1E5EF') })
      .shadow({ radius: 8, color: AppTheme.shadow('#14000000'), offsetX: 0, offsetY: 3 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
