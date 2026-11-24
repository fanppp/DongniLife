import { common } from '@kit.AbilityKit';
import { PageBootstrapPort } from '../../ports/home/PageBootstrapPort';
import { DebugSettings } from '../../utils/DebugSettings';
import { publishUserProfilePromptBlock } from '../../utils/UserProfilePrompt';

export class PageBootstrapAdapter implements PageBootstrapPort {
  private readonly context: () => common.UIAbilityContext;
  constructor(context: () => common.UIAbilityContext) { this.context = context; }
  initializeDebug(): void { DebugSettings.initialize(this.context()); }
  publishProfilePrompt(): void { publishUserProfilePromptBlock(this.context()); }
}
