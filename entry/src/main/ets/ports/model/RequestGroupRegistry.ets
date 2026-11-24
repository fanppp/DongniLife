interface RequestGroupEntry<T> {
  request: T;
  operationId: string;
  cancellationRequested: boolean;
}

export class RequestGroupRegistry<T> {
  private entries: RequestGroupEntry<T>[] = [];
  private cancelledOperations: Set<string> = new Set<string>();
  private drainListeners: Map<string, (() => void)[]> = new Map<string, (() => void)[]>();

  register(request: T, operationId: string): boolean {
    if (operationId.length > 0 && this.cancelledOperations.has(operationId)) return false;
    this.entries.push({ request: request, operationId: operationId, cancellationRequested: false });
    return true;
  }

  unregister(request: T): void {
    let removed = this.entries.filter((entry: RequestGroupEntry<T>): boolean => entry.request === request);
    this.entries = this.entries.filter((entry: RequestGroupEntry<T>): boolean => entry.request !== request);
    for (let i = 0; i < removed.length; i++) this.notifyDrained(removed[i].operationId);
  }

  onDrained(operationId: string, listener: () => void): void {
    if (operationId.length === 0) return;
    if (!this.entries.some((entry: RequestGroupEntry<T>): boolean => entry.operationId === operationId)) {
      listener();
      return;
    }
    let listeners = this.drainListeners.get(operationId) ?? [];
    listeners.push(listener);
    this.drainListeners.set(operationId, listeners);
  }

  private notifyDrained(operationId: string): void {
    if (this.entries.some((entry: RequestGroupEntry<T>): boolean => entry.operationId === operationId)) return;
    let listeners = this.drainListeners.get(operationId);
    if (listeners === undefined) return;
    this.drainListeners.delete(operationId);
    listeners.forEach((listener: () => void): void => { try { listener(); } catch (_error) {} });
  }

  isCancelled(operationId: string): boolean {
    return operationId.length > 0 && this.cancelledOperations.has(operationId);
  }

  takeOperation(operationId: string): T[] {
    if (operationId.length === 0) return [];
    this.cancelledOperations.add(operationId);
    let selected = this.entries.filter((entry: RequestGroupEntry<T>): boolean =>
      entry.operationId === operationId && !entry.cancellationRequested);
    selected.forEach((entry: RequestGroupEntry<T>): void => { entry.cancellationRequested = true; });
    return selected.map((entry: RequestGroupEntry<T>): T => entry.request);
  }

  finishOperation(operationId: string): boolean {
    if (this.entries.some((entry: RequestGroupEntry<T>): boolean => entry.operationId === operationId)) return false;
    this.cancelledOperations.delete(operationId);
    return true;
  }

  takeAll(): T[] {
    let selected = this.entries.filter((entry: RequestGroupEntry<T>): boolean => !entry.cancellationRequested);
    selected.forEach((entry: RequestGroupEntry<T>): void => { entry.cancellationRequested = true; });
    return selected.map((entry: RequestGroupEntry<T>): T => entry.request);
  }
}
