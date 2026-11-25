import { DataSyncProgressPort, DataSyncProgressSnapshot } from '../../ports/data/DataSyncProgressPort';
import { DataManagerProgress } from '../../datamanager/DataManagerTypes';
import { StartupSyncProgress } from '../../ports/data/StartupSyncPort';
import { DataSyncCommandHandlers, DataSyncCommandPort, DataSyncOperationKind } from '../../ports/data/DataSyncCommandPort';
import { DataSyncLifecycleCallbacks, DataSyncLifecyclePort } from '../../ports/data/DataSyncLifecyclePort';
import { DataSyncOutcomePort, StartupOutcomeSnapshot, StartupSyncOutcomeInput,
  StartupSyncOutcomePort, ManualSyncOutcomePort, ManualSyncOutcomeSnapshot } from '../../ports/data/DataSyncOutcomePort';
import { ManualMemorySyncPort, ManualMemorySyncResult, ManualMemorySyncCallbacks } from '../../ports/data/ManualMemorySyncPort';
import { SourceReadinessPort, SourceReadinessSnapshot, QuickSyncSource, QuickSyncBindings,
  SyncRecoveryPort } from '../../ports/data/SourceReadinessPort';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';
import { SyncCancelledError } from '../../domain/data/SyncCancelledError';
import { DataManagerModelConfig } from '../../domain/data/SyncTypes';
import { SingleSourceSyncUseCase, SingleSourceSyncBindings } from '../../usecases/data/SingleSourceSyncUseCase';
import { StartupSourceActionsUseCase, StartupSourceRunBindings } from '../../usecases/data/StartupSourceActionsUseCase';
import { StartupSourcePreparation, StartupSourcePreparationUseCase } from '../../usecases/data/StartupSourcePreparationUseCase';

export interface SingleSourceOperationBindings {
  filesDir: string;
  config: () => DataManagerModelConfig;
  onProgress: (progress: DataManagerProgress) => void;
  completed: () => void;
  failed: (error: Error) => void;
}
export interface SingleSourceCoordinationBindings {
  source: QuickSyncSource;
  readCalendar: boolean;
  isCurrent: () => boolean;
  recover: () => Promise<boolean>;
  begin: () => number | null;
  bindings: (epoch: number) => SingleSourceOperationBindings;
  end: (epoch: number) => void;
}
export interface SourceSyncEntryBindings {
  source: QuickSyncSource;
  readCalendar: boolean;
  isCurrent: () => boolean;
  lifecycle: (publish: boolean) => DataSyncLifecycleCallbacks;
  started: () => void;
  bindings: (epoch: number) => SingleSourceOperationBindings;
  ended: (publish: boolean) => void;
}
export interface ManualSyncViewBindings {
  config: () => DataManagerModelConfig;
  onStage: (stage: string) => void;
  onMessage: (message: string) => void;
  onProgress: (progress: DataManagerProgress) => void;
  onSourcesRead: (calendarError: string) => void;
  ensureLogin: () => boolean;
}
export interface ManualSyncExecutionBindings extends ManualSyncViewBindings {
  filesDir: string;
  readCalendar: boolean;
  collectionOnly: boolean;
  fullCheck: boolean;
  completed: (outcome: ManualSyncOutcomeSnapshot, snapshot: DataSyncViewSnapshot) => void;
  failed: (error: Error, snapshot: DataSyncViewSnapshot) => void;
  end: () => void;
}
export interface ManualSyncCoordinationBindings {
  isCurrent: () => boolean;
  collectionOnly: boolean;
  lifecycle: (publish: boolean) => DataSyncLifecycleCallbacks;
  started: () => void;
  recoveryFailed: (error: Error) => void;
  bindings: (epoch: number, end: () => void) => ManualSyncExecutionBindings;
  ended: (publish: boolean) => void;
}
export interface StartupSyncViewBindings {
  filesDir: string;
  config: () => DataManagerModelConfig;
  aiAllowed: () => boolean;
  onStage: (stage: string) => void;
  onProgress: (progress: DataManagerProgress, start: number, span: number) => void;
  onSourceProgress: (progress: StartupSyncProgress) => void;
}
export interface StartupPreparationSnapshot {
  token: number;
  calendarUnavailable: boolean;
  hasDue: boolean;
}

