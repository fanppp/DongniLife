export interface CloudModelConfig {
  plannerBaseUrl: string;
  plannerModel: string;
  plannerApiKey?: string;
  deciderBaseUrl: string;
  deciderApiKey?: string;
  apiKey: string;
  deciderModel: string;
  mcpBaseUrl?: string;
  mcpApiKey?: string;
}

export function cloudPlannerApiKey(config: CloudModelConfig): string {
  return config.plannerApiKey === undefined ? config.apiKey.trim() : config.plannerApiKey.trim();
}

export function cloudDeciderApiKey(config: CloudModelConfig): string {
  return config.deciderApiKey === undefined ? config.apiKey.trim() : config.deciderApiKey.trim();
}
