import { AppTheme } from '../utils/AppTheme';
import { ModelStreamActivity } from '../domain/data/ModelStreamActivity';
import { ModelStreamActivityPanel } from './ModelStreamActivityPanel';
import { DataSyncViewSnapshot } from '../services/home/MainDataSyncViewModel';
import { SyncReminderViewSnapshot } from '../services/data/SyncReminderViewModel';

@Component
export struct DataManagerProgressOverlay {
  @Prop dataSyncState: DataSyncViewSnapshot;
  @Prop memoryElapsedSeconds: number;
  @Prop memoryModelActivities: ModelStreamActivity[];
  @Prop debugEnabled: boolean;
  @Prop startupSourceSyncEnabled: boolean;
  onDisableStartup: () => void = () => {};
  onDismiss: () => void = () => {};
  onRetry: () => void = () => {};

  build() {
    if (this.dataSyncState.running || this.dataSyncState.failed) {
      Stack({ alignContent: Alignment.Center }) {
        Column() {
          Text(this.dataSyncState.progress.stage)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.text('#151A28'))
            .maxLines(1)
          Progress({ value: this.dataSyncState.progress.percent, total: 100, type: ProgressType.Linear })
            .width('100%')
            .height(8)
            .color(AppTheme.text(this.dataSyncState.failed ? '#D94F4F' : '#4F68FF'))
            .backgroundColor(AppTheme.background('#E7EBF5'))
            .margin({ top: 18 })
          Row() {
            if (this.dataSyncState.startupRunning) {
              LoadingProgress().width(18).height(18).color(AppTheme.text('#4F68FF')).margin({ right: 8 })
            }
            Text(this.dataSyncState.failed ? '等待重试' : this.dataSyncState.startupRunning ? '阶段进度 ' + Math.round(this.dataSyncState.progress.percent) + '%' :
              (this.dataSyncState.progress.total > 0 ?
                `${this.dataSyncState.progress.current}/${this.dataSyncState.progress.total}` : '正在处理…'))
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.text('#4F68FF'))
          }
          .width('100%')
          .margin({ top: 10 })
          if (this.dataSyncState.startupRunning) {
            Text('已处理 ' + this.dataSyncState.startupCompleted + '/' + this.dataSyncState.startupTotal + ' 项 · 已用时 ' + this.memoryElapsedSeconds + ' 秒')
              .fontSize(12).fontColor(AppTheme.text('#657086')).width('100%').margin({ top: 8 })
            if (this.dataSyncState.progress.total > 0) {
              Text('当前步骤 ' + this.dataSyncState.progress.current + '/' + this.dataSyncState.progress.total)
                .fontSize(12).fontColor(AppTheme.text('#657086')).width('100%').margin({ top: 6 })
            }
          } else {
            Text('已用时 ' + this.memoryElapsedSeconds + ' 秒').fontSize(12)
              .fontColor(AppTheme.text('#657086')).width('100%').margin({ top: 8 })
          }
          if (this.dataSyncState.progress.message.length > 0) {
            Text(this.dataSyncState.progress.message)
              .fontSize(14)
              .fontColor(AppTheme.text(this.dataSyncState.failed ? '#B63E3E' : '#657086'))
              .maxLines(8)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              .margin({ top: 12 })
          }
          if (this.memoryModelActivities.length > 0) {
            ModelStreamActivityPanel({ activities: this.memoryModelActivities, debugEnabled: this.debugEnabled })
              .margin({ top: 12 })
          }
          if (this.dataSyncState.startupRunning && this.dataSyncState.kind === 'startup') {
            Button(this.startupSourceSyncEnabled ? '关闭每日自动更新' : '已关闭，当前项完成后停止')
              .fontSize(14).width('100%').height(42).margin({ top: 18 })
              .backgroundColor(AppTheme.background('#E7EBF5')).fontColor(AppTheme.text('#414D65'))
              .enabled(this.startupSourceSyncEnabled).onClick(() => { this.onDisableStartup(); })
            Text('可在“我的 → 数据采集”中调整；关闭不影响手动同步。')
              .fontSize(12).fontColor(AppTheme.text('#657086')).width('100%').margin({ top: 8 })
          }
          if (this.dataSyncState.failed && !this.dataSyncState.running) {
            Text('已保存的处理结果会保留，可重新同步继续整理。')
              .fontSize(12)
              .fontColor(AppTheme.text('#657086'))
              .width('100%')
              .margin({ top: 10 })
            Row() {
              Button('关闭')
                .layoutWeight(1)
                .backgroundColor(AppTheme.background('#E7EBF5'))
                .fontColor(AppTheme.text('#414D65'))
                .onClick(() => {
                  this.onDismiss();
                })
              Button('重新同步')
                .layoutWeight(1)
                .margin({ left: 12 })
                .backgroundColor(AppTheme.filledBackground('#4F68FF'))
                .fontColor(AppTheme.text(Color.White))
                .onClick(() => {
                  this.onRetry();
                })
            }
            .width('100%')
            .margin({ top: 18 })
          }
        }
        .width('78%')
        .padding({ left: 22, right: 22, top: 24, bottom: 22 })
        .backgroundColor(AppTheme.background('#FFFFFFFF'))
        .borderRadius(18)
        .shadow({ radius: 22, color: AppTheme.shadow('#33000000'), offsetX: 0, offsetY: 8 })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.background('#66000000'))
      .zIndex(99)
      .onClick(() => {})
    }
  }

}