export interface StartupCoordinationBindings {
  filesDir: string;
  retry: boolean;
  aiAllowed: boolean;
  isCurrent: () => boolean;
  calendarUnavailable: () => void;
  recover: () => Promise<boolean>;
  begin: () => number | null;
  run: (epoch: number, token: number) => Promise<void>;
  end: (epoch: number) => void;
}
export interface StartupSyncEntryBindings {
  filesDir: string;
  retry: boolean;
  aiAllowed: boolean;
  isCurrent: () => boolean;
  calendarUnavailable: () => void;
  lifecycle: (publish: boolean) => DataSyncLifecycleCallbacks;
  started: () => void;
  bindings: (epoch: number) => StartupSyncViewBindings;
  callbacks: () => StartupExecutionCallbacks;
  ended: (publish: boolean) => void;
}

export interface StartupExecutionCallbacks {
  completed: (outcome: StartupOutcomeSnapshot, snapshot: DataSyncViewSnapshot) => void;
  failed: (error: Error, snapshot: DataSyncViewSnapshot) => void;
}

export interface StartupProgressProjection {
  completed: number;
  total: number;
  percent: number;
  message: string;
  current: number;
  totalItems: number;
}

export interface StartupWorkProjection {
  progress: DataSyncProgressSnapshot;
  overallPercent: number;
}

export interface StartupProgressState {
  completed: number;
  total: number;
  snapshot: DataSyncProgressSnapshot;
}

export interface SyncProgressUpdate {
  operationId?: string;
  stage?: string;
  message?: string;
  percent?: number;
  current?: number;
  total?: number;
}

export interface DataSyncViewSnapshot {
  running: boolean;
  startupRunning: boolean;
  failed: boolean;
  kind: DataSyncOperationKind;
  startupCompleted: number;
  startupTotal: number;
  calendarReady: boolean;
  mailReady: boolean;
  sourcePending: string;
  progress: DataSyncProgressSnapshot;
}

export class MainDataSyncViewModel {
  private progressState: DataSyncProgressSnapshot = { operationId: '', stage: '准备', message: '准备整理数据',
    percent: 0, current: 0, total: 0 };
  private running: boolean = false;
  private startupRunning: boolean = false;
  private failed: boolean = false;
  private calendarReady: boolean = false;
  private mailReady: boolean = false;
  private sourcePending: string = '';
  private readonly commands: DataSyncCommandPort | null;
  private readonly lifecycle: DataSyncLifecyclePort | null;
  private readonly progress: DataSyncProgressPort | null;
  private readonly outcome: DataSyncOutcomePort | null;
  private readonly startupOutcome: StartupSyncOutcomePort | null;
  private readonly manualOutcome: ManualSyncOutcomePort | null;
  private readonly readiness: SourceReadinessPort | null;
  private readonly recovery: SyncRecoveryPort | null;
  private readonly singleSource: SingleSourceSyncUseCase | null;
  private readonly manualSync: ManualMemorySyncPort | null;
  private readonly startupActions: StartupSourceActionsUseCase | null;
  private readonly startupPreparation: StartupSourcePreparationUseCase | null;
  private startupPrepared: StartupSourcePreparation | null = null;
  private startupPreparationGeneration: number = 0;
  private pendingPreparation: Promise<void>[] = [];
  private readinessGeneration: number = 0;
  private quickSyncGeneration: number = 0;
  private quickSyncPending: boolean = false;
  private operationEpoch: number = 0;
  private invalidatedEpoch: number = 0;
  private invalidationGeneration: number = 0;
  private disposed: boolean = false;
  private operationKind: DataSyncOperationKind = 'manual';
  private startupCompleted: number = 0;
  private startupTotal: number = 0;
  private startupInnerPercent: number = 0;
  constructor(commands: DataSyncCommandPort | null = null, lifecycle: DataSyncLifecyclePort | null = null,
    progress: DataSyncProgressPort | null = null, outcome: DataSyncOutcomePort | null = null,
    startupOutcome: StartupSyncOutcomePort | null = null, manualOutcome: ManualSyncOutcomePort | null = null,
    readiness: SourceReadinessPort | null = null, recovery: SyncRecoveryPort | null = null,
    singleSource: SingleSourceSyncUseCase | null = null, manualSync: ManualMemorySyncPort | null = null,
    startupActions: StartupSourceActionsUseCase | null = null,
    startupPreparation: StartupSourcePreparationUseCase | null = null) {
    this.commands = commands;
    this.lifecycle = lifecycle;
    this.progress = progress;
    this.outcome = outcome;
    this.startupOutcome = startupOutcome;
    this.manualOutcome = manualOutcome;
    this.readiness = readiness;
    this.recovery = recovery;
    this.singleSource = singleSource;
    this.manualSync = manualSync;
    this.startupActions = startupActions;
    this.startupPreparation = startupPreparation;
  }

