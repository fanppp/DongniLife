export interface MainPageLifecycleSnapshot { visible: boolean; }

export class MainPageLifecycleViewModel {
  private instanceValue: number = 0;
  private foregroundValue: number = 0;
  private disposedValue: boolean = false;
  private visibleValue: boolean = false;

  get instance(): number { return this.instanceValue; }
  get generation(): number { return this.foregroundValue; }
  get disposed(): boolean { return this.disposedValue; }
  get visible(): boolean { return this.visibleValue; }
  viewSnapshot(): MainPageLifecycleSnapshot { return { visible: this.visibleValue }; }

  appear(): void { this.disposedValue = false; this.instanceValue += 1; }
  show(): boolean {
    if (this.disposedValue) return false;
    this.visibleValue = true;
    return true;
  }
  hide(): void { this.visibleValue = false; this.foregroundValue += 1; }
  dispose(): boolean {
    if (this.disposedValue) return false;
    this.disposedValue = true;
    this.visibleValue = false;
    this.instanceValue += 1;
    this.foregroundValue += 1;
    return true;
  }
}
