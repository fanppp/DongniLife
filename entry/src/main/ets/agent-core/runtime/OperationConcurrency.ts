import { ManagedCancellationToken } from './OperationLifecycle';

export interface ManagedConcurrencyLease { release(): void; }
export interface ManagedConcurrencyLimits { global: number; user: number; agent: number; maxPending?: number; }
export interface ManagedConcurrencyPort {
  acquire(userId: string, agentId: string, token: ManagedCancellationToken, operationId?: string): Promise<ManagedConcurrencyLease>;
}

export const MANAGED_CONCURRENCY_BUSY: string = 'operation_busy';
export const MANAGED_RESOURCE_BUSY: string = 'resource_busy';

export interface ManagedResourceLease { release(): void; }

/**
 * 具名资源的容量互斥：例如同一时间只允许一个任务操作手机（HDC_PHONE，容量 1）。
 * 容量已满时立即拒绝、不排队——排队会让设备任务在用户没有预期的时候突然开始。
 * 租约不会因为令牌取消而自动释放，持有方必须在底层操作真正停止后显式释放。
 */
export class ManagedResourceScheduler {
  private readonly capacities: Map<string, number> = new Map<string, number>();
  private readonly holders: Map<string, string[]> = new Map<string, string[]>();
  private nextLeaseId: number = 0;

  configure(resourceId: string, capacity: number): void {
    if (resourceId.length === 0 || !Number.isInteger(capacity) || capacity < 1) {
      throw new Error('invalid resource capacity');
    }
    this.capacities.set(resourceId, capacity);
  }

  capacity(resourceId: string): number { return this.capacities.get(resourceId) ?? 0; }

  activeOwners(resourceId: string): string[] { return (this.holders.get(resourceId) ?? []).slice(); }

  isFree(resourceId: string): boolean {
    return this.activeOwners(resourceId).length < this.capacity(resourceId);
  }

  acquire(resourceId: string, token: ManagedCancellationToken, operationId: string = ''): ManagedResourceLease {
    if (!this.capacities.has(resourceId)) throw new Error('unknown resource: ' + resourceId);
    if (token.cancelled) throw new Error('cancelled');
    let owners = this.holders.get(resourceId) ?? [];
    if (owners.length >= (this.capacities.get(resourceId) as number)) throw new Error(MANAGED_RESOURCE_BUSY);
    let owner = operationId.length > 0 ? operationId : 'lease-' + (++this.nextLeaseId).toString();
    owners.push(owner);
    this.holders.set(resourceId, owners);
    let released = false;
    return {
      release: (): void => {
        if (released) return;
        released = true;
        let current = this.holders.get(resourceId) ?? [];
        let index = current.indexOf(owner);
        if (index >= 0) {
          current.splice(index, 1);
          this.holders.set(resourceId, current);
        }
      }
    };
  }
}

interface ManagedConcurrencyEntry {
  id: number; userId: string; agentId: string; operationId: string; parentId: number; releaseRequested: boolean;
}
interface ManagedConcurrencyWaiter {
  userId: string;
  agentId: string;
  operationId: string;
  resolve: (lease: ManagedConcurrencyLease) => void;
  reject: (error: Error) => void;
  unsubscribe: () => void;
}

class ManagedConcurrencyLeaseImpl implements ManagedConcurrencyLease {
  private released: boolean = false;
  private readonly releaseEntry: () => void;
  constructor(releaseEntry: () => void) { this.releaseEntry = releaseEntry; }
  release(): void {
    if (this.released) return;
    this.released = true;
    this.releaseEntry();
  }
}

export class ManagedConcurrencyLimiter implements ManagedConcurrencyPort {
  private readonly limits: ManagedConcurrencyLimits;
  private readonly maxPending: number;
  private active: ManagedConcurrencyEntry[] = [];
  private pending: ManagedConcurrencyWaiter[] = [];
  private nextId: number = 0;
  constructor(limits: ManagedConcurrencyLimits) {
    let maxPending = limits.maxPending ?? 32;
    if (!Number.isInteger(limits.global) || !Number.isInteger(limits.user) || !Number.isInteger(limits.agent) ||
      limits.global < 1 || limits.user < 1 || limits.agent < 1 || !Number.isInteger(maxPending) || maxPending < 0) {
      throw new Error('invalid concurrency limits');
    }
    this.limits = { global: limits.global, user: limits.user, agent: limits.agent };
    this.maxPending = maxPending;
  }
  activeCount(): number { return this.active.length; }
  pendingCount(): number { return this.pending.length; }