  get epoch(): number { return this.operationEpoch; }
  get kind(): DataSyncOperationKind { return this.operationKind; }
  isDisposed(): boolean { return this.disposed; }
  dispose(): void { this.disposed = true; this.invalidateReadiness(); this.invalidateCurrent(); }
  invalidateReadiness(): void {
    this.readinessGeneration++; this.quickSyncGeneration++; this.startupPreparationGeneration++; this.startupPrepared = null;
  }
  isReadinessCurrent(generation: number): boolean { return !this.disposed && generation === this.readinessGeneration; }
  async refreshReadiness(filesDir: string, isVisible: () => boolean): Promise<SourceReadinessSnapshot | null> {
    if (this.disposed || !isVisible()) return null;
    let generation = ++this.readinessGeneration;
    if (filesDir.length === 0) {
      this.calendarReady = false; this.mailReady = false;
      return { generation: generation, calendar: false, mail: false };
    }
    if (this.readiness === null) throw new Error('Source readiness port is not configured');
    let canContinue = (): boolean => this.isReadinessCurrent(generation) && isVisible();
    let readiness = this.readiness;
    let ready = await this.trackPreparation<boolean[]>((): Promise<boolean[]> => readiness.readiness(filesDir, canContinue));
    if (!canContinue()) return null;
    this.calendarReady = ready[0] === true; this.mailReady = ready[1] === true;
    return { generation: generation, calendar: this.calendarReady, mail: this.mailReady };
  }
  async runQuickSync(source: QuickSyncSource, filesDir: string, bindings: QuickSyncBindings): Promise<void> {
    if (this.disposed || this.quickSyncPending || !bindings.isVisible()) return;
    this.quickSyncPending = true;
    let generation = this.quickSyncGeneration;
    let current = (): boolean => !this.disposed && this.quickSyncGeneration === generation && bindings.isVisible();
    try {
      this.sourcePending = source;
      bindings.onPending(source);
      if (!current()) return;
      let snapshot = await this.refreshReadiness(filesDir, bindings.isVisible);
      if (!current() || snapshot === null || !this.isReadinessCurrent(snapshot.generation)) return;
      bindings.onReadiness(snapshot);
      if (!current() || !this.isReadinessCurrent(snapshot.generation)) return;
      if (!(source === 'calendar' ? snapshot.calendar : snapshot.mail)) {
        bindings.onUnavailable(source);
        return;
      }
      await bindings.run(source);
    } catch (error) {
      if (current()) throw error as Error;
    } finally {
      this.quickSyncPending = false;
      this.sourcePending = '';
      if (!this.disposed) bindings.onPending('');
    }
  }
  invalidateCurrent(): void {
    this.invalidationGeneration++; this.invalidatedEpoch = this.operationEpoch;
    if (this.lifecycle !== null && this.lifecycle.cancelCurrent !== undefined) this.lifecycle.cancelCurrent();
  }
  cancellation(epoch: number): ManagedCancellationToken | null {
    if (epoch !== this.operationEpoch || this.lifecycle === null || this.lifecycle.cancellation === undefined) return null;
    return this.lifecycle.cancellation(epoch);
  }
  resources(epoch: number): ManagedResourceRegistry | null {
    if (epoch !== this.operationEpoch || this.lifecycle === null || this.lifecycle.resources === undefined) return null;
    return this.lifecycle.resources(epoch);
  }
  async settlePrevious(): Promise<boolean> {
    if (this.disposed) return false;
    let settled = await this.settleCleanup();
    return !this.disposed && settled;
  }
  async settleCleanup(): Promise<boolean> {
    let pending = this.pendingPreparation.slice();
    let lifecycle = this.lifecycle;
    let clean = lifecycle === null || lifecycle.settlePrevious === undefined ? Promise.resolve(true) : lifecycle.settlePrevious();
    let results = await Promise.all([Promise.all(pending).then((): boolean => true), clean]);
    return results[1] && this.pendingPreparation.length === 0;
  }
  private trackPreparation<T>(start: () => Promise<T>): Promise<T> {
    let finish: () => void = (): void => {};
    let tracked = new Promise<void>((resolve: () => void): void => { finish = resolve; });
    this.pendingPreparation.push(tracked);
    tracked.then((): void => {
      this.pendingPreparation = this.pendingPreparation.filter((item: Promise<void>): boolean => item !== tracked);
    });
    try {
      let work = start();
      work.then((): void => finish(), (_error: Error): void => finish());
      return work;
    } catch (error) {
      finish();
      throw error as Error;
    }
  }
  async recoverResources(isCurrent: () => boolean): Promise<boolean> {
    if (this.disposed || !isCurrent()) return false;
    if (this.recovery === null) throw new Error('Sync recovery port is not configured');
    let epoch = this.operationEpoch;
    await this.recovery.recoverMailConnection();
    if (this.disposed || !isCurrent() || epoch !== this.operationEpoch) return false;
    let available = await this.settlePrevious();
    if (this.disposed || !isCurrent() || epoch !== this.operationEpoch) return false;
    if (!available) throw new Error('前一次同步的资源尚未释放，请稍后重试');
    return true;
  }
  operationId(): string { return this.lifecycle === null ? '' : this.lifecycle.currentOperationId(); }
  viewSnapshot(): DataSyncViewSnapshot {
    return { running: this.running, startupRunning: this.startupRunning, failed: this.failed,
      kind: this.operationKind, startupCompleted: this.startupCompleted, startupTotal: this.startupTotal,
      calendarReady: this.calendarReady, mailReady: this.mailReady, sourcePending: this.sourcePending,
      progress: this.progressSnapshot() };
  }
  setRunning(value: boolean): DataSyncViewSnapshot { this.running = value; return this.viewSnapshot(); }
  setStartupRunning(value: boolean): DataSyncViewSnapshot { this.startupRunning = value; return this.viewSnapshot(); }
  setFailed(value: boolean): DataSyncViewSnapshot { this.failed = value; return this.viewSnapshot(); }
  progressSnapshot(): DataSyncProgressSnapshot {
    let state = this.progressState;
    return { operationId: state.operationId, stage: state.stage, message: state.message,
      percent: state.percent, current: state.current, total: state.total };
  }
  resetProgress(stage: string, message: string): DataSyncProgressSnapshot {
    this.failed = false;
    this.startupCompleted = 0;
    this.startupTotal = 0;
    this.startupInnerPercent = 0;
    this.progressState = { operationId: this.operationId(), stage: stage, message: message,
      percent: 0, current: 0, total: 0 };
    return this.progressSnapshot();
  }
  updateProgress(update: SyncProgressUpdate): DataSyncProgressSnapshot {
    let state = this.progressState;
    this.progressState = { operationId: update.operationId ?? state.operationId, stage: update.stage ?? state.stage,
      message: update.message ?? state.message, percent: update.percent ?? state.percent,
      current: update.current ?? state.current, total: update.total ?? state.total };
    return this.progressSnapshot();
  }
  updateOperationProgress(epoch: number, update: SyncProgressUpdate): DataSyncProgressSnapshot | null {
    return this.acceptsProgress(epoch) ? this.updateProgress(update) : null;
  }
  acceptsProgress(epoch: number): boolean {
    return !this.disposed && this.lifecycle !== null && epoch === this.operationEpoch &&
      epoch !== this.invalidatedEpoch && this.lifecycle.isActive(epoch);
  }

