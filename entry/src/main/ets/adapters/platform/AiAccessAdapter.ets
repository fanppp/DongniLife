import { UIContext } from '@kit.ArkUI';
import { AiAccessPort, AiAuthorizationPort } from '../../ports/platform/AiAccessPort';
import { AiServiceAccess } from '../../utils/AiServiceAccess';
import { AiLoginGuard } from '../../components/AiLoginGuard';

export class AiAccessAdapter implements AiAccessPort {
  private readonly context: () => UIContext;
  constructor(context: () => UIContext) { this.context = context; }
  isAllowed(): boolean { return AiServiceAccess.isAllowed(); }
  ensure(showPrompt: boolean): boolean { return AiLoginGuard.ensure(this.context(), showPrompt); }
}

export class AiAuthorizationAdapter implements AiAuthorizationPort {
  isAllowed(): boolean { return AiServiceAccess.isAllowed(); }
}
