import { util } from '@kit.ArkTS';
import { ChatMessageIdPort } from '../../ports/chat/ChatMessageIdPort';

export class ChatMessageIdAdapter implements ChatMessageIdPort {
  nextId(): string { return util.generateRandomUUID(true); }
}
