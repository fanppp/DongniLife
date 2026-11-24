export class AgentOperationCancelledError extends Error {
  constructor() {
    super('Agent operation cancelled.');
    this.name = 'AgentOperationCancelledError';
  }
}
