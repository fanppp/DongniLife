import { AgentConcurrencyPort } from '../../agent-core/runtime/AgentRuntimeTypes';
import { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import { ManagedAbortReason, ManagedCancellationToken } from '../../agent-core/runtime/OperationLifecycle';
import { ManagedConcurrencyLease, ManagedConcurrencyLimiter } from '../../agent-core/runtime/OperationConcurrency';

class AgentCancellationAdapter implements ManagedCancellationToken {
  private readonly token: CancellationToken | undefined;
  constructor(token?: CancellationToken) { this.token = token; }
  get cancelled(): boolean { return this.token !== undefined && this.token.isCancelled; }
  get reason(): ManagedAbortReason | null { return this.cancelled ? 'cancelled' : null; }
  subscribe(listener: () => void): () => void {
    return this.token === undefined ? (): void => {} : this.token.onCancel(listener);
  }
}

export class AgentConcurrencyAdapter implements AgentConcurrencyPort {
  private readonly limiter: ManagedConcurrencyLimiter;
  constructor(limiter: ManagedConcurrencyLimiter) { this.limiter = limiter; }
  async acquire(userId: string, agentId: string, cancellation?: CancellationToken,
    operationId: string = '', parentOperationId: string = ''): Promise<() => void> {
    let token = new AgentCancellationAdapter(cancellation);
    let lease: ManagedConcurrencyLease = parentOperationId.length > 0 ?
      await this.limiter.acquireChild(userId, agentId, parentOperationId, token, operationId) :
      await this.limiter.acquire(userId, agentId, token, operationId);
    return (): void => { lease.release(); };
  }
}
