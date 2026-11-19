import { AgentScope, AgentScopeConfig } from '../runtime/AgentScope';

export interface AgentScopeFactoryInput {
  agentId: string;
  userId: string;
  sessionId: string;
  runId: string;
  parentRunId?: string;
}

export class AgentScopeFactory {
  create(input: AgentScopeFactoryInput): AgentScope {
    let prefix = input.agentId + '/' + input.userId + '/' + input.sessionId;
    let config: AgentScopeConfig = {
      agentId: input.agentId,
      userId: input.userId,
      sessionNamespace: prefix + '/session',
      memoryNamespace: prefix + '/memory',
      auditNamespace: prefix + '/audit',
      runId: input.runId,
      parentRunId: input.parentRunId,
      permissionScope: prefix + '/permissions'
    };
    return new AgentScope(config);
  }
}