  async coordinateSourceSync(options: SourceSyncEntryBindings): Promise<boolean> {
    let mail = options.source === 'mail';
    return await this.coordinateSingleSource({ source: options.source, readCalendar: options.readCalendar,
      isCurrent: options.isCurrent,
      recover: (): Promise<boolean> => this.recoverResources((): boolean => options.isCurrent() && !this.running),
      begin: (): number | null => {
        let epoch = this.begin(options.source, mail ? '读取邮件' : options.readCalendar ? '读取日历' : '分析日历',
          mail ? '正在连接邮箱，读取近三天邮件' : options.readCalendar ? '正在读取已授权的日历安排' : '正在检查日历记忆变化',
          options.lifecycle(true));
        return epoch;
      },
      bindings: (epoch: number): SingleSourceOperationBindings => {
        options.started();
        return options.bindings(epoch);
      },
      end: (epoch: number): void => {
        let publish = options.isCurrent() && this.acceptsProgress(epoch);
        let failure = publish && this.failed ? new Error('sync_failed') : undefined;
        options.ended(this.end(epoch, options.lifecycle(publish), failure) && publish);
      }
    });
  }

  async coordinateSingleSource(options: SingleSourceCoordinationBindings): Promise<boolean> {
    if (this.disposed || !options.isCurrent()) return false;
    if (!await options.recover() || this.disposed || !options.isCurrent()) return false;
    let epoch = options.begin();
    if (epoch === null) throw new Error('正在处理其他数据，请稍候');
    let completed = false;
    try {
      if (!this.disposed && options.isCurrent()) {
        completed = await this.runSingleSource(epoch, options.source, options.readCalendar, options.bindings(epoch));
      }
    }
    finally { options.end(epoch); }
    return completed && !this.disposed && options.isCurrent();
  }

