export interface ChatSummarySourceMessage {
  role: string;
  content: string;
}

export interface ChatSummaryPort {
  summarize(systemPrompt: string, userPrompt: string): Promise<string>;
}
