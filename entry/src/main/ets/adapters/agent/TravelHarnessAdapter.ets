import { TaskExecutionContext, TaskManager } from '../../agent-core/task/TaskManager';
import type { ManagedCancellationToken } from '../../agent-core/runtime/OperationLifecycle';
import type { TravelCancellationScope } from './TravelCancellationScope';
import type { TravelHarnessPort, TravelHarnessTermination } from '../../domain/travel/TravelPlanningService';
import type { TravelTaskSignal } from '../../domain/travel/TravelPlanningPipeline';

// 旅游规划任务接入共享 Harness（设计 §6）：时限、取消、执行席位和任务级审计都在 TaskManager，
// 规划服务只负责排队、检查点和攻略本身。任务归属的账号来自宿主会话。

/** Harness 的终止原因换成规划服务使用的结局归类。 */
function terminationOf(termination: string): TravelHarnessTermination {
  if (termination === 'completed') return 'completed';
  if (termination === 'cancelled_by_user') return 'cancelled_by_user';
  if (termination === 'deadline_exceeded') return 'deadline_exceeded';
  if (termination === 'login_revoked') return 'login_revoked';
  if (termination === 'app_disposed') return 'app_disposed';
  return 'failed';
}

/** 把 Harness 的取消令牌转成规划管线使用的取消信号。 */
class HarnessTravelSignal implements TravelTaskSignal {
  private readonly cancellation: ManagedCancellationToken;

  constructor(cancellation: ManagedCancellationToken) {
    this.cancellation = cancellation;
  }

  get cancelled(): boolean { return this.cancellation.cancelled; }

  throwIfCancelled(): void {
    if (this.cancellation.cancelled) throw new Error('规划已取消');
  }

  onCancel(listener: () => void): () => void {
    return this.cancellation.subscribe(listener);
  }
}

export class TravelHarnessAdapter implements TravelHarnessPort {
  private readonly runningIds = new Map<string, string>();
  private readonly taskManager: TaskManager;
  private readonly accountKey: () => string;
  private readonly cancellation: TravelCancellationScope;

  constructor(taskManager: TaskManager, accountKey: () => string, cancellation: TravelCancellationScope) {
    this.taskManager = taskManager;
    this.accountKey = accountKey;
    this.cancellation = cancellation;
  }

  async submit(taskId: string, sessionId: string, goal: string,
    executor: (signal: TravelTaskSignal) => Promise<void>): Promise<TravelHarnessTermination> {
    let result = await this.taskManager.run<void>(
      { kind: 'travel_plan', source: 'chat', sessionId: sessionId, goal: goal, accountKey: this.accountKey() },
      async (context: TaskExecutionContext): Promise<void> => {
        this.runningIds.set(taskId, context.taskId);
        this.cancellation.attach(context.cancellation);
        try {
          await executor(new HarnessTravelSignal(context.cancellation));
        } finally {
          this.runningIds.delete(taskId);
          this.cancellation.detach(context.cancellation);
        }
      });
    // 执行席位被同类任务占用时 Harness 不会运行执行器，按失败归类，规划服务会提示稍后重试。
    return terminationOf(result.termination);
  }

  cancel(taskId: string): boolean {
    const runtimeId = this.runningIds.get(taskId);
    return runtimeId !== undefined && this.taskManager.cancel(runtimeId);
  }
}
