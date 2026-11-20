export class MainChatRunStateService {
  private running: boolean = false;
  private cancellationRequested: boolean = false;

  get isRunning(): boolean { return this.running; }
  get cancelRequested(): boolean { return this.cancellationRequested; }

  begin(): boolean {
    if (this.running) return false;
    this.running = true;
    this.cancellationRequested = false;
    return true;
  }

  requestCancel(): boolean {
    if (!this.running) return false;
    this.cancellationRequested = true;
    return true;
  }

  finish(): void {
    this.running = false;
    this.cancellationRequested = false;
  }
}
