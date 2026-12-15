import { AppTheme } from '../../utils/AppTheme';
import { TRAVEL_TASK_PHASES, travelPhaseLabel } from '../../domain/travel/TravelTask';
import type { TravelTaskPhase } from '../../domain/travel/TravelTask';

@Component
export struct TravelPhaseProgress {
  @Prop phase: TravelTaskPhase = 'research';
  @Prop running: boolean = false;

  build() {
    Column({ space: 6 }) {
      ForEach(TRAVEL_TASK_PHASES, (step: TravelTaskPhase, index: number) => {
        Row({ space: 8 }) {
          if (this.running && step === this.phase) {
            LoadingProgress().width(18).height(18).color(AppTheme.text('#4F68FF'))
          } else {
            Progress({ value: this.running && index < TRAVEL_TASK_PHASES.indexOf(this.phase) ? 100 : 0,
              total: 100, type: ProgressType.Ring })
              .width(18).height(18).color(AppTheme.text('#4F68FF'))
          }
          Text(travelPhaseLabel(step)).fontSize(13)
            .fontColor(AppTheme.text(this.running && step === this.phase ? '#3730A3' : '#4B5563'))
        }.width('100%')
      }, (step: TravelTaskPhase): string => step)
    }.width('100%')
  }
}