  async runSingleSource(epoch: number, source: QuickSyncSource, readCalendar: boolean,
    bindings: SingleSourceOperationBindings): Promise<boolean> {
    try {
      if (!this.acceptsProgress(epoch)) return false;
      if (this.singleSource === null) throw new Error('Single source sync is not configured');
      let operation: SingleSourceSyncBindings = {
        filesDir: bindings.filesDir, cancellation: this.cancellation(epoch) ?? undefined,
        parentResources: this.resources(epoch) ?? undefined, config: bindings.config,
        canContinue: (): boolean => this.acceptsProgress(epoch), onProgress: bindings.onProgress
      };
      if (source === 'mail') await this.singleSource.mail(operation);
      else await this.singleSource.calendar(readCalendar, operation);
      if (!this.acceptsProgress(epoch)) return false;
      bindings.completed();
      return true;
    } catch (error) {
      if (error instanceof SyncCancelledError || !this.acceptsProgress(epoch)) return false;
      bindings.failed(error as Error);
      throw error as Error;
    }
  }

  async coordinateManualSync(options: ManualSyncCoordinationBindings): Promise<boolean> {
    if (this.disposed || this.running || !options.isCurrent()) return false;
    try {
      if (!await this.recoverResources((): boolean => options.isCurrent() && !this.running)) return false;
    } catch (error) {
      if (!this.disposed && options.isCurrent()) options.recoveryFailed(error as Error);
      return false;
    }
    if (this.disposed || this.running || !options.isCurrent()) return false;
    let startedEpoch = this.begin(options.collectionOnly ? 'collection' : 'manual', '同步个人记忆', '', options.lifecycle(true));
    if (startedEpoch === null) return false;
    const epoch: number = startedEpoch;
    let ended = false;
    let finish = (): void => {
      if (ended) return;
      ended = true;
      let publish = options.isCurrent() && this.acceptsProgress(epoch);
      let failure = publish && this.failed ? new Error('sync_failed') : undefined;
      let completed = this.end(epoch, options.lifecycle(publish), failure) && publish;
      options.ended(completed);
    };
    try {
      options.started();
      if (this.disposed || !options.isCurrent()) return false;
      let result = await this.executeManualSync(epoch, options.bindings(epoch, finish));
      return result && !this.disposed && options.isCurrent();
    } finally { finish(); }
  }

  async runManualSync(epoch: number, filesDir: string, readCalendar: boolean, collectionOnly: boolean,
    fullCheck: boolean, bindings: ManualSyncViewBindings): Promise<ManualSyncOutcomeSnapshot | null> {
    if (!this.acceptsProgress(epoch)) return null;
    if (this.manualSync === null) throw new Error('Manual memory sync is not configured');
    let callbacks: ManualMemorySyncCallbacks = {
      cancellation: this.cancellation(epoch) ?? undefined, parentResources: this.resources(epoch) ?? undefined,
      canContinue: (): boolean => this.acceptsProgress(epoch), config: bindings.config,
      onStage: (stage: string): void => { if (this.acceptsProgress(epoch)) bindings.onStage(stage); },
      onMessage: (message: string): void => { if (this.acceptsProgress(epoch)) bindings.onMessage(message); },
      onProgress: (progress: DataManagerProgress): void => { if (this.acceptsProgress(epoch)) bindings.onProgress(progress); },
      onSourcesRead: (error: string): void => { if (this.acceptsProgress(epoch)) bindings.onSourcesRead(error); },
      ensureLogin: bindings.ensureLogin
    };
    let result = await this.manualSync.run(filesDir, readCalendar, collectionOnly, fullCheck, callbacks);
    return this.projectManualOutcome(epoch, result);
  }

