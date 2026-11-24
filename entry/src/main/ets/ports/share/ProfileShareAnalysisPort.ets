export interface ProfileShareAnalysisConfig {
  baseUrl: string;
  apiKey: string;
  model: string;
}

export abstract class ProfileShareAnalysisPort {
  abstract cancel(): void;
  abstract settleCleanup(): Promise<boolean>;
  abstract analyze(localProfile: string, remoteProfile: string, config: ProfileShareAnalysisConfig,
    onContentDelta: (delta: string) => void): Promise<string>;
}

export abstract class ProfileShareStreamPort {
  abstract begin(sessionId: string, messageId: string): void;
  abstract schedule(sessionId: string, messageId: string, content: string): void;
  abstract finish(sessionId: string, messageId: string, content: string): void;
  abstract cancel(): void;
  abstract dispose(): void;
}
