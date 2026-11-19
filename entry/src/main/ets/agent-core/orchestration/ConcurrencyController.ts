export interface ConcurrencyLimits {
  global: number;
  perUser: number;
  perAgent: number;
}

interface PendingPermit {
  userId: string;
  agentId: string;
  resolve: (release: () => void) => void;
  reject: (error: Error) => void;
}

export class ConcurrencyController {
  private limits: ConcurrencyLimits;
  private globalActive: number = 0;
  private userActive: Map<string, number> = new Map<string, number>();
  private agentActive: Map<string, number> = new Map<string, number>();
  private queue: PendingPermit[] = [];

  constructor(limits: ConcurrencyLimits) {
    this.limits = limits;
  }

  acquire(userId: string, agentId: string): Promise<() => void> {
    if (this.canAcquire(userId, agentId)) {
      return Promise.resolve(this.grant(userId, agentId));
    }
    return new Promise<() => void>((resolve, reject) => {
      this.queue.push({ userId: userId, agentId: agentId, resolve: resolve, reject: reject });
    });
  }

  rejectQueued(reason: string): void {
    let pending = this.queue.splice(0);
    for (let i = 0; i < pending.length; i++) {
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