  async executeManualSync(epoch: number, bindings: ManualSyncExecutionBindings): Promise<boolean> {
    try {
      let outcome: ManualSyncOutcomeSnapshot | null;
      try {
        outcome = await this.runManualSync(epoch, bindings.filesDir, bindings.readCalendar,
          bindings.collectionOnly, bindings.fullCheck, bindings);
      } catch (error) {
        if (error instanceof SyncCancelledError || !this.acceptsProgress(epoch)) return false;
        let failure = error as Error;
        let snapshot = this.recordManualFailure(epoch, failure.message || '');
        if (snapshot !== null) bindings.failed(failure, snapshot);
        return false;
      }
      if (outcome === null) return false;
      let snapshot = this.commitManualOutcome(epoch, outcome);
      if (snapshot === null) return false;
      bindings.completed(outcome, snapshot);
      return this.acceptsProgress(epoch) && outcome.success;
    } finally {
      bindings.end();
    }
  }

  async prepareStartupSync(filesDir: string, retry: boolean, aiAllowed: boolean,
    isCurrent: () => boolean): Promise<StartupPreparationSnapshot | null> {
    let generation = ++this.startupPreparationGeneration;
    this.startupPrepared = null;
    if (this.startupPreparation === null) throw new Error('Startup preparation is not configured');
    let current = (): boolean => !this.disposed && generation === this.startupPreparationGeneration && isCurrent();
    let useCase = this.startupPreparation;
    let preparation = await this.trackPreparation<StartupSourcePreparation | null>(
      (): Promise<StartupSourcePreparation | null> => useCase.prepare(filesDir, retry, aiAllowed, current));
    if (preparation === null || !current() || (!retry && !preparation.scheduler.isEnabled())) return null;
    this.startupPrepared = preparation;
    return { token: generation, calendarUnavailable: preparation.calendarUnavailable, hasDue: preparation.hasDue };
  }

  async startStartupSync(options: StartupSyncEntryBindings): Promise<void> {
    if (this.disposed || this.running || (!options.retry && this.failed) || !options.isCurrent()) return;
    let readinessEpoch = this.operationEpoch;
    let canPrepare = (): boolean => !this.disposed && !this.running && this.operationEpoch === readinessEpoch &&
      options.isCurrent();
    await this.coordinateStartupSync({ filesDir: options.filesDir, retry: options.retry, aiAllowed: options.aiAllowed,
      isCurrent: canPrepare, calendarUnavailable: options.calendarUnavailable,
      recover: (): Promise<boolean> => this.recoverResources(canPrepare),
      begin: (): number | null => this.begin(options.retry ? 'startup-retry' : 'startup',
        options.retry ? '重试未完成的来源' : '每日自动更新', '仅处理已开启的邮件、日历和新增聊天', options.lifecycle(true)),
      run: async (epoch: number, token: number): Promise<void> => {
        options.started();
        if (!this.disposed && options.isCurrent()) {
          await this.executeStartupSync(epoch, token, options.retry, options.bindings(epoch), options.callbacks());
        }
      },
      end: (epoch: number): void => {
        let publish = options.isCurrent() && this.acceptsProgress(epoch);
        let failure = publish && this.failed ? new Error('sync_failed') : undefined;
        options.ended(this.end(epoch, options.lifecycle(publish), failure) && publish);
      }
    });
  }

  async coordinateStartupSync(bindings: StartupCoordinationBindings): Promise<void> {
    if (!bindings.isCurrent()) return;
    let preparation = await this.prepareStartupSync(bindings.filesDir, bindings.retry, bindings.aiAllowed,
      bindings.isCurrent);
    if (preparation === null || !bindings.isCurrent()) return;
    if (preparation.calendarUnavailable) bindings.calendarUnavailable();
    if (!preparation.hasDue || !bindings.isCurrent()) return;
    if (!await bindings.recover() || !bindings.isCurrent()) return;
    let epoch = bindings.begin();
    if (epoch === null) return;
    try {
      if (!this.disposed) await bindings.run(epoch, preparation.token);
    } finally { bindings.end(epoch); }
  }

