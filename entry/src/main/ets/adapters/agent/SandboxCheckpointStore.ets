import { CheckpointStore, AgentCheckpoint } from '../../agent-core/orchestration/CheckpointStore';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { AgentSandbox } from '../../services/agent/AgentSandbox';

export class SandboxCheckpointStore implements CheckpointStore {
  private sandbox: AgentSandbox;

  constructor(sandbox: AgentSandbox) {
    this.sandbox = sandbox;
    this.sandbox.storageRef().ensureDir(this.sandbox.resolve('checkpoints'));
  }

  async save(checkpoint: AgentCheckpoint, _scope: AgentScope): Promise<void> {
    this.sandbox.writeJsonAtomic('checkpoints/' + this.safeId(checkpoint.checkpointId) + '.json', checkpoint as Object);
  }

  async load(checkpointId: string, _scope: AgentScope): Promise<AgentCheckpoint | null> {
    let path = 'checkpoints/' + this.safeId(checkpointId) + '.json';
    if (!this.sandbox.exists(path)) {
      return null;
    }
    return this.sandbox.readJson<AgentCheckpoint | null>(path, null);
  }

  async delete(checkpointId: string, _scope: AgentScope): Promise<void> {
    // DataManagerStorage has no portable unlink port here; overwrite is avoided.
    // Checkpoint retention is bounded by the run namespace and cleaned with the sandbox.
    void checkpointId;
  }

  private safeId(value: string): string {
    return value.replace(/[^a-zA-Z0-9_-]/g, '_');
  }
}
