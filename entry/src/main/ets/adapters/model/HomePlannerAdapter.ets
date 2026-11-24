import { HomePlannerMessage, HomePlannerPort } from '../../ports/model/HomePlannerPort';
import { CloudChatMessage } from '../../ports/model/CloudModelPort';
import { CloudModelConfig } from '../../ports/model/CloudModelConfig';
import { MainCloudGateway } from '../../ports/model/MainCloudGateway';

export class HomePlannerAdapter implements HomePlannerPort {
  private readonly client: MainCloudGateway;
  private readonly config: CloudModelConfig;
  private readonly operationId: string | undefined;

  constructor(client: MainCloudGateway, config: CloudModelConfig, operationId?: string) {
    this.client = client;
    this.config = config;
    this.operationId = operationId;
  }

  completePrompt(prompt: string): Promise<string> {
    return this.client.chatPlanner(prompt, this.config, this.operationId);
  }

  completeMessages(messages: HomePlannerMessage[]): Promise<string> {
    let request = messages.map((item: HomePlannerMessage): CloudChatMessage =>
      ({ role: item.role, content: item.content }));
    return this.client.chatPlannerMessages(request, this.config, this.operationId);
  }
}
