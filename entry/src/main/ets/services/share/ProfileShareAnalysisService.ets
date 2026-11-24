import { CloudChatCompletionOptions, CloudChatMessage } from '../../ports/model/CloudModelPort';
import { MainCloudGateway } from '../../ports/model/MainCloudGateway';
import { ModelOperationRunnerPort } from '../../ports/model/ModelOperationRunnerPort';
import { ProfileShareAnalysisConfig, ProfileShareAnalysisPort } from '../../ports/share/ProfileShareAnalysisPort';
export { ProfileShareAnalysisConfig } from '../../ports/share/ProfileShareAnalysisPort';

export class ProfileShareAnalysisService extends ProfileShareAnalysisPort {
  private readonly client: MainCloudGateway;
  private readonly runner: ModelOperationRunnerPort;
  constructor(client: MainCloudGateway, runner: ModelOperationRunnerPort) {
    super();
    this.client = client;
    this.runner = runner;
  }
  cancel(): void { this.runner.cancelAll(); }
  settleCleanup(): Promise<boolean> { return this.runner.settleCleanup(); }

  async analyze(localProfile: string, remoteProfile: string, config: ProfileShareAnalysisConfig,
    onContentDelta: (delta: string) => void): Promise<string> {
    return this.runner.run<string>((operationId: string, acceptsEvents: () => boolean): Promise<string> =>
      this.request(localProfile, remoteProfile, config, onContentDelta, operationId, acceptsEvents));
  }

  private async request(localProfile: string, remoteProfile: string, config: ProfileShareAnalysisConfig,
    onContentDelta: (delta: string) => void, operationId: string, acceptsEvents: () => boolean): Promise<string> {
    let options: CloudChatCompletionOptions = {
      operationId: operationId,
      baseUrl: config.baseUrl,
      apiKey: config.apiKey,
      messages: this.messages(localProfile, remoteProfile),
      temperature: 0.2,
      model: config.model,
      maxTokens: 2048,
      readTimeout: 120000,
      chatTemplateKwargs: { enable_thinking: false }
    };
    let result = await this.client.chatCompletionStream(options, { onContentDelta: (delta: string): void => {
      if (acceptsEvents()) onContentDelta(delta);
    } });
    return result.content;
  }

  private messages(localProfile: string, remoteProfile: string): CloudChatMessage[] {
    let systemPrompt = '你是一个谨慎的用户画像同频分析助手。你只能根据输入的两份画像摘要分析相似度，' +
      '不要编造未出现的事实，不要输出隐私原文，不要给出医疗、金融、法律等高风险判断。' +
      '请用中文输出 Markdown，包含：同频分(0-100)、核心同频点、关键差异、分数原因、适合一起做的事。';
    let userPrompt = '本机用户画像摘要：\n' + this.limit(localProfile, 12000) +
      '\n\n对方用户画像摘要：\n' + this.limit(remoteProfile, 12000) +
      '\n\n请生成一份面向双方用户都能阅读的同频报告。';
    return [{ role: 'system', content: systemPrompt }, { role: 'user', content: userPrompt }];
  }

  private limit(text: string, maxLength: number): string {
    let value = text.trim();
    return value.length <= maxLength ? value : value.substring(0, maxLength - 3) + '...';
  }
}
