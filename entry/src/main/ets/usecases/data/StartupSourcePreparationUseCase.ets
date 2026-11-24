import { SourceSyncPort } from '../../ports/data/SourceSyncPort';
import { StartupSourceSelection, StartupSyncPort } from '../../ports/data/StartupSyncPort';
import { WallClockPort } from '../../ports/platform/WallClockPort';

export interface StartupSourcePreparation {
  scheduler: StartupSyncPort;
  selection: StartupSourceSelection;
  calendarReady: boolean;
  calendarUnavailable: boolean;
  hasDue: boolean;
}

export class StartupSourcePreparationUseCase {
  private readonly sources: SourceSyncPort;
  private readonly clock: WallClockPort;
  constructor(sources: SourceSyncPort, clock: WallClockPort) { this.sources = sources; this.clock = clock; }

  async prepare(filesDir: string, retry: boolean, aiAllowed: boolean,
    canContinue: () => boolean): Promise<StartupSourcePreparation | null> {
    if (!canContinue() || this.sources.isMailBusy()) return null;
    let scheduler = this.sources.startupScheduler(filesDir);
    if (!retry && !scheduler.isEnabled()) return null;
    let mail = this.sources.mailConfiguration(filesDir);
    let calendarConfigured = this.sources.calendarEnabled(filesDir);
    let candidates: StartupSourceSelection = { mail: mail.enabled && (!mail.aiAllowed || aiAllowed),
      calendar: calendarConfigured, chat: aiAllowed };
    let due = scheduler.pendingSelection(candidates, this.clock.nowMs(), retry);
    if (!due.mail && !due.calendar && !due.chat) return null;
    let readiness = await this.sources.readiness(filesDir, canContinue);
    if (!canContinue() || (!retry && !scheduler.isEnabled())) return null;
    let calendarReady = calendarConfigured && readiness[0] === true;
    let selection: StartupSourceSelection = { mail: due.mail && readiness[1] === true,
      calendar: due.calendar && calendarReady, chat: due.chat };
    return { scheduler: scheduler, selection: selection, calendarReady: calendarReady,
      calendarUnavailable: calendarConfigured && !calendarReady,
      hasDue: scheduler.hasDue(selection, this.clock.nowMs(), retry) };
  }
}
