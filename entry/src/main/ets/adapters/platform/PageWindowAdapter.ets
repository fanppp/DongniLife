import { UIContext } from '@kit.ArkUI';
import { PageWindowPort } from '../../ports/platform/PageWindowPort';
import { applyPageStatusBar } from '../../utils/PageStatusBar';

export class PageWindowAdapter implements PageWindowPort {
  private readonly context: () => UIContext;
  constructor(context: () => UIContext) { this.context = context; }
  apply(backgroundColor: string, navigationBarColor: string): void {
    applyPageStatusBar(this.context(), backgroundColor, navigationBarColor);
  }
}
