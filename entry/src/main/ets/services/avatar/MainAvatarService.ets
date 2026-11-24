import { AvatarDataPort } from '../../ports/data/AvatarDataPort';
import { AvatarGenerationMode, AvatarGenerateRequest, AvatarHomeViewModel, AvatarProviderConfig } from '../../datamanager/avatar/AvatarTypes';
import { AvatarConfigPort } from '../../ports/data/AvatarConfigPort';
import { AvatarCommandPort } from '../../ports/data/AvatarCommandPort';
import { ManagedCancellationToken, ManagedDeadlineConfig, ManagedOperation, ManagedResource, ManagedResourceLease, ManagedResourceRegistry,
  ManagedResourceAlertPort } from '../../agent-core/runtime/OperationLifecycle';
import { MANAGED_CONCURRENCY_BUSY, ManagedConcurrencyLease, ManagedConcurrencyPort } from '../../agent-core/runtime/OperationConcurrency';
import { AVATAR_ROLLBACK_FAILED } from '../../domain/avatar/AvatarOperationError';

class AvatarOperationResource implements ManagedResource {
  private work: Promise<void> | null = null;
  private lease: ManagedConcurrencyLease | null = null;
  private readonly resources: ManagedResourceRegistry;
  private resourceLease: ManagedResourceLease | null = null;
  constructor(resources: ManagedResourceRegistry) { this.resources = resources; }
  setWork(work: Promise<void>): void { this.work = work; work.catch((_error: Error): void => {}); }
  setLease(lease: ManagedConcurrencyLease): void { this.lease = lease; }
  setResourceLease(lease: ManagedResourceLease): void { this.resourceLease = lease; }
  recoverAfterRollback(): void {
    this.resources.onActiveCountAtMost(1, (): void => {
      if (this.lease !== null) { this.lease.release(); this.lease = null; }
      if (this.resourceLease !== null) this.resources.confirmClosed(this.resourceLease);
    });
  }
  async close(): Promise<void> {
    if (this.work !== null) await this.work;
    if (this.resources.activeCount() > 1) {
      this.recoverAfterRollback();
      throw new Error('avatar resources remain active');
    }
    if (this.lease !== null) { this.lease.release(); this.lease = null; }
  }
}

export class MainAvatarService extends AvatarCommandPort {
  private static nextOperationId: number = 0;
  private readonly dataManager: AvatarDataPort;
  private generating: boolean = false;
  private operation: ManagedOperation<AvatarHomeViewModel> | null = null;
  private pendingOperations: ManagedOperation<AvatarHomeViewModel>[] = [];
  private referenceGeneration: number = 0;
  private referenceWork: Promise<void>[] = [];
  private unresolvedRollback: AvatarOperationResource | null = null;
  private readonly deadline: ManagedDeadlineConfig | null;
  private readonly alerts: ManagedResourceAlertPort | null;
  private readonly concurrency: ManagedConcurrencyPort | null;
  constructor(dataManager: AvatarDataPort, deadline: ManagedDeadlineConfig | null = null,
    alerts: ManagedResourceAlertPort | null = null, concurrency: ManagedConcurrencyPort | null = null) {
    super();
    this.dataManager = dataManager; this.deadline = deadline; this.alerts = alerts; this.concurrency = concurrency;
  }
  cancel(): void { this.referenceGeneration++; if (this.operation !== null) this.operation.abort(); }
  async settlePrevious(): Promise<boolean> {
    let pending = this.pendingOperations.slice();
    for (let i = 0; i < pending.length; i++) await pending[i].whenTerminal();
    let work = this.referenceWork.slice();
    await Promise.all(work);
    return this.pendingOperations.length === 0 && this.referenceWork.length === 0;
  }
  async saveReferencePhoto(sourceImage: string): Promise<AvatarHomeViewModel> {
    let generation = ++this.referenceGeneration;
    let pending = this.dataManager.saveReferencePhoto(sourceImage, (): boolean => generation === this.referenceGeneration);
    let tracked = pending.then((): void => {}, (_error: Error): void => {});
    this.referenceWork.push(tracked);
    try { return await pending; }
    finally { this.referenceWork = this.referenceWork.filter((item: Promise<void>): boolean => item !== tracked); }
  }
  async generate(mode: AvatarGenerationMode, sourceImage: string, providerSourceImage: string,
    config: AvatarProviderConfig, cancellation?: ManagedCancellationToken,
    resources?: ManagedResourceRegistry): Promise<AvatarHomeViewModel> {
    if (this.generating) throw new Error('数字分身正在生成，请稍后重试');
    this.generating = true;
    try {
      let request: AvatarGenerateRequest = this.dataManager.buildRequest(
        mode, providerSourceImage, new Date().toISOString(), sourceImage);
      return await this.dataManager.generate(config, request, cancellation, resources);
    } finally {
      this.generating = false;
    }
  }

