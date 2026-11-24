import { CloudChatMessage } from '../model/CloudModelPort';

export abstract class ChatSystemPromptContextPort {
  abstract userProfileBlock(): string;
  abstract indexedProfileMarkdown(): string;
  abstract routingBlock(): string;
  abstract reportProfileReadFailure(error: Error): void;
}

export abstract class ChatSystemPromptPort {
  abstract systemMessage(): CloudChatMessage;
}
