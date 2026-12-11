import { ChatRunControlPort } from '../../ports/model/ChatRunControlPort';
import { ManagedAbortReason, ManagedCancellationToken, ManagedDeadlineConfig, ManagedOperation,
  ManagedResource, ManagedResourceAlertPort, ManagedResourceLease, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';
import { ManagedConcurrencyLease, ManagedConcurrencyPort } from '../../agent-core/runtime/OperationConcurrency';
import { ChatRunStatePort } from '../../ports/chat/ChatRunStatePort';

class MainChatRunResource implements ManagedResource {
  private work: Promise<void> | null = null;
  private lease: ManagedConcurrencyLease | null = null;
  private readonly control: ChatRunControlPort | null;
  private readonly operationId: string;
  private readonly resources: ManagedResourceRegistry;
  private resourceLease: ManagedResourceLease | null = null;
  constructor(control: ChatRunControlPort | null, operationId: string, resources: ManagedResourceRegistry) {
    this.control = control;
    this.operationId = operationId;
    this.resources = resources;
  }
  setResourceLease(lease: ManagedResourceLease): void { this.resourceLease = lease; }
  setWork(work: Promise<void>): void { this.work = work; }
  setLease(lease: ManagedConcurrencyLease): void { this.lease = lease; }
  async close(): Promise<void> {
    if (this.work !== null) await this.work;
    if (this.control !== null) {
      try { this.control.finishOperation(this.operationId); }
      catch (error) {
        let drained = false;
        if (this.control.onOperationDrained !== undefined) {
          this.control.onOperationDrained(this.operationId, (): void => {
            if (this.control === null) return;
            try {
              this.control.finishOperation(this.operationId);
              drained = true;
              if (this.lease !== null) { this.lease.release(); this.lease = null; }
              if (this.resourceLease !== null) this.resources.confirmClosed(this.resourceLease);
            } catch (_error) {}
          });
        }
        if (drained) return;
        throw error as Error;
      }
    }
    if (this.lease !== null) { this.lease.release(); this.lease = null; }
  }
}

export class MainChatRunStateService extends ChatRunStatePort implements ManagedCancellationToken {
  private running: boolean = false;
  private cancellationRequested: boolean = false;
  private runGeneration: number = 0;
  private currentOperationId: string = '';
  private disposed: boolean = false;
  private readonly control: ChatRunControlPort | null;
  private readonly concurrency: ManagedConcurrencyPort | null;
  private readonly deadline: ManagedDeadlineConfig | null;
  private readonly alerts: ManagedResourceAlertPort | null;
  private readonly recoverBlocked: (() => Promise<void>) | null;
  private operation: ManagedOperation<void> | null = null;
  private pendingOperations: ManagedOperation<void>[] = [];
  private resource: MainChatRunResource | null = null;

  constructor(control: ChatRunControlPort | null = null, concurrency: ManagedConcurrencyPort | null = null,
    deadline: ManagedDeadlineConfig | null = null, alerts: ManagedResourceAlertPort | null = null,
    recoverBlocked: (() => Promise<void>) | null = null) {
    super();
    this.control = control;
    this.concurrency = concurrency;
    this.deadline = deadline;
    this.alerts = alerts;
    this.recoverBlocked = recoverBlocked;
  }

  get isRunning(): boolean { return this.running; }
  get cancelRequested(): boolean { return this.cancellationRequested; }
  get generation(): number { return this.runGeneration; }
  get operationId(): string { return this.currentOperationId; }
  get isDisposed(): boolean { return this.disposed; }
  get cancelled(): boolean { return this.cancellationRequested; }
  get reason(): ManagedAbortReason | null { return this.operation === null ? null : this.operation.cancellation.reason; }
  get timedOut(): boolean { return this.reason === 'timeout'; }

  subscribe(listener: () => void): () => void {
    if (this.operation === null) return (): void => {};
    return this.operation.cancellation.subscribe(listener);
  }

  acceptsEvents(generation: number): boolean {
    return !this.disposed && this.running && !this.cancellationRequested && generation === this.runGeneration;
  }

  requireActive(generation: number): void {
    if (!this.acceptsEvents(generation)) throw new Error('已取消本次回复。');
  }

  begin(): boolean {
    if (this.disposed || this.running || this.pendingOperations.length > 0) return false;
    let nextGeneration = this.runGeneration + 1;
    let nextOperationId = this.control === null ? 'main-' + nextGeneration.toString() :
      this.control.createOperationId(nextGeneration);
    let operation = new ManagedOperation<void>(nextOperationId, nextOperationId, this.deadline, this.alerts, 'main-chat');
    let resource = new MainChatRunResource(this.control, nextOperationId, operation.resources);
    resource.setResourceLease(operation.resources.register('network', resource));
    this.running = true;
    this.cancellationRequested = false;
    this.runGeneration = nextGeneration;
    this.currentOperationId = nextOperationId;
    this.operation = operation;
    this.pendingOperations.push(operation);
    operation.whenTerminal().then((): void => {
      operation.resources.onActiveCountAtMost(0, (): void => {
        this.pendingOperations = this.pendingOperations.filter((item: ManagedOperation<void>): boolean => item !== operation);
      });
    });
    this.resource = resource;
    operation.cancellation.subscribe((): void => {
      this.cancellationRequested = true;
      if (this.control !== null) this.control.cancelOperation(nextOperationId);
    });
    operation.start();
    return true;
  }

  requestCancel(): boolean {
    if (!this.running || this.cancellationRequested || this.operation === null) return false;
    this.operation.abort('cancelled');
    return true;
  }

  extendDeadline(durationMs: number): boolean {
    return this.operation === null ? false : this.operation.extendDeadline(durationMs);
  }

  extendDeadlineBy(remainingMs: number): boolean {
    return this.operation === null ? false : this.operation.extendDeadlineBy(remainingMs);
  }

  revokeAll(): void { if (this.control !== null) this.control.revokeAll(); }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    if (this.operation !== null) this.operation.abort('disposed');
  }

  async settlePrevious(): Promise<boolean> {
    let pending = this.pendingOperations.slice();
    for (let i = 0; i < pending.length; i++) await pending[i].whenTerminal();
    return this.pendingOperations.length === 0;
  }

  async finish(error: Error | null = null): Promise<void> {
    let operation = this.operation;
    try {
      if (operation !== null) {
        if (error === null) await operation.finishSuccess(undefined);
        else await operation.finishFailure(error);
        await operation.whenTerminal();
        try { await operation.result; }
        catch (error) { if (!operation.cancellation.cancelled) throw error as Error; }
      }
    } finally {
      this.currentOperationId = '';
      this.running = false;
      this.cancellationRequested = false;
      this.operation = null;
      this.resource = null;
    }
  }

  async run(action: () => Promise<void>, onAccepted?: () => void): Promise<boolean> {
    if (!this.running && this.pendingOperations.length > 0) {
      throw new Error('上一轮聊天资源尚未释放，请稍后重试。');
    }
    if (!this.begin()) return false;
    let resource = this.resource;
    if (resource === null) throw new Error('chat run resource is missing');
    let work = this.execute(resource, action, onAccepted);
    resource.setWork(work.then((): void => {}, (_error: Error): void => {}));
    let failure: Error | null = null;
    try { return await work; }
    catch (error) { failure = error as Error; throw failure; }
    finally { await this.finish(failure); }
  }

  private async execute(resource: MainChatRunResource, action: () => Promise<void>,
    onAccepted?: () => void): Promise<boolean> {
    if (onAccepted !== undefined) onAccepted();
    if (this.timedOut) throw new Error('请求超时，请重试');
    if (!this.acceptsEvents(this.runGeneration)) return false;
    if (this.recoverBlocked !== null) await this.recoverBlocked();
    if (this.timedOut) throw new Error('请求超时，请重试');
    if (!this.acceptsEvents(this.runGeneration)) return false;
    if (this.concurrency !== null) {
      try { resource.setLease(await this.concurrency.acquire('local-user', 'main-chat', this, this.currentOperationId)); }
      catch (error) {
        if (this.timedOut) throw new Error('请求超时，请重试');
        if (this.cancellationRequested) return false;
        if ((error as Error).message === 'operation_busy') throw new Error('当前请求较多，请稍后重试');
        throw error as Error;
      }
    }
    if (this.timedOut) throw new Error('请求超时，请重试');
    if (!this.acceptsEvents(this.runGeneration)) return false;
    await action();
    return this.acceptsEvents(this.runGeneration);
  }
}