  async generateFromPort(mode: AvatarGenerationMode, sourceImage: string, providerSourceImage: string,
    config: AvatarConfigPort): Promise<AvatarHomeViewModel> {
    if (this.operation !== null || this.generating) throw new Error('数字分身正在生成，请稍后重试');
    if (this.unresolvedRollback !== null) {
      if (!this.dataManager.recoverCancelledGeneration()) throw new Error('数字分身状态恢复失败，请稍后重试');
      this.unresolvedRollback.recoverAfterRollback();
      this.unresolvedRollback = null;
    }
    let operationId = 'avatar-' + String(new Date().getTime()) + '-' + String(++MainAvatarService.nextOperationId);
    let operation = new ManagedOperation<AvatarHomeViewModel>(operationId, operationId, this.deadline, this.alerts, 'avatar');
    let resource = new AvatarOperationResource(operation.resources);
    resource.setResourceLease(operation.resources.register('media', resource));
    this.operation = operation;
    this.pendingOperations.push(operation);
    operation.whenTerminal().then((): void => {
      operation.resources.onActiveCountAtMost(0, (): void => {
        this.pendingOperations = this.pendingOperations.filter((item: ManagedOperation<AvatarHomeViewModel>): boolean => item !== operation);
      });
    });
    this.emit(config, operationId, 'started');
    try {
      if (operation.start()) {
        let work = this.execute(operation, resource, mode, sourceImage, providerSourceImage, config);
        resource.setWork(work.then((): void => {}, (error: Error): void => {
          if (error.message === AVATAR_ROLLBACK_FAILED) { this.unresolvedRollback = resource; throw error; }
        }));
        work.then((result: AvatarHomeViewModel): void => { operation.finishSuccess(result); },
          (error: Error): void => { operation.finishFailure(error); });
      }
      let result = await operation.result;
      this.emit(config, operationId, 'completed');
      return result;
    } catch (e) {
      if (operation.cancellation.reason === 'timeout') {
        this.emit(config, operationId, 'timed_out');
        throw new Error('数字分身生成超时，请稍后重试');
      }
      if (operation.cancellation.cancelled) {
        this.emit(config, operationId, 'cancelled');
        throw new Error('已取消生成');
      }
      this.emit(config, operationId, 'failed');
      if ((e as Error).message === MANAGED_CONCURRENCY_BUSY) throw new Error('当前请求较多，请稍后重试');
      throw e as Error;
    } finally {
      this.operation = null;
    }
  }

  private async execute(operation: ManagedOperation<AvatarHomeViewModel>, resource: AvatarOperationResource,
    mode: AvatarGenerationMode, sourceImage: string, providerSourceImage: string,
    config: AvatarConfigPort): Promise<AvatarHomeViewModel> {
    if (this.concurrency !== null) {
      resource.setLease(await this.concurrency.acquire('local-user', 'avatar', operation.cancellation));
    }
    if (!operation.acceptsEvents()) throw new Error('请求已取消');
    return await this.generate(mode, sourceImage, providerSourceImage, config.read(), operation.cancellation,
      operation.resources);
  }

  private emit(config: AvatarConfigPort, operationId: string, status: string): void {
    try { config.onOperationEvent(operationId, status); } catch (_error) {}
  }
}
