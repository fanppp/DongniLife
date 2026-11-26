import { RecommendationPort } from '../../ports/recommend/RecommendationPort';
import { RecommendationCoordinatorPort } from '../../ports/recommend/RecommendationCoordinatorPort';
import { RecTrigger } from '../../recommend/RecTypes';
import { RecPoolItem } from '../../recommend/RecTypes';
import { ManagedOperation, ManagedResourceAlertPort } from '../../agent-core/runtime/OperationLifecycle';

export interface RecommendationCoordinatorCallbacks {
  setRefreshing(value: boolean): void;
  setItems(items: RecPoolItem[]): void;
  buildTriggers(now: Date): RecTrigger[];
  runProbe(service: RecommendationPort, canContinue: () => boolean, operation: ManagedOperation<void>): Promise<void>;
  logError(scope: string, error: Error): void;
}

export class RecommendationCoordinatorBindings implements RecommendationCoordinatorCallbacks {
  private readonly refreshing: (value: boolean) => void;
  private readonly items: (value: RecPoolItem[]) => void;
  private readonly triggers: (now: Date) => RecTrigger[];
  private readonly probe: (service: RecommendationPort, canContinue: () => boolean, operation: ManagedOperation<void>) => Promise<void>;
  private readonly error: (scope: string, error: Error) => void;

  constructor(refreshing: (value: boolean) => void, items: (value: RecPoolItem[]) => void,
    triggers: (now: Date) => RecTrigger[], probe: (service: RecommendationPort, canContinue: () => boolean, operation: ManagedOperation<void>) => Promise<void>,
    error: (scope: string, error: Error) => void) {
    this.refreshing = refreshing;
    this.items = items;
    this.triggers = triggers;
    this.probe = probe;
    this.error = error;
  }
  setRefreshing(value: boolean): void { this.refreshing(value); }
  setItems(value: RecPoolItem[]): void { this.items(value); }
  buildTriggers(now: Date): RecTrigger[] { return this.triggers(now); }
  runProbe(service: RecommendationPort, canContinue: () => boolean, operation: ManagedOperation<void>): Promise<void> { return this.probe(service, canContinue, operation); }
  logError(scope: string, error: Error): void { this.error(scope, error); }
}

export class RecommendationCoordinatorService extends RecommendationCoordinatorPort {
  private inFlight: boolean = false;
  private inFlightGeneration: number = 0;
  private disposed: boolean = false;
  private generation: number = 0;
  private refreshPending: boolean = false;
  private activeOperation: ManagedOperation<void> | null = null;
  private pendingWork: Promise<void>[] = [];
  private static sequence: number = 0;
  private readonly alerts: ManagedResourceAlertPort | null;

  private readonly service: RecommendationPort;
  private readonly callbacks: RecommendationCoordinatorCallbacks;

  constructor(service: RecommendationPort, callbacks: RecommendationCoordinatorCallbacks, alerts: ManagedResourceAlertPort | null = null) {
    super();
    this.service = service;
    this.callbacks = callbacks;
    this.alerts = alerts;
  }

  refresh(): Promise<void> { return this.track(this.refreshWork()); }

  private track(work: Promise<void>): Promise<void> {
    let tracked = work.then((): void => {}, (_error: Error): void => {});
    this.pendingWork.push(tracked);
    tracked.then((): void => {
      this.pendingWork = this.pendingWork.filter((item: Promise<void>): boolean => item !== tracked);
    });
    return work;
  }

  async settleCleanup(): Promise<boolean> {
    let pending = this.pendingWork.slice();
    await Promise.all(pending);
    let operation = this.activeOperation;
    if (operation !== null) {
      await operation.whenTerminal();
      if (operation.resources.activeCount() > 0) return false;
    }
    return this.pendingWork.length === 0 && this.activeOperation === null;
  }

