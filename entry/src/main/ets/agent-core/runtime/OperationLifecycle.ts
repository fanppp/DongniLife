import { ManagedEventOperation } from './ManagedEventGate';
export { ManagedEventClock, ManagedEventPayload, ManagedEventEnvelope, ManagedEventOperation, ManagedEventGate } from './ManagedEventGate';

export type ManagedOperationState = 'created' | 'running' | 'succeeded' | 'failed' | 'cancelled' | 'timed_out' | 'closed';
export type ManagedAbortReason = 'cancelled' | 'timeout' | 'disposed';
export type ManagedResourceKind = 'child' | 'stream' | 'network' | 'file' | 'timer' | 'media' | 'provider';

export interface ManagedResource {
  close(): Promise<void>;
}

export interface ManagedResourceLease {
  readonly id: number;
}

export interface ManagedResourceCloseReport {
  closed: number;
  failures: number;
  failureDetails: ManagedResourceFailure[];
}

export interface ManagedResourceFailure {
  leaseId: number;
  kind: ManagedResourceKind;
  errorName: string;
  registryPath?: string;
}

export interface ManagedResourceAlertPort {
  resourceLeak(operationId: string, traceId: string, activeCount: number,
    report: ManagedResourceCloseReport): void;
}

export interface ManagedCancellationToken {
  readonly cancelled: boolean;
  readonly reason: ManagedAbortReason | null;
  subscribe(listener: () => void): () => void;
}

class ManagedCancellationSource implements ManagedCancellationToken {
  private listeners: (() => void)[] = [];
  private stopped: boolean = false;
  private cancelledValue: boolean = false;
  private reasonValue: ManagedAbortReason | null = null;
  get cancelled(): boolean { return this.cancelledValue; }
  get reason(): ManagedAbortReason | null { return this.reasonValue; }
  subscribe(listener: () => void): () => void {
    if (this.cancelledValue) { listener(); return (): void => {}; }
    if (this.stopped) return (): void => {};
    this.listeners.push(listener);
    return (): void => { this.listeners = this.listeners.filter((item: () => void): boolean => item !== listener); };
  }
  cancel(reason: ManagedAbortReason): void {
    if (this.stopped) return;
    this.stopped = true;
    this.cancelledValue = true;
    this.reasonValue = reason;
    let listeners = this.listeners.slice();
    this.listeners = [];
    for (let i = 0; i < listeners.length; i++) {
      try { listeners[i](); } catch (_error) {}
    }
  }
  seal(): void { this.stopped = true; this.listeners = []; }
}

export interface ManagedMonotonicClock {
  monotonicNow(): number;
}

export interface ManagedScheduledTask {
  cancel(): void;
}

export interface ManagedScheduler {
  schedule(delayMs: number, callback: () => void): ManagedScheduledTask;
}

export interface ManagedDeadlineConfig {
  clock: ManagedMonotonicClock;
  scheduler: ManagedScheduler;
  deadlineMs: number;
  absoluteDeadlineAt?: number;
}

export interface ManagedOperationPolicy {
  readonly backgroundMode: 'continue' | 'pause' | 'cancel';
  readonly resumable: boolean;
  readonly checkpointRequired: boolean;
  readonly deadlineMs: number;
  readonly maxAttempts: number;
}

export interface OperationHandle<T> {
  readonly operationId: string;
  readonly traceId: string;
  readonly parentOperationId: string | undefined;
  readonly ownerId: string;
  readonly state: ManagedOperationState;
  readonly deadlineAt: number;
  readonly cancellation: ManagedCancellationToken;
  readonly resources: ManagedResourceRegistry;
  readonly result: Promise<T>;
  start(): boolean;
  createChild<U>(ownerId: string, policy: ManagedOperationPolicy): OperationHandle<U>;
  abort(reason: ManagedAbortReason): Promise<boolean>;
  finishSuccess(value: T): Promise<boolean>;
  finishFailure(error: Error): Promise<boolean>;
  close(): Promise<boolean>;
}

interface ManagedResourceEntry {
  lease: ManagedResourceLease;
  kind: ManagedResourceKind;
  resource: ManagedResource;
  childRegistry?: ManagedResourceRegistry;
}

