import { ChatSummaryPort } from '../../ports/model/ChatSummaryPort';
import { CloudChatCompletionOptions } from '../../ports/model/CloudModelPort';
import { CloudModelConfig, cloudPlannerApiKey } from '../../ports/model/CloudModelConfig';
import { MainCloudGateway } from '../../ports/model/MainCloudGateway';

export class ChatSummaryAdapter implements ChatSummaryPort {
  private readonly client: MainCloudGateway;
  private readonly config: CloudModelConfig;
  private readonly operationId: string;
  constructor(client: MainCloudGateway, config: CloudModelConfig, operationId: string) {
    this.client = client;
    this.config = config;
    this.operationId = operationId;
  }

  summarize(systemPrompt: string, userPrompt: string): Promise<string> {
    let options: CloudChatCompletionOptions = {
      operationId: this.operationId,
      baseUrl: this.config.plannerBaseUrl,
      apiKey: cloudPlannerApiKey(this.config),
      messages: [{ role: 'system', content: systemPrompt }, { role: 'user', content: userPrompt }],
      temperature: 0.7, maxTokens: 4096, readTimeout: 120000, top_p: 0.8, top_k: 20,
      min_p: 0.0, presence_penalty: 1.5, repetition_penalty: 1.0,
      chatTemplateKwargs: { enable_thinking: false }
    };
    return this.client.chatCompletionText(options);
  }
}