  async runStartupSync(epoch: number, token: number, retry: boolean,
    bindings: StartupSyncViewBindings): Promise<StartupOutcomeSnapshot | null> {
    if (!this.acceptsProgress(epoch)) return null;
    if (this.startupActions === null) throw new Error('Startup source actions are not configured');
    let preparation = this.startupPrepared;
    if (preparation === null || token !== this.startupPreparationGeneration) return null;
    this.startupPrepared = null;
    let operation: StartupSourceRunBindings = {
      filesDir: bindings.filesDir, cancellation: this.cancellation(epoch) ?? undefined,
      parentResources: this.resources(epoch) ?? undefined, config: bindings.config, aiAllowed: bindings.aiAllowed,
      canContinue: (): boolean => this.acceptsProgress(epoch),
      onStage: (stage: string): void => { if (this.acceptsProgress(epoch)) bindings.onStage(stage); },
      onProgress: (progress: DataManagerProgress, start: number, span: number): void => {
        if (this.acceptsProgress(epoch)) bindings.onProgress(progress, start, span);
      },
      onSourceProgress: (progress: StartupSyncProgress): void => {
        if (this.acceptsProgress(epoch)) bindings.onSourceProgress(progress);
      }
    };
    let execution = await this.startupActions.run(preparation, retry, operation);
    return this.projectStartupOutcome(epoch, { updated: execution.result.updated, failed: execution.result.failed },
      retry, execution.enabled);
  }

  async executeStartupSync(epoch: number, token: number, retry: boolean, bindings: StartupSyncViewBindings,
    callbacks: StartupExecutionCallbacks): Promise<void> {
    let outcome: StartupOutcomeSnapshot | null;
    try {
      outcome = await this.runStartupSync(epoch, token, retry, bindings);
    } catch (error) {
      if (error instanceof SyncCancelledError || !this.acceptsProgress(epoch)) return;
      let failure = error as Error;
      let snapshot = this.recordStartupFailure(epoch, failure.message);
      if (snapshot !== null) callbacks.failed(failure, snapshot);
      return;
    }
    if (outcome === null) return;
    let snapshot = this.commitStartupOutcome(epoch, outcome);
    if (snapshot !== null) callbacks.completed(outcome, snapshot);
  }

  projectProgress(epoch: number, progress: DataManagerProgress, start: number = 0,
    span: number = 100): DataSyncProgressSnapshot | null {
    if (!this.acceptsProgress(epoch)) return null;
    if (this.progress === null) throw new Error('Sync progress port is not configured');
    return this.progress.project(progress, start, span, this.operationId());
  }

  begin(kind: DataSyncOperationKind, title: string, message: string, callbacks: DataSyncLifecycleCallbacks): number | null {
    if (this.disposed) return null;
    if (this.lifecycle === null) throw new Error('Sync lifecycle port is not configured');
    let invalidation = this.invalidationGeneration;
    let epoch = this.lifecycle.begin(kind, title, message, callbacks);
    if (epoch === null) return null;
    this.operationEpoch = epoch;
    this.invalidatedEpoch = invalidation === this.invalidationGeneration ? 0 : epoch;
    this.operationKind = kind;
    this.startupCompleted = 0;
    this.startupTotal = 0;
    this.startupInnerPercent = 0;
    return epoch;
  }

  end(epoch: number, callbacks: DataSyncLifecycleCallbacks, failure?: Error): boolean {
    if (this.lifecycle === null) throw new Error('Sync lifecycle port is not configured');
    return this.lifecycle.end(epoch, callbacks, failure);
  }

  async retry(kind: DataSyncOperationKind, handlers: DataSyncCommandHandlers): Promise<void> {
    if (this.commands === null) throw new Error('Sync command port is not configured');
    await this.commands.retry(kind, handlers);
  }

  async retryLast(handlers: DataSyncCommandHandlers): Promise<void> {
    await this.retry(this.operationKind, handlers);
  }

  sourceError(calendarError: string, mailError: string): string {
    if (this.outcome === null) throw new Error('Sync outcome port is not configured');
    return this.outcome.sourceError(calendarError, mailError);
  }

  projectStartupOutcome(epoch: number, result: StartupSyncOutcomeInput, retry: boolean,
    enabled: boolean): StartupOutcomeSnapshot | null {
    if (!this.acceptsProgress(epoch)) return null;
    if (this.startupOutcome === null) throw new Error('Startup outcome port is not configured');
    return this.startupOutcome.project(result, retry, enabled);
  }

  commitStartupOutcome(epoch: number, outcome: StartupOutcomeSnapshot): DataSyncViewSnapshot | null {
    if (!this.acceptsProgress(epoch)) return null;
    this.failed = outcome.failed;
    this.updateProgress({ stage: outcome.stage, message: outcome.message,
      percent: outcome.failed ? this.progressState.percent : outcome.percent });
    return this.viewSnapshot();
  }

