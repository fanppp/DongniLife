import { CloudConfigPort } from '../../ports/model/CloudConfigPort';
import { CloudModelConfig, cloudPlannerApiKey, cloudDeciderApiKey } from '../../ports/model/CloudModelConfig';
import { DataManagerModelConfig } from '../../domain/data/SyncTypes';
import { readChatCloudConfig } from '../../utils/ChatCloudConfig';

export class CloudConfigAdapter implements CloudConfigPort {
  read(): CloudModelConfig { return readChatCloudConfig(); }
  syncModel(): DataManagerModelConfig {
    let config = this.read();
    return { baseUrl: config.plannerBaseUrl, apiKey: cloudPlannerApiKey(config), model: config.plannerModel,
      enabled: config.plannerBaseUrl.trim().length > 0 };
  }
  plannerReady(): boolean {
    let config = this.read();
    return config.plannerBaseUrl.trim().length > 0 && cloudPlannerApiKey(config).trim().length > 0;
  }
  chatReady(): boolean {
    let config = this.read();
    return config.plannerBaseUrl.trim().length > 0 && config.deciderBaseUrl.trim().length > 0 &&
      cloudPlannerApiKey(config).trim().length > 0 && cloudDeciderApiKey(config).trim().length > 0;
  }
}
