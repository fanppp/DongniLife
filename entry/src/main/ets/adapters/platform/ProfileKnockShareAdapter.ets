import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { ProfileKnockShareCallbacks, ProfileKnockSharePort } from '../../ports/share/ProfileKnockSharePort';
import { ProfileKnockShareService } from '../../utils/ProfileKnockShareService';

export class ProfileKnockShareAdapter implements ProfileKnockSharePort {
  private readonly context: () => common.UIAbilityContext;
  private readonly service: ProfileKnockShareService;
  private generation: number = 0;
  private disposed: boolean = false;
  private pending: Promise<void>[] = [];
  constructor(context: () => common.UIAbilityContext, service: ProfileKnockShareService) {
    this.context = context; this.service = service;
  }
  initialize(filesDir: string, callbacks: ProfileKnockShareCallbacks): Promise<void> {
    let finish: () => void = (): void => {};
    let tracked = new Promise<void>((resolve: () => void): void => { finish = resolve; });
    this.pending.push(tracked);
    tracked.then((): void => { this.pending = this.pending.filter((item: Promise<void>): boolean => item !== tracked); });
    let work = this.initializeWork(filesDir, callbacks);
    work.then((): void => finish(), (_error: Error): void => finish());
    return work;
  }
  private async initializeWork(filesDir: string, callbacks: ProfileKnockShareCallbacks): Promise<void> {
    if (this.disposed) return;
    let generation = ++this.generation;
    let mainWindow = await window.getLastWindow(this.context());
    if (this.disposed || generation !== this.generation) return;
    this.service.configure({ filesDir: filesDir, windowId: mainWindow.getWindowProperties().id,
      buildLocalProfile: callbacks.buildLocalProfile, onProfileReceived: callbacks.onProfileReceived,
      onLog: callbacks.onLog });
  }
  dispose(): void {
    if (this.disposed) return;
    this.disposed = true; this.generation++;
    this.service.dispose();
  }
  async settleCleanup(): Promise<boolean> {
    await Promise.all(this.pending.slice());
    let clean = await this.service.settleCleanup();
    return clean && this.pending.length === 0;
  }
}
