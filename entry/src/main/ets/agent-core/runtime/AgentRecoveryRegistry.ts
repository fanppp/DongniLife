export class AgentRecoveryRegistry {
  private pending: Array<() => Promise<boolean>> = [];

  track(retry: () => Promise<boolean>): () => void {
    this.pending.push(retry);
    return (): void => { this.pending = this.pending.filter((item: () => Promise<boolean>): boolean => item !== retry); };
  }

  async recoverAll(): Promise<void> {
    let snapshot = this.pending.slice();
    let firstError: Error | null = null;
    for (let i = 0; i < snapshot.length; i++) {
      try {
        await snapshot[i]();
        this.pending = this.pending.filter((item: () => Promise<boolean>): boolean => item !== snapshot[i]);
      } catch (error) {
        if (firstError === null) firstError = error as Error;
      }
    }
    if (firstError !== null) throw firstError;
  }
}
