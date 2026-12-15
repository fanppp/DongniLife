// 当前规划任务的取消作用域：Harness 开始执行任务时放入取消令牌，地图请求据此响应取消；
// 任务结束或被取代后清空，避免上一任务的令牌误伤下一任务。
import type { ManagedCancellationToken } from '../../agent-core/runtime/OperationLifecycle';

export class TravelCancellationScope {
  private token: ManagedCancellationToken | null = null;

  current(): ManagedCancellationToken | null { return this.token; }

  attach(token: ManagedCancellationToken): void { this.token = token; }

  detach(token: ManagedCancellationToken): void {
    if (this.token === token) this.token = null;
  }
}
