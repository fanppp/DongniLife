export interface ModelPort {
  complete(request: ModelRequest): Promise<ModelResponse>;
  stream(request: ModelRequest, listener: ModelStreamListener): Promise<ModelResponse>;
  cancel(): void;
  beginRun?(operationId: string): void;
  drain?(): Promise<void>;
}

export interface ModelRequest {
  model: string;
  messages: ModelMessage[];
  tools: ModelToolDefinition[];
  maxTokens: number;
  temperature: number;
}

export interface ModelMessage {
  role: string;
  content: string;
  imageDataUrls?: string[];
  imagePaths?: string[];
  toolCallId?: string;
  toolCalls?: ModelToolCall[];
}

export interface ModelToolDefinition {
  name: string;
  description: string;
  parameters: Object;
}

export interface ModelResponse {
  content: string;
  finishReason: string;
  toolCalls: ModelToolCall[];
}

export interface ModelToolCall {
  id: string;
  name: string;
  argumentsText: string;
}

export interface ModelStreamListener {
  onContentDelta(delta: string): void;
  onThinkingDelta?(delta: string): void;
}

export interface ClockPort {
  now(): number;
}

export interface FileStorePort {
  read(path: string): Promise<string | null>;
  write(path: string, content: string): Promise<void>;
  writeAtomic?(path: string, content: string): Promise<void>;
  exists(path: string): Promise<boolean>;
  delete(path: string): Promise<void>;
}

export interface PermissionPort {
  check(capability: string, scope: string): Promise<boolean>;
}

export interface DisposableResource {
  dispose(): Promise<void>;
}
