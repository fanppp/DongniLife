export abstract class SyncMetricsPort {
  abstract mark(stage: string): void;
  abstract finish(success: boolean): void;
}

export abstract class SyncMetricsFactoryPort {
  abstract create(): SyncMetricsPort;
}
