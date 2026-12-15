import { AgentScope, AgentScopeConfig } from '../runtime/AgentScope';

export interface AgentScopeFactoryInput {
  agentId: string;
  userId: string;
  sessionId: string;
  runId: string;
  parentRunId?: string;
  traceId?: string;
  namespaceUserId?: string;
}

export class AgentScopeFactory {
  create(input: AgentScopeFactoryInput): AgentScope {
    let prefix = input.agentId + '/' + (input.namespaceUserId ?? input.userId) + '/' + input.sessionId;
    let config: AgentScopeConfig = {
      agentId: input.agentId,
      userId: input.userId,
      sessionId: input.sessionId,
      sessionNamespace: prefix + '/session',
      memoryNamespace: prefix + '/memory',
      auditNamespace: prefix + '/audit',
      runId: input.runId,
      parentRunId: input.parentRunId,
      traceId: input.traceId,
      permissionScope: prefix + '/permissions'
    };
    return new AgentScope(config);
  }
}
