export interface CancellationToken {
  readonly isCancelled: boolean;
  throwIfCancelled(): void;
  onCancel(listener: () => void): () => void;
}

export class RunCancellationToken implements CancellationToken {
  private cancelled: boolean = false;
  private listeners: (() => void)[] = [];

  get isCancelled(): boolean {
    return this.cancelled;
  }

  cancel(): void {
    if (this.cancelled) {
      return;
    }
    this.cancelled = true;
    let listeners = this.listeners.slice();
    this.listeners = [];
    for (let i = 0; i < listeners.length; i++) {
      try {
        listeners[i]();
      } catch (_error) {
        // Cancellation must continue even if a listener fails.
      }
    }
  }

  throwIfCancelled(): void {
    if (this.cancelled) {
      throw new Error('Agent run cancelled.');
    }
  }

  onCancel(listener: () => void): () => void {
    if (this.cancelled) {
      listener();
      return (): void => {};
    }
    this.listeners.push(listener);
    return (): void => {
      this.listeners = this.listeners.filter((item: () => void): boolean => item !== listener);
    };
  }
}
