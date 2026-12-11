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
  /** 为需要长时间运行的工具（如操作手机设备）延长本轮对话的时限；当前没有进行中的对话时返回 false。 */
  extendDeadline(_durationMs: number): boolean { return false; }
  /** 把本轮对话的时限至少延长“从现在起 remainingMs”；用于跟随某个长任务的剩余时限。 */
  extendDeadlineBy(_remainingMs: number): boolean { return false; }
}