function resourcePriority(kind: ManagedResourceKind): number {
  if (kind === 'child') return 0;
  if (kind === 'stream') return 1;
  if (kind === 'network' || kind === 'file') return 2;
  if (kind === 'timer') return 3;
  return 4;
}

export class ManagedResourceRegistry {
  private entries: ManagedResourceEntry[] = [];
  private nextId: number = 1;
  private closing: boolean = false;
  private closePromise: Promise<ManagedResourceCloseReport> | null = null;
  private countListeners: Array<() => boolean> = [];
  private readonly onCountChange: (() => void) | null;
  constructor(onCountChange: (() => void) | null = null) { this.onCountChange = onCountChange; }

  register(kind: ManagedResourceKind, resource: ManagedResource): ManagedResourceLease {
    if (this.closing) throw new Error('resource registry is closed');
    let lease: ManagedResourceLease = { id: this.nextId++ };
    this.entries.push({ lease: lease, kind: kind, resource: resource });
    return lease;
  }

  unregister(lease: ManagedResourceLease): boolean {
    if (this.closing) return false;
    let index = this.entries.findIndex((item: ManagedResourceEntry): boolean => item.lease === lease);
    if (index < 0) return false;
    if (this.entries[index].childRegistry !== undefined) return false;
    this.entries.splice(index, 1);
    this.notifyCountListeners();
    return true;
  }

  confirmClosed(lease: ManagedResourceLease): boolean {
    let index = this.entries.findIndex((item: ManagedResourceEntry): boolean => item.lease === lease);
    if (index < 0 || this.entries[index].childRegistry !== undefined) return false;
    this.entries.splice(index, 1);
    this.notifyCountListeners();
    return true;
  }

  onActiveCountAtMost(limit: number, listener: () => void): void {
    if (this.activeCount() <= limit) { try { listener(); } catch (_error) {} return; }
    this.countListeners.push((): boolean => {
      if (this.activeCount() > limit) return false;
      listener();
      return true;
    });
  }

  private notifyCountListeners(): void {
    let listeners = this.countListeners.slice();
    this.countListeners = [];
    for (let i = 0; i < listeners.length; i++) {
      try { if (!listeners[i]()) this.countListeners.push(listeners[i]); } catch (_error) {}
    }
    if (this.onCountChange !== null) this.onCountChange();
  }

  createChild(ownerId: string): ManagedResourceRegistry {
    if (ownerId.length === 0) throw new Error('child registry owner is required');
    if (this.closing) throw new Error('resource registry is closed');
    let child = new ManagedResourceRegistry((): void => { this.notifyCountListeners(); });
    let resource: ManagedResource = new ManagedChildRegistryResource(child);
    let lease: ManagedResourceLease = { id: this.nextId++ };
    this.entries.push({ lease: lease, kind: 'child', resource: resource, childRegistry: child });
    return child;
  }

  activeCount(): number {
    let count = this.entries.length;
    for (let i = 0; i < this.entries.length; i++) {
      let child = this.entries[i].childRegistry;
      if (child !== undefined) count += child.activeCount();
    }
    return count;
  }

  closeAll(): Promise<ManagedResourceCloseReport> {
    if (this.closePromise !== null) return this.closePromise;
    this.closing = true;
    this.closePromise = Promise.resolve().then((): Promise<ManagedResourceCloseReport> => this.closeEntries());
    return this.closePromise;
  }

