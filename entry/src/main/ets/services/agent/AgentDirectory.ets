import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { AgentSandbox } from './AgentSandbox';
import { AgentMemoryEntry } from './AgentMemory';
import { AgentAuditRecord, AgentOverview } from './AgentTypes';
import { AgentModuleManifest } from '../../agent-core/module/AgentModule';
import { LegacyAuditRecord, normalizeAgentAuditRecord } from '../../domain/agent/AgentAuditMigration';

interface AgentMemoryFile { entries: AgentMemoryEntry[]; }

/** Read-only directory projection for all registered Agent modules. */
export class AgentDirectory {
  private manifests: AgentModuleManifest[] = [];
  private storage: DataManagerStorage;

  constructor(storage: DataManagerStorage) { this.storage = storage; }

  register(manifest: AgentModuleManifest): void {
    if (this.get(manifest.id) !== null) throw new Error('agent already registered: ' + manifest.id);
    this.manifests.push(manifest);
  }

  get(agentId: string): AgentModuleManifest | null {
    for (let i = 0; i < this.manifests.length; i++) if (this.manifests[i].id === agentId) return this.manifests[i];
    return null;
  }

  readMemory(agentId: string, filesDir: string): AgentMemoryEntry[] {
    if (this.get(agentId) === null) return [];
    let sandbox = new AgentSandbox(filesDir, agentId, this.storage);
    let fallback: AgentMemoryFile = { entries: [] };
    return sandbox.readJson<AgentMemoryFile>('memory/memory.json', fallback).entries.slice();
  }

  listAuditFiles(agentId: string, filesDir: string): string[] {
    if (this.get(agentId) === null) return [];
    return new AgentSandbox(filesDir, agentId, this.storage).listDir('audit');
  }

  readAuditRecord(agentId: string, filesDir: string, runId: string): AgentAuditRecord | null {
    if (this.get(agentId) === null) return null;
    let sandbox = new AgentSandbox(filesDir, agentId, this.storage);
    let path = 'audit/' + runId + '.json';
    if (!sandbox.exists(path)) return null;
    return normalizeAgentAuditRecord(sandbox.readJson<LegacyAuditRecord | null>(path, null), agentId, runId);
  }

  overviews(filesDir: string): AgentOverview[] {
    let result: AgentOverview[] = [];
    for (let i = 0; i < this.manifests.length; i++) {
      let manifest = this.manifests[i];
      let auditFiles = this.listAuditFiles(manifest.id, filesDir);
      result.push({ id: manifest.id, displayName: manifest.displayName, description: manifest.description,
        memoryCount: this.readMemory(manifest.id, filesDir).length,
        auditCount: auditFiles.filter((name: string): boolean => !name.startsWith('eval-')).length });
    }
    return result;
  }
}
