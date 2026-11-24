export interface ModelOperationRunnerPort {
  cancelAll(): void;
  settleCleanup(): Promise<boolean>;
  run<T>(action: (operationId: string, acceptsEvents: () => boolean) => Promise<T>): Promise<T>;
}
