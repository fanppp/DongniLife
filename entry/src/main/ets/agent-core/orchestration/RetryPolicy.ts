import { CancellationToken } from '../runtime/CancellationToken';

export interface RetryPolicy {
  maxAttempts: number;
  initialDelayMs: number;
  maxDelayMs: number;
  multiplier: number;
  shouldRetry(error: Error, attempt: number): boolean;
}

export class DefaultRetryPolicy implements RetryPolicy {
  maxAttempts: number;
  initialDelayMs: number;
  maxDelayMs: number;
  multiplier: number;

  constructor(maxAttempts: number = 2, initialDelayMs: number = 250, maxDelayMs: number = 5000,
    multiplier: number = 2) {
    this.maxAttempts = maxAttempts;
    this.initialDelayMs = initialDelayMs;
    this.maxDelayMs = maxDelayMs;
    this.multiplier = multiplier;
  }

  shouldRetry(error: Error, attempt: number): boolean {
    void error;
    return attempt < this.maxAttempts;
  }

  delayMs(attempt: number): number {
    return Math.min(this.maxDelayMs, this.initialDelayMs * Math.pow(this.multiplier, attempt));
  }
}

export async function withRetry<T>(operation: () => Promise<T>, policy: RetryPolicy,
  cancellation?: CancellationToken): Promise<T> {
  if (!Number.isSafeInteger(policy.maxAttempts) || policy.maxAttempts < 1) throw new Error('invalid retry attempts');
  let attempt = 0;
  while (true) {
    if (cancellation !== undefined) cancellation.throwIfCancelled();
    try {
      let result = await operation();
      if (cancellation !== undefined) cancellation.throwIfCancelled();
      return result;
    } catch (error) {
      attempt += 1;
      let err = error as Error;
      if (cancellation !== undefined) cancellation.throwIfCancelled();
      if (attempt >= policy.maxAttempts || !policy.shouldRetry(err, attempt)) {
        throw err;
      }
      let delay = policy instanceof DefaultRetryPolicy ? policy.delayMs(attempt - 1) : 0;
      if (delay > 0) {
        await retryDelay(delay, cancellation);
      }
    }
  }
}

function retryDelay(delay: number, cancellation?: CancellationToken): Promise<void> {
  if (cancellation !== undefined && cancellation.isCancelled) return Promise.reject(new Error('Agent run cancelled.'));
  return new Promise<void>((resolve, reject): void => {
    let unsubscribe: () => void = (): void => {};
    let timer = setTimeout((): void => { unsubscribe(); resolve(); }, delay);
    if (cancellation !== undefined) {
      unsubscribe = cancellation.onCancel((): void => {
        clearTimeout(timer);
        unsubscribe();
        reject(new Error('Agent run cancelled.'));
      });
    }
  });
}