  private async refreshWork(): Promise<void> {
    if (this.disposed) return;
    if (this.inFlight) {
      if (this.inFlightGeneration !== this.generation) this.refreshPending = true;
      return;
    }
    this.inFlight = true;
    let id = 'recommendation-' + Date.now().toString() + '-' + (++RecommendationCoordinatorService.sequence).toString();
    let operation = new ManagedOperation<void>(id, id, null, this.alerts);
    this.activeOperation = operation;
    operation.start();
    let failure: Error | null = null;
    let generation = this.generation;
    this.inFlightGeneration = generation;
    try {
      this.publishRefreshing(true);
      if (!this.isCurrent(generation)) return;
      let triggers = this.callbacks.buildTriggers(new Date());
      for (let i = 0; i < triggers.length && this.isCurrent(generation); i++) {
        await this.service.onTrigger(triggers[i], (): boolean => this.isCurrent(generation));
      }
      if (!this.isCurrent(generation)) return;
      this.publishItems();
      if (!this.isCurrent(generation)) return;
      await this.callbacks.runProbe(this.service, (): boolean => this.isCurrent(generation), operation);
      if (this.isCurrent(generation)) this.publishItems();
    } catch (e) {
      failure = e as Error;
      if (this.isCurrent(generation)) this.logError('recommendation refresh failed', failure);
    } finally {
      if (operation.state === 'running') {
        if (failure === null) await operation.finishSuccess(undefined);
        else await operation.finishFailure(failure);
      }
      await operation.whenTerminal();
      if (operation.resources.activeCount() > 0) {
        operation.resources.onActiveCountAtMost(0, (): void => { this.finishRefresh(operation, generation); });
        return;
      }
      this.finishRefresh(operation, generation);
    }
  }

  private finishRefresh(operation: ManagedOperation<void>, generation: number): void {
    if (this.activeOperation !== operation) return;
    this.activeOperation = null;
    this.inFlight = false;
    if (this.isCurrent(generation)) this.publishRefreshing(false);
    if (!this.disposed && this.refreshPending) {
      this.refreshPending = false;
      this.refresh();
    }
  }

  historyItems(): RecPoolItem[] { return this.service.historyItems === undefined ? [] : this.service.historyItems(); }
  recordFeedback(poolItemId: string, kind: string): Promise<void> {
    if (this.disposed) return Promise.resolve();
    let generation = this.generation;
    return this.track(Promise.resolve().then(async (): Promise<void> => {
      if (!this.isCurrent(generation)) return;
      await this.service.recordFeedback(poolItemId, kind);
      if (this.isCurrent(generation)) this.publishItems();
    }).catch((e: Error): void => {
      if (this.isCurrent(generation)) this.logError('recommendation feedback failed', e);
      throw e;
    }));
  }

  trigger(trigger: RecTrigger): void {
    if (this.disposed) return;
    let generation = this.generation;
    this.track(Promise.resolve().then(async (): Promise<void> => {
      if (!this.isCurrent(generation)) return;
      await this.service.onTrigger(trigger, (): boolean => this.isCurrent(generation));
      if (this.isCurrent(generation)) this.publishItems();
    }).catch((e: Error): void => { if (this.isCurrent(generation)) this.logError('recommendation trigger failed', e); }));
  }

  private publishRefreshing(value: boolean): void {
    try { this.callbacks.setRefreshing(value); } catch (_error) {}
  }

  private publishItems(): void {
    let items = this.service.poolItems();
    try { this.callbacks.setItems(items); } catch (_error) {}
  }

  private logError(scope: string, error: Error): void {
    try { this.callbacks.logError(scope, error); } catch (_error) {}
  }

  private isCurrent(generation: number): boolean { return !this.disposed && generation === this.generation; }
  invalidate(): void {
    this.generation++; this.refreshPending = false;
    if (this.activeOperation !== null) this.activeOperation.abort('cancelled');
  }
  dispose(): void {
    this.disposed = true; this.invalidate();
    if (this.service.dispose !== undefined) this.service.dispose();
  }
}
