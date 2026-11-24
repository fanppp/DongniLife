import { ModelOperationRunnerPort } from '../../ports/model/ModelOperationRunnerPort';

export class PlannerTestViewModel {
  private generation: number = 0;
  private running: boolean = false;
  private readonly runner: ModelOperationRunnerPort;
  private readonly request: (operationId: string) => Promise<string>;
  constructor(runner: ModelOperationRunnerPort, request: (operationId: string) => Promise<string>) {
    this.runner = runner;
    this.request = request;
  }
  isRunning(): boolean { return this.running; }
  cancel(): void { this.generation++; this.running = false; this.runner.cancelAll(); }
  settleCleanup(): Promise<boolean> { return this.runner.settleCleanup(); }
  private publishResult(callback: (content: string, failed: boolean) => void, content: string, failed: boolean): void {
    try { callback(content, failed); } catch (_error) {}
  }
  async run(onBusy: (busy: boolean) => void, onResult: (content: string, failed: boolean) => void): Promise<void> {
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
