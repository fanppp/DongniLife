export interface HomeDateRefreshPort {
  start(callback: () => void): void;
  stop(): void;
}
