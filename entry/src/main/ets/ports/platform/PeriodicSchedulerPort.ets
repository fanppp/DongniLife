export interface PeriodicTimerHandle {
  cancel(): void;
}

export interface PeriodicSchedulerPort {
  every(delayMs: number, callback: () => void): PeriodicTimerHandle;
}
