import { RunCancellationToken } from './CancellationToken';

export class RunController {
  private runningValue: boolean = false;
  private pauseValue: boolean = false;
  private tokenValue: RunCancellationToken | null = null;
  private releasePermit: (() => void) | null = null;

  get isRunning(): boolean { return this.runningValue; }
  get token(): RunCancellationToken | null { return this.tokenValue; }
  get pauseRequested(): boolean { return this.pauseValue; }
  begin(): void { if (this.runningValue) throw new Error('Agent runtime is already running.'); this.runningValue = true; this.pauseValue = false; }
  attachToken(token: RunCancellationToken): void { this.tokenValue = token; }
  attachPermit(release: (() => void) | null): void { this.releasePermit = release; }
  requestPause(): void { if (this.runningValue) this.pauseValue = true; }
  cancel(): void { this.tokenValue?.cancel(); }
  finish(): void {
    let release = this.releasePermit;
    this.tokenValue = null; this.releasePermit = null; this.runningValue = false; this.pauseValue = false;
    if (release !== null) release();
  }
}
