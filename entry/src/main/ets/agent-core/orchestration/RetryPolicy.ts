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

export async function withRetry<T>(operation: () => Promise<T>, policy: RetryPolicy): Promise<T> {
  let attempt = 0;
  while (true) {
    try {
      return await operation();
    } catch (error) {
      attempt += 1;
      let err = error as Error;
      if (!policy.shouldRetry(err, attempt)) {
        throw err;
      }
      let delay = policy instanceof DefaultRetryPolicy ? policy.delayMs(attempt - 1) : 0;
      if (delay > 0) {
        await new Promise<void>((resolve): void => { setTimeout(resolve, delay); });
      }
    }
  }
}
