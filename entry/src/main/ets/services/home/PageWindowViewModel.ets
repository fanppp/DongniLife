import { PageWindowPort } from '../../ports/platform/PageWindowPort';

export class PageWindowViewModel {
  private readonly window: PageWindowPort;
  private backgroundColor: string = '';
  private navigationBarColor: string = '';
  constructor(window: PageWindowPort) { this.window = window; }
  update(backgroundColor: string, navigationBarColor: string): void {
    if (backgroundColor === this.backgroundColor && navigationBarColor === this.navigationBarColor) return;
    this.window.apply(backgroundColor, navigationBarColor);
    this.backgroundColor = backgroundColor;
    this.navigationBarColor = navigationBarColor;
  }
  invalidate(): void { this.backgroundColor = ''; this.navigationBarColor = ''; }
  restore(): void { this.window.apply('#FFFFFF', '#FFFFFF'); }
}
