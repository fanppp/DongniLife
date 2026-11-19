import { DisposableResource } from '../ports/AgentPorts';

export interface AgentScopeConfig {
  agentId: string;
  userId: string;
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

  add(resource: DisposableResource): void {
    if (this.disposed) {
      void resource.dispose();
      return;
    }
    this.resources.push(resource);
  }

  async dispose(): Promise<void> {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    let resources = this.resources.slice().reverse();
    this.resources = [];
    for (let i = 0; i < resources.length; i++) {
      try {
        await resources[i].dispose();
      } catch (_error) {
        // Cleanup is best effort after the run has terminated.
      }
    }
  }
}

export class AgentScope {
  readonly agentId: string;
  readonly userId: string;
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
