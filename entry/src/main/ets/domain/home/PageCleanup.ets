export interface PageCleanupAction {
  name: string;
  run: () => void;
}

export function runPageCleanup(actions: PageCleanupAction[], report: (name: string, error: Error) => void): void {
  for (let i = 0; i < actions.length; i++) {
    try { actions[i].run(); }
    catch (error) {
      try { report(actions[i].name, error as Error); } catch (_error) {}
    }
  }
}
