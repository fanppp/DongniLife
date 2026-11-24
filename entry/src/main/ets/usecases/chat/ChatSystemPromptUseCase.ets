import { CloudChatMessage } from '../../ports/model/CloudModelPort';
import { ChatSystemPromptContextPort, ChatSystemPromptPort } from '../../ports/chat/ChatSystemPromptPort';
import { MainChatPromptService } from './MainChatPromptService';

export class ChatSystemPromptUseCase extends ChatSystemPromptPort {
  private readonly context: ChatSystemPromptContextPort;
  constructor(context: ChatSystemPromptContextPort) { super(); this.context = context; }

  systemMessage(): CloudChatMessage {
    let indexedProfile = '';
    try { indexedProfile = this.context.indexedProfileMarkdown().trim(); }
    catch (error) { this.context.reportProfileReadFailure(error as Error); }
    return MainChatPromptService.systemMessage({
      userProfileBlock: this.context.userProfileBlock(),
      indexedProfileMarkdown: indexedProfile,
      routingBlock: this.context.routingBlock()
    });
  }
}
