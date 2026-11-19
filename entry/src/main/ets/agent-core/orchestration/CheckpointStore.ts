import { AgentScope } from '../runtime/AgentScope';
import { RuntimeMessage } from '../runtime/AgentRuntimeTypes';

export interface AgentCheckpoint {
  schemaVersion: number;
  checkpointId: string;
  agentId: string;
  scopeNamespace: string;
  runId: string;
  iteration: number;
  messages: RuntimeMessage[];
  toolCallCount: number;
  finishReason: string;
  createdAt: number;
}

export interface CheckpointStore {
  save(checkpoint: AgentCheckpoint, scope: AgentScope): Promise<void>;
  load(checkpointId: string, scope: AgentScope): Promise<AgentCheckpoint | null>;
  delete(checkpointId: string, scope: AgentScope): Promise<void>;
}

export class NoopCheckpointStore implements CheckpointStore {
  async save(_checkpoint: AgentCheckpoint, _scope: AgentScope): Promise<void> { }
  async load(_checkpointId: string, _scope: AgentScope): Promise<AgentCheckpoint | null> { return null; }
  async delete(_checkpointId: string, _scope: AgentScope): Promise<void> { }
}