  private async closeEntries(): Promise<ManagedResourceCloseReport> {
    let ordered = this.entries.slice().sort((a: ManagedResourceEntry, b: ManagedResourceEntry): number =>
      resourcePriority(a.kind) - resourcePriority(b.kind));
    let report: ManagedResourceCloseReport = { closed: 0, failures: 0, failureDetails: [] };
    for (let i = 0; i < ordered.length; i++) {
      if (this.entries.indexOf(ordered[i]) < 0) continue;
      try {
        let child = ordered[i].childRegistry;
        if (child !== undefined) {
          let childReport = await child.closeAll();
          report.closed += childReport.closed;
          if (childReport.failures > 0 || child.activeCount() > 0) {
            let entry = ordered[i];
            child.onActiveCountAtMost(0, (): void => {
              let index = this.entries.indexOf(entry);
              if (index >= 0) { this.entries.splice(index, 1); this.notifyCountListeners(); }
            });
            report.failures += childReport.failures;
            for (let j = 0; j < childReport.failureDetails.length; j++) {
              let detail = childReport.failureDetails[j];
              let path = ordered[i].lease.id.toString();
              if (detail.registryPath !== undefined) path += '/' + detail.registryPath;
              report.failureDetails.push({ leaseId: detail.leaseId, kind: detail.kind,
                errorName: detail.errorName, registryPath: path });
            }
            if (childReport.failures === 0) {
              report.failures++;
              report.failureDetails.push({ leaseId: ordered[i].lease.id, kind: 'child', errorName: 'Error' });
            }
            continue;
          }
        } else {
          await ordered[i].resource.close();
        }
        report.closed++;
        let index = this.entries.indexOf(ordered[i]);
        if (index >= 0) this.entries.splice(index, 1);
        this.notifyCountListeners();
      } catch (error) {
        report.failures++;
        let failure: ManagedResourceFailure = { leaseId: ordered[i].lease.id, kind: ordered[i].kind,
          errorName: error instanceof Error ? error.name : 'Error' };
        report.failureDetails.push(failure);
      }
    }
    return report;
  }
}

class ManagedChildRegistryResource implements ManagedResource {
  private readonly registry: ManagedResourceRegistry;
  constructor(registry: ManagedResourceRegistry) { this.registry = registry; }
  async close(): Promise<void> {
    let report = await this.registry.closeAll();
    if (report.failures > 0 || this.registry.activeCount() > 0) {
      throw new Error('child registry has unclosed resources');
    }
  }
}

class ManagedDeadlineResource implements ManagedResource {
  private task: ManagedScheduledTask | null = null;
  setTask(task: ManagedScheduledTask): void { this.task = task; }
  cancelTask(): void {
    if (this.task !== null) this.task.cancel();
    this.task = null;
  }
  async close(): Promise<void> { this.cancelTask(); }
}

export class ManagedOperation<T = void> implements ManagedEventOperation, OperationHandle<T> {
  readonly operationId: string;
  readonly traceId: string;
  readonly ownerId: string;
  readonly parentOperationId: string | undefined;
  private effectiveDeadlineAt: number;
  readonly policy: ManagedOperationPolicy | null;
  readonly resources: ManagedResourceRegistry = new ManagedResourceRegistry();
  readonly result: Promise<T>;
  readonly cancellation: ManagedCancellationToken;
  private readonly cancellationSource: ManagedCancellationSource = new ManagedCancellationSource();
  private readonly deadline: ManagedDeadlineConfig | null;
  private readonly alerts: ManagedResourceAlertPort | null;
  private deadlineTimer: ManagedDeadlineResource | null = null;
  private currentState: ManagedOperationState = 'created';
  private terminalPending: boolean = false;
  private closeStarted: boolean = false;
  private readonly terminalPromise: Promise<void>;
  private readonly closedPromise: Promise<void>;
  private resolveTerminal: () => void = (): void => {};
  private resolveClosed: () => void = (): void => {};
  private resolveResult: (value: T) => void = (_value: T): void => {};
  private rejectResult: (error: Error) => void = (_error: Error): void => {};
  private nextChildId: number = 1;

