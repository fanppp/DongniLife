import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { SubAgentSandbox } from './SubAgentSandbox';
import { SubAgentMemoryEntry } from './SubAgentMemory';
import { SubAgentAuditRecord, SubAgentOverview, SubAgentSpec } from './SubAgentTypes';

// 注册表（设计稿 §6）：register/get/list + 主 Agent 只读访问入口。
// Registry 不提供任何跨 agent 写入口——写只能发生在该 agent 自己的 run 内。

const AGENT_ID_PATTERN = /^[a-z0-9-]+$/;

export class SubAgentRegistry {
  private specs: SubAgentSpec[] = [];
  private storage: DataManagerStorage;

  constructor(storage: DataManagerStorage) {
    this.storage = storage;
  }

  register(spec: SubAgentSpec): void {
    if (!AGENT_ID_PATTERN.test(spec.id)) {
      throw new Error('invalid sub agent id: ' + spec.id);
    }
    // 显式重复注册报错，不静默替换。
    if (this.get(spec.id) !== null) {
      throw new Error('sub agent already registered: ' + spec.id);
    }
    this.specs.push(spec);
  }

  get(agentId: string): SubAgentSpec | null {
    for (let i = 0; i < this.specs.length; i++) {
      if (this.specs[i].id === agentId) {
        return this.specs[i];
      }
    }
    return null;
  }

  list(): SubAgentSpec[] {
    return this.specs.slice();
  }

  // —— 主 Agent 只读访问（设计稿 §6） ——

  readMemory(agentId: string, filesDir: string): SubAgentMemoryEntry[] {
    let spec = this.get(agentId);
    if (spec === null) {
      return [];
    }
    let sandbox = new SubAgentSandbox(filesDir, agentId, this.storage);
    let fallback: SubAgentMemoryFileFallback = { entries: [] };
    let file = sandbox.readJson<SubAgentMemoryFileFallback>('memory/memory.json', fallback);
    return file.entries.slice();
  }

  listAuditFiles(agentId: string, filesDir: string): string[] {
    let spec = this.get(agentId);
    if (spec === null) {
      return [];
    }
    let sandbox = new SubAgentSandbox(filesDir, agentId, this.storage);
    return sandbox.listDir('audit');
  }

  readAuditRecord(agentId: string, filesDir: string, runId: string): SubAgentAuditRecord | null {
    let spec = this.get(agentId);
    if (spec === null) {
      return null;
    }
    let sandbox = new SubAgentSandbox(filesDir, agentId, this.storage);
    let relative = 'audit/' + runId + '.json';
    if (!sandbox.exists(relative)) {
      return null;
    }
    // 孤儿 running 记录（崩溃 run）视为未完成：仍然返回，由读取方按 finishReason 过滤。
    return sandbox.readJson<SubAgentAuditRecord | null>(relative, null);
  }

  /** 智能体页列表数据源：每个子 Agent 的概览 + 记忆/审计计数（全部只读）。 */
  overviews(filesDir: string): SubAgentOverview[] {
    let result: SubAgentOverview[] = [];
    for (let i = 0; i < this.specs.length; i++) {
      let spec = this.specs[i];
      let auditFiles = this.listAuditFiles(spec.id, filesDir);
      let overview: SubAgentOverview = {
        id: spec.id,
        displayName: spec.displayName,
        description: spec.description,
        memoryCount: this.readMemory(spec.id, filesDir).length,
        auditCount: auditFiles.filter((name: string): boolean => !name.startsWith('eval-')).length
      };
      result.push(overview);
    }
    return result;
  }
}

interface SubAgentMemoryFileFallback {
  entries: SubAgentMemoryEntry[];
}
