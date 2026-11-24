import { FileStorePort } from '../ports/AgentPorts';
import { MigrationChain, VersionedDocument } from './SchemaMigration';

export class VersionedDocumentStore {
  private static pending: WeakMap<FileStorePort, Map<string, Promise<void>>> =
    new WeakMap<FileStorePort, Map<string, Promise<void>>>();
  private files: FileStorePort;
  private migrations: MigrationChain;
  private targetVersion: number;

  constructor(files: FileStorePort, migrations: MigrationChain, targetVersion: number) {
    if (!Number.isSafeInteger(targetVersion) || targetVersion <= 0) throw new Error('Target schema version must be a positive integer.');
    this.files = files;
    this.migrations = migrations;
    this.targetVersion = targetVersion;
  }

  load(path: string): Promise<VersionedDocument | null> {
    return this.serialize<VersionedDocument | null>(path, (): Promise<VersionedDocument | null> => this.loadOnce(path));
  }

  private async loadOnce(path: string): Promise<VersionedDocument | null> {
    let raw = await this.files.read(path);
    if (raw === null) return null;
    let document = JSON.parse(raw) as VersionedDocument;
    if (document.schemaVersion === undefined) throw new Error('Versioned document has no schemaVersion.');
    let originalVersion = document.schemaVersion;
    let migrated = this.migrations.migrate(document, this.targetVersion);
    if (migrated.schemaVersion !== originalVersion) {
      await this.writeAtomic(path, JSON.stringify(migrated));
    }
    return migrated;
  }

  save(path: string, document: VersionedDocument): Promise<void> {
    if (document.schemaVersion !== this.targetVersion) {
      return Promise.reject(new Error('Document schema version mismatch: expected ' + this.targetVersion.toString()));
    }
    let content = JSON.stringify(document);
    return this.serialize<void>(path, (): Promise<void> => this.writeAtomic(path, content));
  }

  private serialize<T>(path: string, action: () => Promise<T>): Promise<T> {
    let paths = VersionedDocumentStore.pending.get(this.files);
    if (paths === undefined) {
      paths = new Map<string, Promise<void>>();
      VersionedDocumentStore.pending.set(this.files, paths);
    }
    let previous = paths.get(path);
    let ready = previous === undefined ? Promise.resolve() : previous;
    let work = ready.then(action);
    let tail = work.then((): void => {}, (_error: Error): void => {});
    paths.set(path, tail);
    let queue = paths;
    return work.finally((): void => { if (queue.get(path) === tail) queue.delete(path); });
  }

  private async writeAtomic(path: string, content: string): Promise<void> {
    if (this.files.writeAtomic === undefined) throw new Error('Atomic document writes are not configured.');
    await this.files.writeAtomic(path, content);
  }
}
