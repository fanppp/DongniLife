export interface AgentErrorData {
  code: string;
  retryable: boolean;
  userMessage: string;
  component: string;
  agentId: string;
  runId: string;
  cause?: string;
}

export class AgentError extends Error {
  readonly data: AgentErrorData;

  constructor(data: AgentErrorData) {
    super(data.userMessage);
    this.name = 'AgentError';
    this.data = data;
  }
}