@Component
export struct SyncReminderOverlay {
  @Prop syncReminderState: SyncReminderViewSnapshot;
  onDismiss: (startSync: boolean) => void = (_startSync: boolean) => {};
  onToggleSuppressed: () => void = () => {};

  build() {
    if (this.syncReminderState.visible) {
      Stack({ alignContent: Alignment.Center }) {
        Column() {
          Text('有新记录待同步')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppTheme.text('#20263A'))
            .width('100%')
          Text('发现了尚未整理的新记录。现在同步，更新汇总和聊天记忆吗？')
            .fontSize(14)
            .lineHeight(22)
            .fontColor(AppTheme.text('#555D70'))
            .width('100%')
            .maxLines(4)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 12 })
          Row({ space: 10 }) {
            Button('暂时不用')
              .layoutWeight(1)
              .height(42)
              .fontSize(14)
              .fontColor(AppTheme.text('#4F68FF'))
              .backgroundColor(AppTheme.background('#EEF1FF'))
              .borderRadius(13)
              .onClick(() => { this.onDismiss(false); })
            Button('立即同步')
              .layoutWeight(1)
              .height(42)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(AppTheme.text(Color.White))
              .backgroundColor(AppTheme.filledBackground('#4F68FF'))
              .borderRadius(13)
              .onClick(() => { this.onDismiss(true); })
          }
          .width('100%')
          .margin({ top: 20 })
          Row() {
            Blank().layoutWeight(1)
            Row({ space: 7 }) {
              Stack({ alignContent: Alignment.Center }) {
                if (this.syncReminderState.dontRemindAgain) {
                  Row()
                    .width(9)
                    .height(9)
                    .backgroundColor(AppTheme.background('#4F68FF'))
                    .borderRadius(5)
                }
              }
              .width(19)
              .height(19)
              .borderRadius(10)
              .border({ width: 2, color: AppTheme.border(this.syncReminderState.dontRemindAgain ? '#4F68FF' : '#A7AEBC') })
              Text('不再提醒')
                .fontSize(12)
                .fontColor(AppTheme.text('#687083'))
            }
            .padding({ left: 6, right: 2, top: 6, bottom: 2 })
            .onClick(() => { this.onToggleSuppressed(); })
          }
          .width('100%')
          .margin({ top: 10 })
        }
        .width('86%')
        .padding({ left: 22, right: 22, top: 24, bottom: 18 })
        .backgroundColor(AppTheme.background(Color.White))
        .borderRadius(22)
        .shadow({ radius: 24, color: AppTheme.shadow('#33000000'), offsetX: 0, offsetY: 8 })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppTheme.background('#73000000'))
      .zIndex(130)
      .onClick(() => {})
    }
  }

}
