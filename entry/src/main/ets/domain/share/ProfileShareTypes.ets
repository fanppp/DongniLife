export interface AiGeneratedContentMetadata {
  generatedContent: boolean;
  contentProperty: string;
  serviceProvider: string;
  contentId: string;
  generatedAt: string;
  explicitLabel: string;
}

export interface ProfileShareEnvelope {
  schemaVersion: number;
  typeId: string;
  appId: string;
  appName: string;
  generatedAt: string;
  profileText: string;
  profile: Object;
  aiGenerated: boolean;
  aiContentMetadata: AiGeneratedContentMetadata;
}