  constructor(operationId: string, traceId: string, deadline: ManagedDeadlineConfig | null = null,
    alerts: ManagedResourceAlertPort | null = null, ownerId: string = operationId,
    parentOperationId?: string, policy: ManagedOperationPolicy | null = null) {
    if (operationId.length === 0 || traceId.length === 0 || ownerId.length === 0) {
      throw new Error('operation, trace and owner IDs are required');
    }
    if (deadline !== null && (!Number.isFinite(deadline.deadlineMs) || deadline.deadlineMs < 0)) {
      throw new Error('deadline must be a finite non-negative duration');
    }
    if (deadline !== null && deadline.absoluteDeadlineAt !== undefined &&
      !Number.isFinite(deadline.absoluteDeadlineAt)) {
      throw new Error('absolute deadline must be finite');
    }
    if (policy !== null && (deadline === null || !Number.isFinite(policy.deadlineMs) || policy.deadlineMs <= 0 ||
      !Number.isInteger(policy.maxAttempts) || policy.maxAttempts < 1 ||
      (policy.backgroundMode === 'pause' && (!policy.resumable || !policy.checkpointRequired)))) {
      throw new Error('invalid operation policy');
    }
    this.operationId = operationId;
    this.traceId = traceId;
    this.ownerId = ownerId;
    this.parentOperationId = parentOperationId;
    this.cancellation = this.cancellationSource;
    this.deadline = deadline;
    this.alerts = alerts;
    this.policy = policy === null ? null : { backgroundMode: policy.backgroundMode, resumable: policy.resumable,
      checkpointRequired: policy.checkpointRequired, deadlineMs: policy.deadlineMs, maxAttempts: policy.maxAttempts };
    if (deadline === null) {
      this.effectiveDeadlineAt = Number.POSITIVE_INFINITY;
    } else {
      let now = deadline.clock.monotonicNow();
      let configuredDeadline = deadline.absoluteDeadlineAt ?? now + deadline.deadlineMs;
      if (!Number.isFinite(now) || !Number.isFinite(configuredDeadline) ||
        (policy !== null && !Number.isFinite(now + policy.deadlineMs))) {
        throw new Error('clock and calculated deadline must be finite');
      }
      this.effectiveDeadlineAt = policy === null ? configuredDeadline : Math.min(configuredDeadline, now + policy.deadlineMs);
    }
    this.terminalPromise = new Promise<void>((resolve: () => void): void => { this.resolveTerminal = resolve; });
    this.closedPromise = new Promise<void>((resolve: () => void): void => { this.resolveClosed = resolve; });
    this.result = new Promise<T>((resolve: (value: T) => void, reject: (error: Error) => void): void => {
      this.resolveResult = resolve;
      this.rejectResult = reject;
    });
    this.result.catch((_error: Error): void => {});
  }

  get state(): ManagedOperationState { return this.currentState; }
  get deadlineAt(): number { return this.effectiveDeadlineAt; }
  isCancelled(): boolean { return this.cancellation.cancelled; }
  acceptsEvents(): boolean { return this.currentState === 'running' && !this.terminalPending; }

  onCancel(listener: () => void): void {
    this.cancellation.subscribe(listener);
  }

  /**
   * 把时限至少延长到"此刻 + durationMs"。供确实需要长时间运行的工具（如操作手机设备）按需调用，
   * 让等待用户确认和多步设备操作不被默认时限中断；其他操作不受影响。
   */
  extendDeadline(durationMs: number): boolean {
    if (this.currentState !== 'running' || this.terminalPending || this.deadline === null) return false;
    if (!Number.isFinite(durationMs) || durationMs < 0) {
      throw new Error('deadline extension must be a finite non-negative duration');
    }
    this.effectiveDeadlineAt = Math.max(this.effectiveDeadlineAt, this.deadline.clock.monotonicNow() + durationMs);
    this.armDeadline();
    return !this.terminalPending;
  }

  /**
   * 把时限至少延长到"此刻 + remainingMs"，remainingMs <= 0 时不动作。
   * 用于让等待某个长任务的操作（如聊天中的一轮对话）跟随该任务的剩余时限，而不是被自己的默认时限中断。
   */
  extendDeadlineBy(remainingMs: number): boolean {
    if (!Number.isFinite(remainingMs)) throw new Error('deadline extension must be finite');
    return remainingMs <= 0 ? false : this.extendDeadline(remainingMs);
  }

  private armDeadline(): void {
    if (this.deadline === null || this.deadlineTimer === null) return;
    let timer = this.deadlineTimer;
    timer.cancelTask();
    timer.setTask(this.deadline.scheduler.schedule(Math.max(0, this.effectiveDeadlineAt - this.deadline.clock.monotonicNow()),
      (): void => { this.abort('timeout'); }));
  }

