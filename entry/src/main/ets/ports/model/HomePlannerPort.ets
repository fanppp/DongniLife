export interface HomePlannerMessage {
  role: string;
  content: string;
}

export interface HomePlannerPort {
  completePrompt(prompt: string): Promise<string>;
  completeMessages(messages: HomePlannerMessage[]): Promise<string>;
}
