import { MainCloudGateway } from '../../ports/model/MainCloudGateway';
import { ManagedDeadlineConfig, ManagedOperation, ManagedResource, ManagedResourceLease, ManagedResourceRegistry,
  ManagedResourceAlertPort, ManagedOperationPolicy } from '../../agent-core/runtime/OperationLifecycle';
import { ModelOperationRunnerPort } from '../../ports/model/ModelOperationRunnerPort';
import { MANAGED_CONCURRENCY_BUSY, ManagedConcurrencyLease, ManagedConcurrencyLimiter } from '../../agent-core/runtime/OperationConcurrency';

interface ModelOperationControl { cancel(): void; whenTerminal(): Promise<void>; }

class ModelManagedControl<T> implements ModelOperationControl {
  private readonly operation: ManagedOperation<T>;
  constructor(operation: ManagedOperation<T>) { this.operation = operation; }
  cancel(): void { this.operation.abort(); }
  whenTerminal(): Promise<void> { return this.operation.whenTerminal(); }
}

class ModelRequestResource<T> implements ManagedResource {
  private request: Promise<T> | null = null;
  private lease: ManagedConcurrencyLease | null = null;
  private readonly gateway: MainCloudGateway;
  private readonly operationId: string;
  private readonly resources: ManagedResourceRegistry;
  private resourceLease: ManagedResourceLease | null = null;
  constructor(gateway: MainCloudGateway, operationId: string, resources: ManagedResourceRegistry) {
    this.gateway = gateway;
    this.operationId = operationId;
    this.resources = resources;
  }
  setRequest(request: Promise<T>): void { this.request = request; }
  setLease(lease: ManagedConcurrencyLease): void { this.lease = lease; }
  setResourceLease(lease: ManagedResourceLease): void { this.resourceLease = lease; }
  async close(): Promise<void> {
    if (this.request !== null) {
      try { await this.request; } catch (_error) {}
    }
    if (!this.gateway.finishOperation(this.operationId)) {
      let drained = false;
      if (this.gateway.onOperationDrained !== undefined) {
        this.gateway.onOperationDrained(this.operationId, (): void => {
          if (this.gateway.finishOperation(this.operationId)) {
            drained = true;
            if (this.lease !== null) { this.lease.release(); this.lease = null; }
            if (this.resourceLease !== null) this.resources.confirmClosed(this.resourceLease);
          }
        });
      }
      if (drained) return;
      throw new Error('request group remains active');
    }
    if (this.lease !== null) { this.lease.release(); this.lease = null; }
  }
}

export class ScopedModelOperationRunner implements ModelOperationRunnerPort {
  private static nextInstanceId: number = 0;
  private readonly instanceId: number = ++ScopedModelOperationRunner.nextInstanceId;
  private nextOperation: number = 0;
  private activeOperations: ModelOperationControl[] = [];
  private pendingOperations: ModelOperationControl[] = [];
  private readonly gateway: MainCloudGateway;
  private readonly ownerId: string;
  private readonly deadline: ManagedDeadlineConfig;
  private readonly alerts: ManagedResourceAlertPort;
  private readonly concurrency: ManagedConcurrencyLimiter;
  private readonly userId: string;
  constructor(gateway: MainCloudGateway, ownerId: string, deadline: ManagedDeadlineConfig,
    alerts: ManagedResourceAlertPort, concurrency: ManagedConcurrencyLimiter, userId: string) {
    this.gateway = gateway;
    this.ownerId = ownerId;
    this.deadline = deadline;
    this.alerts = alerts;
    this.concurrency = concurrency;
    this.userId = userId;
  }
  cancelAll(): void {
    let operations = this.activeOperations.slice();
    for (let i = 0; i < operations.length; i++) operations[i].cancel();
  }
  async settleCleanup(): Promise<boolean> {
    let pending = this.pendingOperations.slice();
    for (let i = 0; i < pending.length; i++) await pending[i].whenTerminal();
    return this.pendingOperations.length === 0;
  }
  async run<T>(action: (operationId: string, acceptsEvents: () => boolean) => Promise<T>): Promise<T> {
    let operationId = this.ownerId + '-' + this.instanceId.toString() + '-' + (++this.nextOperation).toString();
    let policy: ManagedOperationPolicy = { backgroundMode: 'cancel', resumable: false, checkpointRequired: false,
      deadlineMs: this.deadline.deadlineMs, maxAttempts: 3 };
    let operation = new ManagedOperation<T>(operationId, operationId, this.deadline, this.alerts, this.ownerId,
      undefined, policy);
    let resource = new ModelRequestResource<T>(this.gateway, operationId, operation.resources);
    resource.setResourceLease(operation.resources.register('network', resource));
    operation.cancellation.subscribe((): void => { this.gateway.cancelOperation(operationId); });
    let control: ModelOperationControl = new ModelManagedControl<T>(operation);
    this.activeOperations.push(control);
    this.pendingOperations.push(control);
    operation.whenTerminal().then((): void => {
      operation.resources.onActiveCountAtMost(0, (): void => {
        this.pendingOperations = this.pendingOperations.filter((item: ModelOperationControl): boolean => item !== control);
      });
    });
    try {
      if (operation.start()) {
        try {
          let request = this.execute<T>(operation, resource, action);
          resource.setRequest(request);
          request.then((value: T): void => { operation.finishSuccess(value); },
            (error: Error): void => { operation.finishFailure(error); });
        } catch (error) { operation.finishFailure(error as Error); }
      }
      return await operation.result;
    } catch (error) {
      if (operation.state === 'cancelled') throw new Error('请求已取消');
      if (operation.state === 'timed_out') throw new Error('请求超时');
      if ((error as Error).message === MANAGED_CONCURRENCY_BUSY) throw new Error('当前请求较多，请稍后重试');
      throw error as Error;
    } finally {
      this.activeOperations = this.activeOperations.filter((item: ModelOperationControl): boolean => item !== control);
    }
  }

  private async execute<T>(operation: ManagedOperation<T>, resource: ModelRequestResource<T>,
    action: (operationId: string, acceptsEvents: () => boolean) => Promise<T>): Promise<T> {
    let lease: ManagedConcurrencyLease = await this.concurrency.acquire(this.userId, this.ownerId, operation.cancellation);
    resource.setLease(lease);
    if (!operation.acceptsEvents()) throw new Error('cancelled');
    return await action(operation.operationId, (): boolean => operation.acceptsEvents());
  }
}
