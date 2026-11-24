import { CloudChatCompletionOptions, CloudChatMessage, CloudModelPort } from './CloudModelPort';
import { CloudModelConfig } from './CloudModelConfig';

export interface MainCloudGateway extends CloudModelPort {
  chatCompletionText(options: CloudChatCompletionOptions): Promise<string>;
  chatPlanner(prompt: string, config: CloudModelConfig, operationId?: string): Promise<string>;
  chatPlannerMessages(messages: CloudChatMessage[], config: CloudModelConfig, operationId?: string): Promise<string>;
  finishOperation(operationId: string): boolean;
  onOperationDrained?(operationId: string, listener: () => void): void;
}
