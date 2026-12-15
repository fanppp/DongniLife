import { DisposableResource } from '../ports/AgentPorts';

export interface AgentScopeConfig {
  agentId: string;
  userId: string;
  sessionId?: string;
  sessionNamespace: string;
  memoryNamespace: string;
  auditNamespace: string;
  runId: string;
  traceId?: string;
  parentRunId?: string;
  permissionScope: string;
}

export class ResourceScope {
  private resources: DisposableResource[] = [];
  private disposed: boolean = false;
  private disposePromise: Promise<void> | null = null;
  private failedResources: DisposableResource[] = [];
  private retryPromise: Promise<void> | null = null;

  add(resource: DisposableResource): void {
    if (this.disposed) {
      void resource.dispose().catch((): void => {});
      return;
    }
    this.resources.push(resource);
  }

  dispose(): Promise<void> {
    if (this.disposePromise !== null) return this.disposePromise;
    this.disposed = true;
    let resources = this.resources.slice().reverse();
    this.resources = [];
    this.disposePromise = Promise.resolve().then((): Promise<void> => this.disposeResources(resources));
    return this.disposePromise;
  }

  private async disposeResources(resources: DisposableResource[]): Promise<void> {
    let failed: DisposableResource[] = [];
    for (let i = 0; i < resources.length; i++) {
      try {
        await resources[i].dispose();
      } catch (_error) {
        failed.push(resources[i]);
      }
    }
    this.failedResources = failed;
    if (failed.length > 0) throw new Error('resource_cleanup_failed');
  }

  async retryDispose(): Promise<void> {
    if (this.disposePromise === null) throw new Error('resource_scope_not_closed');
    try { await this.disposePromise; } catch (_error) {}
    if (this.retryPromise !== null) return this.retryPromise;
    if (this.failedResources.length === 0) return;
    let failed = this.failedResources;
    this.retryPromise = Promise.resolve().then((): Promise<void> => this.disposeResources(failed));
    try { await this.retryPromise; } finally { this.retryPromise = null; }
  }
}

export class AgentScope {
  readonly agentId: string;
  readonly userId: string;
  readonly sessionId: string;
  readonly sessionNamespace: string;
  readonly memoryNamespace: string;
  readonly auditNamespace: string;
  readonly runId: string;
  readonly traceId: string;
  readonly parentRunId: string;
  readonly permissionScope: string;
  readonly resources: ResourceScope;

  constructor(config: AgentScopeConfig, resources: ResourceScope = new ResourceScope()) {
    this.agentId = config.agentId;
    this.userId = config.userId;
    this.sessionId = config.sessionId === undefined || config.sessionId.length === 0 ? config.sessionNamespace : config.sessionId;
    this.sessionNamespace = config.sessionNamespace;
    this.memoryNamespace = config.memoryNamespace;
    this.auditNamespace = config.auditNamespace;
    this.runId = config.runId;
    this.traceId = config.traceId === undefined ? config.runId : config.traceId;
    this.parentRunId = config.parentRunId === undefined ? '' : config.parentRunId;
    this.permissionScope = config.permissionScope;
    this.resources = resources;
  }
}
