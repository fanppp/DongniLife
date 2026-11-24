import { CheckpointStore, AgentCheckpoint } from '../../agent-core/orchestration/CheckpointStore';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { AgentSandbox } from '../../services/agent/AgentSandbox';
import { AtomicTextWriter } from './AtomicTextWriter';
import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';

export class SandboxCheckpointStore implements CheckpointStore {
  private static pending: Map<string, Promise<void>> = new Map<string, Promise<void>>();
  private sandbox: AgentSandbox;

  constructor(sandbox: AgentSandbox) {
    this.sandbox = sandbox;
    this.sandbox.storageRef().ensureDir(this.sandbox.resolve('checkpoints'));
  }

  async save(checkpoint: AgentCheckpoint, scope: AgentScope): Promise<void> {
    let checkpointId = checkpoint.checkpointId;
    this.requireScope(checkpoint, checkpointId, scope);
    if (checkpoint.runId !== scope.runId) throw new Error('checkpoint run mismatch');
    if (checkpoint.consumed === true) throw new Error('cannot save consumed checkpoint');
    let path = this.path(checkpointId);
    let content = stringifyJsonCompat(checkpoint as Object, 2) + '\n';
    await this.serialize<void>(path, async (): Promise<void> => {
      let existing = this.readCheckpoint(checkpointId, scope);
      if (existing !== null && existing.consumed === true) throw new Error('checkpoint already consumed');
      await AtomicTextWriter.write(this.sandbox.storageRef(), this.sandbox.resolve(path), content);
    });
  }

  async load(checkpointId: string, scope: AgentScope): Promise<AgentCheckpoint | null> {
    let path = this.path(checkpointId);
    return this.serialize<AgentCheckpoint | null>(path, async (): Promise<AgentCheckpoint | null> =>
      this.readCheckpoint(checkpointId, scope));
  }

  async claim(checkpoint: AgentCheckpoint, scope: AgentScope): Promise<boolean> {
    let checkpointId = checkpoint.checkpointId;
    let path = this.path(checkpointId);
    let expected = stringifyJsonCompat(checkpoint as Object);
    return this.serialize<boolean>(path, async (): Promise<boolean> => {
      let current = this.readCheckpoint(checkpointId, scope);
      if (current === null || current.consumed === true || stringifyJsonCompat(current as Object) !== expected) return false;
      current.consumed = true;
      let content = stringifyJsonCompat(current as Object, 2) + '\n';
      await AtomicTextWriter.write(this.sandbox.storageRef(), this.sandbox.resolve(path), content);
      return true;
    });
  }

  private readCheckpoint(checkpointId: string, scope: AgentScope): AgentCheckpoint | null {
    let path = this.path(checkpointId);
    let content = this.sandbox.readTextForUpdate(path);
    if (content === null) return null;
    let checkpoint: AgentCheckpoint | null = null;
    try { checkpoint = parseJsonCompat<AgentCheckpoint | null>(content); }
    catch (_error) { throw new Error('checkpoint is unreadable'); }
    if (checkpoint === null) throw new Error('checkpoint is unreadable');
    this.requireScope(checkpoint, checkpointId, scope);
    return checkpoint;
  }

  async delete(checkpointId: string, scope: AgentScope): Promise<void> {
    let path = this.path(checkpointId);
    await this.serialize<void>(path, async (): Promise<void> => {
      if (this.readCheckpoint(checkpointId, scope) === null) return;
      this.sandbox.storageRef().removeFile(this.sandbox.resolve(path));
      if (this.sandbox.readTextForUpdate(path) !== null) throw new Error('checkpoint deletion failed');
    });
  }

  private serialize<T>(path: string, action: () => Promise<T>): Promise<T> {
    let key = this.sandbox.resolve(path);
    let previous = SandboxCheckpointStore.pending.get(key);
    let ready = previous === undefined ? Promise.resolve() : previous;
    let work = ready.then(action);
    let tail = work.then((): void => {}, (_error: Error): void => {});
    SandboxCheckpointStore.pending.set(key, tail);
    return work.finally((): void => {
      if (SandboxCheckpointStore.pending.get(key) === tail) SandboxCheckpointStore.pending.delete(key);
    });
  }

  private path(checkpointId: string): string {
    if (checkpointId.length === 0 || checkpointId.trim() !== checkpointId) throw new Error('invalid checkpoint id');
    return 'checkpoints/' + this.safeId(checkpointId) + '.json';
  }

  private requireScope(checkpoint: AgentCheckpoint, checkpointId: string, scope: AgentScope): void {
    if (checkpoint.schemaVersion !== 1) throw new Error('unsupported checkpoint version');
    if (checkpoint.checkpointId !== checkpointId || checkpoint.agentId !== scope.agentId ||
      checkpoint.scopeNamespace !== scope.sessionNamespace || typeof checkpoint.runId !== 'string' ||
      checkpoint.runId.length === 0) {
      throw new Error('checkpoint scope mismatch');
    }
  }

  private safeId(value: string): string {
    return value.replace(/[^a-zA-Z0-9_-]/g, '_');
  }
}
