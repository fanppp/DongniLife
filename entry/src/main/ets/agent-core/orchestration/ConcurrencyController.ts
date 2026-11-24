import { CancellationToken } from '../runtime/CancellationToken';

export interface ConcurrencyLimits {
  global: number;
  perUser: number;
  perAgent: number;
  maxPending?: number;
}

interface PendingPermit {
  userId: string;
  agentId: string;
  resolve: (release: () => void) => void;
  reject: (error: Error) => void;
  unsubscribe: () => void;
}

export class ConcurrencyController {
  private limits: ConcurrencyLimits;
  private globalActive: number = 0;
  private userActive: Map<string, number> = new Map<string, number>();
  private agentActive: Map<string, number> = new Map<string, number>();
  private queue: PendingPermit[] = [];
  private readonly maxPending: number;

  constructor(limits: ConcurrencyLimits) {
    let maxPending = limits.maxPending === undefined ? 32 : limits.maxPending;
    if (!Number.isSafeInteger(limits.global) || limits.global < 1 ||
      !Number.isSafeInteger(limits.perUser) || limits.perUser < 1 ||
      !Number.isSafeInteger(limits.perAgent) || limits.perAgent < 1 ||
      !Number.isSafeInteger(maxPending) || maxPending < 0) throw new Error('invalid concurrency limits');
    this.limits = { global: limits.global, perUser: limits.perUser, perAgent: limits.perAgent };
    this.maxPending = maxPending;
  }

  acquire(userId: string, agentId: string, cancellation?: CancellationToken): Promise<() => void> {
    if (userId.length === 0 || agentId.length === 0) return Promise.reject(new Error('concurrency owner required'));
    if (cancellation !== undefined && cancellation.isCancelled) return Promise.reject(new Error('Agent run cancelled.'));
    if (this.canAcquire(userId, agentId)) {
      return Promise.resolve(this.grant(userId, agentId));
    }
    if (this.queue.length >= this.maxPending) return Promise.reject(new Error('operation_busy'));
    return new Promise<() => void>((resolve, reject) => {
      let pending: PendingPermit = { userId: userId, agentId: agentId, resolve: resolve, reject: reject,
        unsubscribe: (): void => {} };
      this.queue.push(pending);
      if (cancellation !== undefined) {
        pending.unsubscribe = cancellation.onCancel((): void => {
          let index = this.queue.indexOf(pending);
          if (index < 0) return;
          this.queue.splice(index, 1);
          pending.unsubscribe();
          pending.reject(new Error('Agent run cancelled.'));
        });
      }
    });
  }

  rejectQueued(reason: string): void {
    let pending = this.queue.splice(0);
    for (let i = 0; i < pending.length; i++) {
      pending[i].unsubscribe();
      pending[i].reject(new Error(reason));
    }
  }

  private canAcquire(userId: string, agentId: string): boolean {
    let userCount = this.userActive.get(userId) || 0;
    let agentCount = this.agentActive.get(agentId) || 0;
    return this.globalActive < this.limits.global && userCount < this.limits.perUser &&
      agentCount < this.limits.perAgent;
  }

  private grant(userId: string, agentId: string): () => void {
    this.globalActive += 1;
    this.userActive.set(userId, (this.userActive.get(userId) || 0) + 1);
    this.agentActive.set(agentId, (this.agentActive.get(agentId) || 0) + 1);
    let released = false;
    return (): void => {
      if (released) {
        return;
      }
      released = true;
      this.globalActive -= 1;
      this.decrement(this.userActive, userId);
      this.decrement(this.agentActive, agentId);
      this.drain();
    };
  }

  private drain(): void {
    let index = 0;
    while (index < this.queue.length) {
      let pending = this.queue[index];
      if (!this.canAcquire(pending.userId, pending.agentId)) {
        index += 1;
        continue;
      }
      this.queue.splice(index, 1);
      pending.unsubscribe();
      pending.resolve(this.grant(pending.userId, pending.agentId));
    }
  }

  private decrement(map: Map<string, number>, key: string): void {
    let next = (map.get(key) || 1) - 1;
    if (next <= 0) {
      map.delete(key);
    } else {
      map.set(key, next);
    }
  }
}

