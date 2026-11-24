import { FileStorePort } from '../../agent-core/ports/AgentPorts';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { AtomicTextWriter } from './AtomicTextWriter';

export class DataManagerFileStoreAdapter implements FileStorePort {
  private storage: DataManagerStorage;
  private root: string;

  constructor(storage: DataManagerStorage, root: string) {
    this.storage = storage;
    this.root = root;
  }

  async read(path: string): Promise<string | null> {
    let absolute = this.absolute(path);
    return this.storage.exists(absolute) ? this.storage.readText(absolute, '') : null;
  }

  async write(path: string, content: string): Promise<void> {
    this.storage.writeText(this.absolute(path), content);
  }

  async writeAtomic(path: string, content: string): Promise<void> {
    await AtomicTextWriter.write(this.storage, this.absolute(path), content);
  }

  async exists(path: string): Promise<boolean> { return this.storage.exists(this.absolute(path)); }

  async delete(path: string): Promise<void> { this.storage.removeFile(this.absolute(path)); }

  private absolute(path: string): string { return this.storage.join(this.root, path); }
}