  acquire(userId: string, agentId: string, token: ManagedCancellationToken, operationId: string = ''): Promise<ManagedConcurrencyLease> {
    if (userId.length === 0 || agentId.length === 0) return Promise.reject(new Error('concurrency owner required'));
    if (token.cancelled) return Promise.reject(new Error('cancelled'));
    return new Promise<ManagedConcurrencyLease>((resolve: (lease: ManagedConcurrencyLease) => void,
      reject: (error: Error) => void): void => {
      if (operationId.length > 0 && (this.active.some((entry: ManagedConcurrencyEntry): boolean => entry.operationId === operationId) ||
        this.pending.some((entry: ManagedConcurrencyWaiter): boolean => entry.operationId === operationId))) {
        reject(new Error('duplicate operation ID')); return;
      }
      let waiter: ManagedConcurrencyWaiter = { userId: userId, agentId: agentId, operationId: operationId, resolve: resolve, reject: reject,
        unsubscribe: (): void => {} };
      if (this.pending.length >= this.maxPending && !this.canRun(waiter)) {
        reject(new Error(MANAGED_CONCURRENCY_BUSY));
        return;
      }
      this.pending.push(waiter);
      waiter.unsubscribe = token.subscribe((): void => {
        let index = this.pending.indexOf(waiter);
        if (index < 0) return;
        this.pending.splice(index, 1);
        reject(new Error('cancelled'));
        this.drain();
      });
      this.drain();
    });
  }

  acquireChild(userId: string, agentId: string, parentOperationId: string,
    token: ManagedCancellationToken, operationId: string = ''): Promise<ManagedConcurrencyLease> {
    if (token.cancelled) return Promise.reject(new Error('cancelled'));
    if (userId.length === 0 || agentId.length === 0 || parentOperationId.length === 0) {
      return Promise.reject(new Error('concurrency owner required'));
    }
    let parent = this.active.find((entry: ManagedConcurrencyEntry): boolean =>
      entry.operationId === parentOperationId && entry.userId === userId && !entry.releaseRequested);
    if (parent === undefined) return Promise.reject(new Error('parent concurrency lease unavailable'));
    let ancestor: ManagedConcurrencyEntry | undefined = parent;
    while (ancestor !== undefined && ancestor.parentId !== 0) {
      let parentId = ancestor.parentId;
      ancestor = this.active.find((entry: ManagedConcurrencyEntry): boolean => entry.id === parentId);
      if (ancestor === undefined || ancestor.releaseRequested) return Promise.reject(new Error('parent concurrency lease unavailable'));
    }
    if (operationId.length > 0 && (this.active.some((entry: ManagedConcurrencyEntry): boolean => entry.operationId === operationId) ||
      this.pending.some((entry: ManagedConcurrencyWaiter): boolean => entry.operationId === operationId))) {
      return Promise.reject(new Error('duplicate operation ID'));
    }
    if (this.active.filter((entry: ManagedConcurrencyEntry): boolean => entry.agentId === agentId).length >= this.limits.agent) {
      return Promise.reject(new Error(MANAGED_CONCURRENCY_BUSY));
    }
    let entry: ManagedConcurrencyEntry = { id: ++this.nextId, userId: userId, agentId: agentId,
      operationId: operationId, parentId: parent.id, releaseRequested: false };
    this.active.push(entry);
    return Promise.resolve(new ManagedConcurrencyLeaseImpl((): void => { this.releaseEntry(entry); }));
  }

  private releaseEntry(entry: ManagedConcurrencyEntry): void {
    if (this.active.some((item: ManagedConcurrencyEntry): boolean => item.parentId === entry.id)) {
      entry.releaseRequested = true;
      return;
    }
    this.active = this.active.filter((item: ManagedConcurrencyEntry): boolean => item.id !== entry.id);
    if (entry.parentId !== 0) {
      let parent = this.active.find((item: ManagedConcurrencyEntry): boolean => item.id === entry.parentId);
      if (parent !== undefined && parent.releaseRequested &&
        !this.active.some((item: ManagedConcurrencyEntry): boolean => item.parentId === entry.parentId)) {
        this.releaseEntry(parent);
        return;
      }
    }
    this.drain();
  }

  private canRun(waiter: ManagedConcurrencyWaiter): boolean {
    let userCount = 0;
    let agentCount = 0;
    for (let i = 0; i < this.active.length; i++) {
      if (this.active[i].parentId === 0 && this.active[i].userId === waiter.userId) userCount++;
      if (this.active[i].agentId === waiter.agentId) agentCount++;
    }
    return this.active.filter((entry: ManagedConcurrencyEntry): boolean => entry.parentId === 0).length < this.limits.global &&
      userCount < this.limits.user && agentCount < this.limits.agent;
  }

  private drain(): void {
    let index = 0;
    while (index < this.pending.length) {
      let waiter = this.pending[index];
      if (!this.canRun(waiter)) { index++; continue; }
      this.pending.splice(index, 1);
      waiter.unsubscribe();
      let entry: ManagedConcurrencyEntry = { id: ++this.nextId, userId: waiter.userId, agentId: waiter.agentId,
        operationId: waiter.operationId, parentId: 0, releaseRequested: false };
      this.active.push(entry);
      waiter.resolve(new ManagedConcurrencyLeaseImpl((): void => {
        this.releaseEntry(entry);
      }));
    }
  }
}
