import { AppHeader } from '../../components/AppHeader';
import { TravelPlanningBridge } from '../../adapters/agent/TravelPlanningBridge';
import { TRAVEL_PLAN_CHANGE_KEY } from '../../ports/travel/TravelPlanPort';
import { TravelChatEntry } from '../../services/travel/TravelChatEntry';
import type { TravelView } from '../../domain/travel/TravelPlanningService';
import { travelTaskActive } from '../../domain/travel/TravelTask';
import { TravelPhaseProgress } from './TravelPhaseProgress';
import { AppTheme } from '../../utils/AppTheme';

interface TravelProgressParams {
  taskId?: string;
}

@Entry
@Component
struct TravelProgressPage {
  @StorageLink(TRAVEL_PLAN_CHANGE_KEY) @Watch('reload') private changeRevision: number = 0;
  @State private view: TravelView | null = null;
  @State private busy: boolean = false;
  private taskId: string = '';
  private readRevision: number = 0;

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as TravelProgressParams;
    this.taskId = params?.taskId ?? '';
    this.reload();
  }

  aboutToDisappear(): void {
    this.readRevision++;
  }

  private reload(): void {
    const service = TravelPlanningBridge.current();
    const revision = ++this.readRevision;
    if (service === null || this.taskId.length === 0) {
      this.view = { ok: false, action: 'error', message: '暂时无法读取这个规划任务' };
      return;
    }
    void service.readTravelTask(this.taskId, 0, { sessionId: '' }).then((view: TravelView): void => {
      if (revision === this.readRevision) this.view = view;
    });
  }

  private async changeTask(retry: boolean): Promise<void> {
    const service = TravelPlanningBridge.current();
    if (service === null || this.busy) return;
    this.busy = true;
    try {
      this.view = retry ? await service.retryTravelTask(this.taskId, { sessionId: '' }) :
        await service.cancelTravelTask(this.taskId, { sessionId: '' });
    } finally {
      this.busy = false;
      this.reload();
    }
  }

  build() {
    Column() {
      AppHeader({ title: '攻略进度', showBackButton: true,
        onBackClick: (): void => { this.getUIContext().getRouter().back(); } })
      Scroll() {
        Column({ space: 14 }) {
          Text(this.view?.card?.title ?? this.view?.message ?? '正在读取进度')
            .fontSize(22).fontWeight(FontWeight.Bold).fontColor(AppTheme.text('#11182F'))
          if (this.view?.card?.text && !this.view?.task) {
            Text(this.view?.card?.text).fontSize(15).lineHeight(23)
          }
          if (this.view?.task && travelTaskActive(this.view.task.state)) {
            TravelPhaseProgress({ phase: this.view.task.phase, running: this.view.task.state === 'running' })
            Button('取消规划').enabled(!this.busy).onClick((): void => { void this.changeTask(false); })
          } else if (this.view?.task?.state === 'failed' || this.view?.task?.state === 'cancelled') {
            Text(this.view?.message ?? '')
            Button('重试规划').enabled(!this.busy).onClick((): void => { void this.changeTask(true); })
          } else if (this.view?.task?.state === 'waiting_input' && this.view?.brief) {
            Text(this.view?.message ?? '')
            Button('补充需求').onClick((): void => {
              const briefId = this.view?.brief?.id ?? '';
              this.getUIContext().getRouter().back();
              if (briefId.length > 0) TravelChatEntry.continueBrief(briefId);
            })
          } else if (this.view?.plan) {
            Button('查看攻略').onClick((): void => {
              const planId = this.view?.plan?.id ?? '';
              void this.getUIContext().getRouter().pushUrl({ url: 'pages/travel/TravelPlanPage', params: { planId: planId } });
            })
          }
        }.width('92%').padding(18).margin({ top: 12 }).alignItems(HorizontalAlign.Start)
          .borderRadius(18).backgroundColor(AppTheme.background(Color.White))
      }.layoutWeight(1).width('100%')
    }.width('100%').height('100%').backgroundColor(AppTheme.background('#F7FAFE'))
  }
}
