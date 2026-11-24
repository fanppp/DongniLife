export interface VersionedDocument {
  schemaVersion: number;
  [key: string]: Object;
}

export interface SchemaMigration {
  readonly fromVersion: number;
  readonly toVersion: number;
  migrate(document: VersionedDocument): VersionedDocument;
}

export class MigrationChain {
  private migrations: SchemaMigration[];

  constructor(migrations: SchemaMigration[]) {
    for (let i = 0; i < migrations.length; i++) {
      if (!Number.isSafeInteger(migrations[i].fromVersion) || migrations[i].fromVersion < 1 ||
        !Number.isSafeInteger(migrations[i].toVersion) || migrations[i].toVersion < 1) {
        throw new Error('Schema versions must be positive integers.');
      }
      if (migrations[i].fromVersion >= migrations[i].toVersion) {
        throw new Error('Schema migration must increase version.');
      }
      for (let j = 0; j < i; j++) {
        if (migrations[j].fromVersion === migrations[i].fromVersion) {
          throw new Error('Duplicate schema migration source version.');
        }
      }
    }
    this.migrations = migrations.slice().sort((left: SchemaMigration, right: SchemaMigration): number =>
      left.fromVersion - right.fromVersion);
  }

  migrate(document: VersionedDocument, targetVersion: number): VersionedDocument {
    if (!Number.isSafeInteger(document.schemaVersion) || document.schemaVersion < 1 ||
      !Number.isSafeInteger(targetVersion) || targetVersion < 1) {
      throw new Error('Schema versions must be positive integers.');
    }
    let current = document;
    let steps = 0;
    while (current.schemaVersion < targetVersion) {
      steps += 1;
      if (steps > this.migrations.length + 1) {
        throw new Error('Schema migration chain exceeded maximum steps.');
      }
      let migration = this.find(current.schemaVersion);
      if (migration === null) {
        throw new Error('No schema migration from version ' + current.schemaVersion.toString());
      }
      if (migration.toVersion > targetVersion) throw new Error('Schema migration exceeds target version.');
      current = migration.migrate(current);
      if (current.schemaVersion !== migration.toVersion) {
        throw new Error('Migration did not produce version ' + migration.toVersion.toString());
      }
    }
    if (current.schemaVersion > targetVersion) {
      throw new Error('Document schema version is newer than target.');
    }
    return current;
  }

  private find(version: number): SchemaMigration | null {
    for (let i = 0; i < this.migrations.length; i++) {
      if (this.migrations[i].fromVersion === version) {
        return this.migrations[i];
      }
    }
    return null;
  }
}
