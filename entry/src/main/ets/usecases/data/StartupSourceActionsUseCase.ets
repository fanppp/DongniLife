import { DataManagerModelConfig, DataManagerProgress } from '../../domain/data/SyncTypes';
import { SyncCancelledError } from '../../domain/data/SyncCancelledError';
import { SourceSyncPort } from '../../ports/data/SourceSyncPort';
import { SourceMemoryRefreshPort } from '../../ports/data/SourceMemoryRefreshPort';
import { StartupSourceActions, StartupSourceSelection, StartupSyncProgress, StartupSyncResult } from '../../ports/data/StartupSyncPort';
import { WallClockPort } from '../../ports/platform/WallClockPort';
import { StartupSourcePreparation } from './StartupSourcePreparationUseCase';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';

export interface StartupSourceRunBindings {
  filesDir: string;
  cancellation?: ManagedCancellationToken;
  parentResources?: ManagedResourceRegistry;
  config: () => DataManagerModelConfig;
  aiAllowed: () => boolean;
  canContinue: () => boolean;
  onStage: (stage: string) => void;
  onProgress: (progress: DataManagerProgress, start: number, span: number) => void;
  onSourceProgress: (progress: StartupSyncProgress) => void;
}

export interface StartupSourceRunResult {
  result: StartupSyncResult;
  enabled: boolean;
}

export interface StartupSourceActionBindings {
  filesDir: string;
  cancellation?: ManagedCancellationToken;
  parentResources?: ManagedResourceRegistry;
  selection: StartupSourceSelection;
  calendarReady: boolean;
  config: () => DataManagerModelConfig;
  aiAllowed: () => boolean;
  canContinue: () => boolean;
  onStage: (stage: string) => void;
  onProgress: (progress: DataManagerProgress, start: number, span: number) => void;
}

export class StartupSourceActionsUseCase {
  private readonly sources: SourceSyncPort;
  private readonly memory: SourceMemoryRefreshPort;
  private readonly clock: WallClockPort;
  constructor(sources: SourceSyncPort, memory: SourceMemoryRefreshPort, clock: WallClockPort) {
    this.sources = sources;
    this.memory = memory;
    this.clock = clock;
  }

  async run(preparation: StartupSourcePreparation, retry: boolean,
    bindings: StartupSourceRunBindings): Promise<StartupSourceRunResult> {
    if (!bindings.canContinue()) throw new SyncCancelledError();
    let actions = this.build({ filesDir: bindings.filesDir, selection: preparation.selection,
      calendarReady: preparation.calendarReady, config: bindings.config, aiAllowed: bindings.aiAllowed,
      cancellation: bindings.cancellation, parentResources: bindings.parentResources, canContinue: bindings.canContinue,
      onStage: bindings.onStage, onProgress: bindings.onProgress });
    let result = await preparation.scheduler.run(preparation.selection, actions, this.clock.nowMs(),
      (progress: StartupSyncProgress): void => { if (bindings.canContinue()) bindings.onSourceProgress(progress); },
      retry, bindings.canContinue);
    if (!bindings.canContinue()) throw new SyncCancelledError();
    return { result: result, enabled: preparation.scheduler.isEnabled() };
  }

  build(bindings: StartupSourceActionBindings): StartupSourceActions {
    let check = (): void => { if (!bindings.canContinue()) throw new SyncCancelledError(); };
    let progress = (value: DataManagerProgress, start: number = 0, span: number = 100): void => {
      if (bindings.canContinue()) bindings.onProgress(value, start, span);
    };
    return {
      mail: async (): Promise<void> => {
        check(); bindings.onStage('自动更新邮件');
        check();
        let result = await this.sources.executeMail(bindings.filesDir, bindings.config(), (_message: string): void => {},
          (value: DataManagerProgress): void => { progress(value); }, bindings.cancellation, bindings.canContinue, bindings.parentResources);
        check();
        if (!result.ok) throw new Error(result.error);
      },
      calendar: async (): Promise<void> => {
        check(); bindings.onStage('自动更新日历');
        check();
        let inlineMemory = bindings.aiAllowed() && !bindings.selection.chat;
        let result = await this.sources.executeCalendarRead(bindings.filesDir,
          (value: DataManagerProgress): void => { progress(value, 0, inlineMemory ? 25 : 100); }, bindings.canContinue);
        check();
        if (!result.ok) throw new Error(result.error);
        if (inlineMemory && bindings.aiAllowed()) {
          await this.memory.refresh(bindings.config(), false, true,
            (value: DataManagerProgress): void => { progress(value, 25, 75); }, bindings.canContinue);
          check();
        }
      },
      chat: async (): Promise<void> => {
        check(); bindings.onStage('自动更新聊天');
        check();
        if (!bindings.aiAllowed()) throw new Error('请登录后同步聊天');
        await this.memory.refresh(bindings.config(), true, bindings.calendarReady,
          (value: DataManagerProgress): void => { progress(value); }, bindings.canContinue);
        check();
      }
    };
  }
}
