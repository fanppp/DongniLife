import { FileStorePort } from '../ports/AgentPorts';
import { MigrationChain, VersionedDocument } from './SchemaMigration';

export class VersionedDocumentStore {
  private files: FileStorePort;
  private migrations: MigrationChain;
  private targetVersion: number;

  constructor(files: FileStorePort, migrations: MigrationChain, targetVersion: number) {
    if (targetVersion <= 0) throw new Error('Target schema version must be positive.');
    this.files = files;
    this.migrations = migrations;
    this.targetVersion = targetVersion;
  }

  async load(path: string): Promise<VersionedDocument | null> {
    let raw = await this.files.read(path);
    if (raw === null) return null;
    let document = JSON.parse(raw) as VersionedDocument;
    if (document.schemaVersion === undefined) throw new Error('Versioned document has no schemaVersion.');
    let migrated = this.migrations.migrate(document, this.targetVersion);
    if (migrated.schemaVersion !== document.schemaVersion) {
      await this.files.write(path, JSON.stringify(migrated));
    }
    return migrated;
  }

  async save(path: string, document: VersionedDocument): Promise<void> {
    if (document.schemaVersion !== this.targetVersion) {
      throw new Error('Document schema version mismatch: expected ' + this.targetVersion.toString());
    }
    await this.files.write(path, JSON.stringify(document));
  }
}
