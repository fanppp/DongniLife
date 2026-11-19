export type CircuitState = 'closed' | 'open' | 'half-open';
import { ClockPort } from '../ports/AgentPorts';

export interface CircuitBreakerOptions {
  failureThreshold: number;
  openDurationMs: number;
}

export class CircuitBreaker {
  private state: CircuitState = 'closed';
  private failures: number = 0;
  private openedAt: number = 0;
  private probeInFlight: boolean = false;
  private options: CircuitBreakerOptions;
  private clock?: ClockPort;

  constructor(options?: Partial<CircuitBreakerOptions>, clock?: ClockPort) {
    this.clock = clock;
    this.options = {
      failureThreshold: options?.failureThreshold === undefined ? 3 : Math.max(1, options.failureThreshold),
      openDurationMs: options?.openDurationMs === undefined ? 10000 : Math.max(1, options.openDurationMs)
    };
  }

  get currentState(): CircuitState {
    this.refresh();
    return this.state;
  }

  async execute<T>(operation: () => Promise<T>): Promise<T> {
    this.refresh();
    if (this.state === 'open' || (this.state === 'half-open' && this.probeInFlight)) {
      throw new Error('Circuit breaker is open.');
    }
    if (this.state === 'half-open') {
      this.probeInFlight = true;
    }
    try {
      let result = await operation();
      this.failures = 0;
      this.state = 'closed';
      this.probeInFlight = false;
      return result;
    } catch (error) {
      this.probeInFlight = false;
      this.failures += 1;
      if (this.failures >= this.options.failureThreshold) {
        this.state = 'open';
        this.openedAt = this.now();
      }
      throw error as Error;
    }
  }

  private refresh(): void {
    if (this.state === 'open' && this.now() - this.openedAt >= this.options.openDurationMs) {
      this.state = 'half-open';
      this.probeInFlight = false;
    }
  }

  private now(): number {
    return this.clock === undefined ? new Date().getTime() : this.clock.now();
  }
}
