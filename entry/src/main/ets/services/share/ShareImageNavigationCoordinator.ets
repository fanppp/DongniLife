import { ManagedScheduledTask, ManagedScheduler } from '../../agent-core/runtime/OperationLifecycle';
import { ShareImageNavigationPort, ShareImageRoutePort } from '../../ports/share/ShareImageNavigationPort';

export class ShareImageNavigationCoordinator extends ShareImageNavigationPort {
  private readonly scheduler: ManagedScheduler;
  private readonly route: ShareImageRoutePort;
  private task: ManagedScheduledTask | null = null;
  private visible: boolean = false;
  private disposed: boolean = false;
  private generation: number = 0;
  private opening: boolean = false;
  private lastOpened: string = '';

  constructor(scheduler: ManagedScheduler, route: ShareImageRoutePort) {
    super();
    this.scheduler = scheduler; this.route = route;
  }

  show(): void {
    if (this.disposed) return;
    this.visible = true;
    this.schedule(300);
  }
  hide(): void { this.visible = false; this.cancelTimer(); }
  dispose(): void { this.disposed = true; this.hide(); }
  requestChanged(raw: string): void {
    if (raw.length === 0) { this.lastOpened = ''; return; }
    if (this.visible && !this.disposed) this.schedule(0);
  }
  consumeSaveRequest(token: string): boolean {
    return !this.disposed && this.route.consumeSaveRequest(token);
  }

  private cancelTimer(): void {
    this.generation++;
    if (this.task !== null) this.task.cancel();
    this.task = null;
  }
  private schedule(delayMs: number): void {
    this.cancelTimer();
    let generation = this.generation;
    this.task = this.scheduler.schedule(delayMs, (): void => {
      if (this.disposed || !this.visible || generation !== this.generation) return;
      this.task = null;
      this.dispatch();
    });
  }
  private async dispatch(): Promise<void> {
    if (this.opening || this.disposed || !this.visible) return;
    let raw = this.route.readPending();
    if (raw.length === 0) { this.lastOpened = ''; return; }
    if (raw === this.lastOpened) return;
    this.opening = true;
    this.lastOpened = raw;
    try { await this.route.open(raw); }
    catch (_error) { if (this.lastOpened === raw) this.lastOpened = ''; }
    finally {
      this.opening = false;
      if (this.visible && !this.disposed && this.route.readPending() !== raw) this.schedule(0);
    }
  }
}
