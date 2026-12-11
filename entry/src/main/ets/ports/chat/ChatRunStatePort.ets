import { ManagedAbortReason, ManagedCancellationToken } from '../../agent-core/runtime/OperationLifecycle';

export abstract class ChatRunStatePort implements ManagedCancellationToken {
  abstract get cancelled(): boolean;
  abstract get reason(): ManagedAbortReason | null;
  abstract subscribe(listener: () => void): () => void;
  abstract get generation(): number;
  abstract get operationId(): string;
  abstract get isDisposed(): boolean;
  abstract get cancelRequested(): boolean;
  abstract get timedOut(): boolean;
  abstract acceptsEvents(generation: number): boolean;
  abstract requireActive(generation: number): void;
  abstract requestCancel(): boolean;
  abstract revokeAll(): void;
  abstract dispose(): void;
  abstract settlePrevious(): Promise<boolean>;
  abstract run(action: () => Promise<void>, onAccepted?: () => void): Promise<boolean>;
}
