import { MainChatViewModel, MainChatSendCallbacks } from './MainChatViewModel';
import { ChatVoiceMetadata } from '../../domain/chat/VoiceInteractionTypes';

export interface ChatConversationActionBindings {
  input: () => string;
  images: () => string[];
  thinking: () => boolean;
  voice?: ChatVoiceMetadata;
  callbacks: MainChatSendCallbacks;
  onCancel: (cancelled: boolean) => void;
  log: (message: string) => void;
}

export class ChatConversationActions {
  private readonly chat: MainChatViewModel;
  private readonly bindings: ChatConversationActionBindings;
  constructor(chat: MainChatViewModel, bindings: ChatConversationActionBindings) {
    this.chat = chat;
    this.bindings = bindings;
  }
  async send(): Promise<void> {
    await this.chat.sendWithPreflight(this.bindings.input, this.bindings.images(), this.bindings.thinking,
      this.bindings.callbacks, this.bindings.voice);
  }
  cancel(): void {
    let cancelled = this.chat.cancel();
    this.bindings.onCancel(cancelled);
    if (cancelled) this.bindings.log('ReAct 云端聊天取消：已中断当前 HTTP 请求。');
  }
}