  recordStartupFailure(epoch: number, message: string): DataSyncViewSnapshot | null {
    if (!this.acceptsProgress(epoch)) return null;
    this.failed = true;
    this.updateProgress({ stage: '来源处理未完成', message: message });
    return this.viewSnapshot();
  }

  projectManualOutcome(epoch: number, result: ManualMemorySyncResult): ManualSyncOutcomeSnapshot | null {
    if (!this.acceptsProgress(epoch)) return null;
    if (this.manualOutcome === null) throw new Error('Manual sync outcome port is not configured');
    return this.manualOutcome.project(result);
  }

  commitManualOutcome(epoch: number, outcome: ManualSyncOutcomeSnapshot): DataSyncViewSnapshot | null {
    if (!this.acceptsProgress(epoch)) return null;
    this.failed = outcome.failed;
    this.updateProgress({ stage: outcome.stage, message: outcome.message,
      percent: outcome.percent >= 0 ? outcome.percent : this.progressState.percent });
    return this.viewSnapshot();
  }

  recordManualFailure(epoch: number, message: string): DataSyncViewSnapshot | null {
    if (!this.acceptsProgress(epoch)) return null;
    this.failed = true;
    this.updateProgress({ stage: '同步失败', message: message.length > 0 ? message : '同步遇到异常，请稍后重试' });
    return this.viewSnapshot();
  }

  project(snapshot: DataSyncProgressSnapshot, messageOverride: string = ''): DataSyncProgressSnapshot {
    return {
      operationId: snapshot.operationId, stage: snapshot.stage,
      message: messageOverride.length > 0 ? messageOverride : snapshot.message,
      percent: snapshot.percent, current: snapshot.current, total: snapshot.total
    };
  }

  startup(progress: StartupSyncProgress, sourceName: string): StartupProgressProjection {
    let total = Math.max(1, progress.total);
    return {
      completed: progress.completed, total: progress.total,
      percent: 100 * progress.completed / total,
      message: progress.finished ? '' : '正在准备' + sourceName + '更新',
      current: 0, totalItems: 0
    };
  }

  updateStartupProgress(epoch: number, progress: StartupSyncProgress, sourceName: string): StartupProgressProjection | null {
    if (!this.acceptsProgress(epoch)) return null;
    let projection = this.startup(progress, sourceName);
    if (projection.completed < this.startupCompleted) return null;
    if (projection.completed > this.startupCompleted) this.startupInnerPercent = 0;
    this.startupCompleted = projection.completed;
    this.startupTotal = projection.total;
    projection.percent = 100 * (this.startupCompleted + this.startupInnerPercent / 100) /
      Math.max(1, this.startupTotal);
    return projection;
  }

  updateStartupWork(epoch: number, progress: DataManagerProgress, start: number, span: number): StartupWorkProjection | null {
    let snapshot = this.projectProgress(epoch, progress, start, span);
    if (snapshot === null) return null;
    this.startupInnerPercent = Math.max(this.startupInnerPercent, snapshot.percent);
    return { progress: snapshot, overallPercent: 100 * (this.startupCompleted + this.startupInnerPercent / 100) /
      Math.max(1, this.startupTotal) };
  }

  recordStartupProgress(epoch: number, progress: StartupSyncProgress): StartupProgressState | null {
    let sourceName = progress.source === 'mail' ? '邮件' : progress.source === 'calendar' ? '日历' : '新增聊天';
    let projection = this.updateStartupProgress(epoch, progress, sourceName);
    if (projection === null) return null;
    let snapshot = progress.finished ? this.updateProgress({ percent: projection.percent }) :
      this.updateProgress({ percent: projection.percent, current: projection.current, total: projection.totalItems,
        message: projection.message });
    return { completed: projection.completed, total: projection.total, snapshot: snapshot };
  }

  recordStartupWork(epoch: number, progress: DataManagerProgress, start: number, span: number,
    startupEnabled: boolean): DataSyncProgressSnapshot | null {
    let projection = this.updateStartupWork(epoch, progress, start, span);
    if (projection === null) return null;
    let value = projection.progress;
    return this.updateProgress({ operationId: value.operationId, stage: value.stage,
      message: this.operationKind !== 'startup' || startupEnabled ? value.message : '已关闭自动更新，当前项完成后停止。',
      current: value.current, total: value.total, percent: projection.overallPercent });
  }
}
