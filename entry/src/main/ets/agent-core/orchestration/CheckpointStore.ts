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
  expiresAt?: number;
  consumed?: boolean;
}

export const DEFAULT_CHECKPOINT_TTL_MS: number = 24 * 60 * 60 * 1000;

export interface CheckpointStore {
  save(checkpoint: AgentCheckpoint, scope: AgentScope): Promise<void>;
  load(checkpointId: string, scope: AgentScope): Promise<AgentCheckpoint | null>;
  claim(checkpoint: AgentCheckpoint, scope: AgentScope): Promise<boolean>;
  delete(checkpointId: string, scope: AgentScope): Promise<void>;
}

export class NoopCheckpointStore implements CheckpointStore {
  async save(_checkpoint: AgentCheckpoint, _scope: AgentScope): Promise<void> {
    throw new Error('Checkpoint persistence is not configured.');
  }
  async load(_checkpointId: string, _scope: AgentScope): Promise<AgentCheckpoint | null> { return null; }
  async claim(_checkpoint: AgentCheckpoint, _scope: AgentScope): Promise<boolean> { return false; }
  async delete(_checkpointId: string, _scope: AgentScope): Promise<void> { }
}
