export interface LoopGuardPolicy {
  maxIdenticalResults: number;
  maxAdjacentCalls: number;
  maxFailedIterations: number;
}

export const DEFAULT_LOOP_GUARD_POLICY: LoopGuardPolicy = {
  maxIdenticalResults: 3,
  maxAdjacentCalls: 3,
  maxFailedIterations: 5
};

export const LOOP_CALL_BLOCKED_MESSAGE: string =
  '检测到重复的工具调用：同一工具以相同参数反复执行并得到相同结果，本次调用未执行。' +
  '请更换参数或改用其他做法；若任务无法完成，请如实告知用户。';

export class LoopGuard {
  private policy: LoopGuardPolicy;
  private lastOutcomes: Map<string, string> = new Map<string, string>();
  private identicalCounts: Map<string, number> = new Map<string, number>();
  private adjacentCounts: Map<string, number> = new Map<string, number>();
  private lastCallKey: string = '';
  private failedIterations: number = 0;
  private iterationHasResult: boolean = false;
  private iterationAllFailed: boolean = true;

  constructor(policy: LoopGuardPolicy = DEFAULT_LOOP_GUARD_POLICY) {
    this.policy = policy;
  }

  shouldBlock(toolName: string, argumentsText: string): boolean {
    let key = this.callKey(toolName, argumentsText);
    let identical = this.identicalCounts.get(key);
    let adjacent = this.adjacentCounts.get(key);
    return (identical !== undefined && identical >= this.policy.maxIdenticalResults) ||
      (adjacent !== undefined && adjacent >= this.policy.maxAdjacentCalls);
  }

  recordResult(toolName: string, argumentsText: string, success: boolean, content: string): void {
    this.iterationHasResult = true;
    this.iterationAllFailed = this.iterationAllFailed && !success;
    let key = this.callKey(toolName, argumentsText);
    let outcome = (success ? 'ok:' : 'error:') + content;
    let identical = this.lastOutcomes.get(key) === outcome ? this.nextCount(this.identicalCounts.get(key)) : 1;
    let adjacent = this.lastCallKey === key ? this.nextCount(this.adjacentCounts.get(key)) : 1;
    this.lastOutcomes.set(key, outcome);
    this.identicalCounts.set(key, identical);
    this.adjacentCounts.set(key, adjacent);
    this.lastCallKey = key;
  }

  recordBlocked(): void {
    this.iterationHasResult = true;
  }

  endIteration(): boolean {
    let stop = false;
    if (this.iterationHasResult && this.iterationAllFailed) {
      this.failedIterations += 1;
      stop = this.failedIterations >= this.policy.maxFailedIterations;
    } else {
      this.failedIterations = 0;
    }
    this.iterationHasResult = false;
    this.iterationAllFailed = true;
    return stop;
  }

  private nextCount(current: number | undefined): number {
    return current === undefined ? 2 : current + 1;
  }

  private callKey(toolName: string, argumentsText: string): string {
    return toolName + '\n' + argumentsText;
  }
}
