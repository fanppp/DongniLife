import { MemoryPort, MemoryRecord } from '../agent-core/plugins/memory/MemoryPlugin';
import { AgentScope } from '../agent-core/runtime/AgentScope';
import { SubAgentMemory } from '../agents/SubAgentMemory';

export class SubAgentMemoryPluginAdapter implements MemoryPort {
  private memory: SubAgentMemory;

  constructor(memory: SubAgentMemory) {
    this.memory = memory;
  }

  async digest(_scope: AgentScope): Promise<string> {
    return this.memory.promptDigest();
  }

  async save(record: MemoryRecord, _scope: AgentScope): Promise<void> {
    await this.memory.add(record.text, record.source);
  }
}
