import { FileStorePort } from '../../agent-core/ports/AgentPorts';
import { AgentSandbox } from '../../services/agent/AgentSandbox';
import { AtomicTextWriter } from './AtomicTextWriter';

export class SandboxFileStoreAdapter implements FileStorePort {
  private sandbox: AgentSandbox;

  constructor(sandbox: AgentSandbox) { this.sandbox = sandbox; }

  async read(path: string): Promise<string | null> {
    return this.sandbox.exists(path) ? this.sandbox.readText(path, '') : null;
  }

  async write(path: string, content: string): Promise<void> { this.sandbox.writeText(path, content); }

  async writeAtomic(path: string, content: string): Promise<void> {
    await AtomicTextWriter.write(this.sandbox.storageRef(), this.sandbox.resolve(path), content);
  }

  async exists(path: string): Promise<boolean> { return this.sandbox.exists(path); }

  async delete(path: string): Promise<void> {
    // DataManagerStorage exposes deletion through its validated absolute reference.
    this.sandbox.storageRef().removeFile(this.sandbox.resolve(path));
  }
}
