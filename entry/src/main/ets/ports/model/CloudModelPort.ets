export interface CloudImageUrl { url: string; }
export interface CloudTextPart { type: string; text: string; }
export interface CloudImagePart { type: string; image_url: CloudImageUrl; }
export type CloudContentPart = CloudTextPart | CloudImagePart;
export interface CloudToolCallFunction { name: string; arguments: string; }
export interface CloudToolCall { id: string; type: string; function: CloudToolCallFunction; }
export interface CloudChatMessage {
  role: string;
  content: string | CloudContentPart[];
  tool_call_id?: string;
  tool_calls?: CloudToolCall[];
  name?: string;
  reasoning_content?: string;
}
export interface CloudChatTemplateKwargs { enable_thinking: boolean; }
export interface CloudChatToolFunctionDefinition { name: string; description: string; parameters: Object; strict?: boolean; }
export interface CloudChatToolDefinition { type: string; function: CloudChatToolFunctionDefinition; }
export interface CloudChatCompletionOptions {
  operationId?: string;
  baseUrl: string;
  apiKey: string;
  messages: CloudChatMessage[];
  temperature?: number;
  model?: string;
  maxTokens?: number;
  readTimeout?: number;
  logResponseContent?: boolean;
  separateReasoning?: boolean;
  chatTemplateKwargs?: CloudChatTemplateKwargs;
  top_p?: number;
  top_k?: number;
  min_p?: number;
  presence_penalty?: number;
  repetition_penalty?: number;
  tools?: CloudChatToolDefinition[];
  toolChoice?: string;
}
export type CloudChatStreamDeltaHandler = (delta: string) => void;
export interface CloudChatStreamProgress {
  phase: string;
  responseCode: number;
  receivedBytes: number;
  contentChars: number;
  reasoningChars: number;
  contentDelta: string;
  reasoningDelta: string;
  finishReason: string;
}
export interface CloudChatCompletionStreamCallbacks {
  onContentDelta?: CloudChatStreamDeltaHandler;
  onProgress?: (progress: CloudChatStreamProgress) => void;
  onDataProgress?: (progress: CloudChatStreamProgress) => void;
}
export interface CloudChatCompletionResult {
  content: string;
  toolCalls: CloudToolCall[];
  finishReason: string;
  assistantMessage: CloudChatMessage;
}
export interface CloudModelPort {
  chatCompletion(options: CloudChatCompletionOptions): Promise<CloudChatCompletionResult>;
  chatCompletionStream(options: CloudChatCompletionOptions,
    callbacks: CloudChatCompletionStreamCallbacks): Promise<CloudChatCompletionResult>;
  cancelActiveRequests(): void;
  cancelOperation(operationId: string): void;
  finishOperation?(operationId: string): boolean;
  onOperationDrained?(operationId: string, listener: () => void): void;
}