  start(): boolean {
    if (this.currentState !== 'created' || this.terminalPending) return false;
    if (this.deadline !== null && this.deadline.clock.monotonicNow() >= this.deadlineAt) {
      this.abort('timeout');
      return false;
    }
    this.currentState = 'running';
    if (this.deadline !== null) {
      let timer = new ManagedDeadlineResource();
      this.deadlineTimer = timer;
      this.resources.register('timer', timer);
      try {
        this.armDeadline();
      } catch (_error) {
        this.abort();
        return false;
      }
    }
    return !this.terminalPending;
  }

  createChild<U = void>(ownerId: string, policy: ManagedOperationPolicy | null = this.policy): ManagedOperation<U> {
    if (this.currentState !== 'running' || this.terminalPending) throw new Error('parent operation is not running');
    let operationId = this.operationId + '/child/' + (this.nextChildId++).toString();
    let childDeadline: ManagedDeadlineConfig | null = null;
    if (this.deadline !== null) {
      childDeadline = { clock: this.deadline.clock, scheduler: this.deadline.scheduler,
        deadlineMs: 0, absoluteDeadlineAt: this.deadlineAt };
    }
    let child = new ManagedOperation<U>(operationId, this.traceId, childDeadline, this.alerts,
      ownerId, this.operationId, policy);
    let childResource = new ManagedChildOperationResource<U>(child, this.resources);
    childResource.setLease(this.resources.register('child', childResource));
    return child;
  }

  async close(): Promise<boolean> {
    if (this.closeStarted || this.currentState === 'closed') return false;
    this.closeStarted = true;
    await this.abort('disposed');
    await this.terminalPromise;
    this.currentState = 'closed';
    this.resolveClosed();
    return true;
  }

  whenClosed(): Promise<void> { return this.closedPromise; }
  whenTerminal(): Promise<void> { return this.terminalPromise; }

  async finishSuccess(value: T): Promise<boolean> { return this.commit(value, null); }

  async finishFailure(error: Error): Promise<boolean> { return this.commit(undefined as T, error); }

  private async commit(value: T, error: Error | null): Promise<boolean> {
    if (this.currentState !== 'running' || this.terminalPending) return false;
    if (this.deadline !== null && this.deadline.clock.monotonicNow() >= this.deadlineAt) {
      await this.abort('timeout');
      return false;
    }
    this.terminalPending = true;
    this.cancellationSource.seal();
    let report = await this.resources.closeAll();
    this.reportLeaks(report);
    let leaked = report.failures > 0 || this.resources.activeCount() > 0;
    this.currentState = error === null && !leaked ? 'succeeded' : 'failed';
    if (leaked) this.rejectResult(new Error('resource_leak'));
    else if (error !== null) this.rejectResult(error);
    else this.resolveResult(value);
    this.resolveTerminal();
    return true;
  }

  async abort(reason: ManagedAbortReason = 'cancelled'): Promise<boolean> {
    if (this.terminalPending || (this.currentState !== 'created' && this.currentState !== 'running')) return false;
    this.terminalPending = true;
    this.cancellationSource.cancel(reason);
    let report = await this.resources.closeAll();
    this.reportLeaks(report);
    this.currentState = reason === 'timeout' ? 'timed_out' : 'cancelled';
    this.rejectResult(new Error(reason));
    this.resolveTerminal();
    return true;
  }

  private reportLeaks(report: ManagedResourceCloseReport): void {
    let active = this.resources.activeCount();
    if ((report.failures > 0 || active > 0) && this.alerts !== null) {
      try { this.alerts.resourceLeak(this.operationId, this.traceId, active, report); } catch (_error) {}
    }
  }
}

class ManagedChildOperationResource<T> implements ManagedResource {
  private readonly operation: ManagedOperation<T>;
  private readonly parent: ManagedResourceRegistry;
  private lease: ManagedResourceLease | null = null;
  constructor(operation: ManagedOperation<T>, parent: ManagedResourceRegistry) {
    this.operation = operation;
    this.parent = parent;
  }
  setLease(lease: ManagedResourceLease): void { this.lease = lease; }
  async close(): Promise<void> {
    await this.operation.close();
    await this.operation.whenClosed();
    if (this.operation.resources.activeCount() !== 0) {
      this.operation.resources.onActiveCountAtMost(0, (): void => {
        if (this.lease !== null) this.parent.confirmClosed(this.lease);
      });
      throw new Error('child operation has unclosed resources');
    }
  }
}

