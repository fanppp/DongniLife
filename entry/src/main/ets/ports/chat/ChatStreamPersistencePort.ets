export abstract class ChatStreamPersistencePort {
  abstract reset(): void;
  abstract schedule(sessionId: string, messageId: string, content: string, trace: string[]): void;
  abstract finish(sessionId: string, messageId: string, content: string, trace: string[]): void;
  abstract clearPendingPersistence(): void;
  abstract dispose(): void;
}
