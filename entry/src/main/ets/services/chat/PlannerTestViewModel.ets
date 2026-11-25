import { ModelOperationRunnerPort } from '../../ports/model/ModelOperationRunnerPort';

export interface PlannerTestPreflight {
  authorize: () => boolean;
  configured: () => boolean;
  isBusy: () => boolean;
  endpoint: () => string;
}
export interface PlannerTestCallbacks {
  busy: (busy: boolean) => void;
  log: (message: string, replace: boolean) => void;
}

export class PlannerTestViewModel {
  private generation: number = 0;
  private running: boolean = false;
  private readonly runner: ModelOperationRunnerPort;
  private readonly request: (operationId: string) => Promise<string>;
  private readonly preflight: PlannerTestPreflight | null;
  constructor(runner: ModelOperationRunnerPort, request: (operationId: string) => Promise<string>,
    preflight: PlannerTestPreflight | null = null) {
    this.runner = runner;
    this.request = request;
    this.preflight = preflight;
  }
  isRunning(): boolean { return this.running; }
  cancel(onBusy?: (busy: boolean) => void): void {
    let wasRunning = this.running;
    let generation = ++this.generation;
    this.running = false;
    try { this.runner.cancelAll(); } finally {
      if (wasRunning && generation === this.generation && onBusy !== undefined) onBusy(false);
    }
  }
  settleCleanup(): Promise<boolean> { return this.runner.settleCleanup(); }
  async execute(callbacks: PlannerTestCallbacks): Promise<void> {
    let preflight = this.preflight;
    if (preflight === null) throw new Error('Planner preflight is not configured');
    let generation = this.generation;
    if (!preflight.authorize() || generation !== this.generation) return;
    let configured = preflight.configured();
    if (generation !== this.generation) return;
    if (!configured) { callbacks.log('配置不完整：请先填写 Planner 服务地址和 API Key。', true); return; }
    if (preflight.isBusy() || generation !== this.generation) return;
    let endpoint = preflight.endpoint();
    if (generation !== this.generation) return;
    callbacks.log('测试 Planner：' + endpoint, true);
    if (generation !== this.generation || preflight.isBusy() || generation !== this.generation) return;
    await this.run(callbacks.busy, (result: string, failed: boolean): void => {
      callbacks.log(failed ? 'Planner 连接失败：' + result : 'Planner 测试返回：\n' + result, false);
    });
  }
  private publishResult(callback: (content: string, failed: boolean) => void, content: string, failed: boolean): void {
    try { callback(content, failed); } catch (_error) {}
  }
  private async run(onBusy: (busy: boolean) => void, onResult: (content: string, failed: boolean) => void): Promise<void> {
    if (this.running) return;
    this.running = true;
    let generation = ++this.generation;
    try {
      onBusy(true);
      if (generation !== this.generation) return;
      let result = await this.runner.run<string>((operationId: string, _accepts: () => boolean): Promise<string> =>
        this.request(operationId));
      if (generation === this.generation) this.publishResult(onResult, result, false);
    } catch (error) {
      if (generation === this.generation) this.publishResult(onResult, (error as Error).message, true);
    } finally {
      if (generation === this.generation) { this.running = false; onBusy(false); }
    }
  }
}
