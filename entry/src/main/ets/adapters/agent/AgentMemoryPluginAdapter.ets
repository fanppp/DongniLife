import { MemoryPort, MemoryRecord } from '../../agent-core/plugins/memory/MemoryPlugin';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { AgentMemory } from '../../services/agent/AgentMemory';

export class AgentMemoryPluginAdapter implements MemoryPort {
  private memory: AgentMemory;

  constructor(memory: AgentMemory) {
    this.memory = memory;
  }

  async digest(_scope: AgentScope): Promise<string> {
    return this.memory.promptDigest();
  }

  async save(record: MemoryRecord, _scope: AgentScope): Promise<void> {
    await this.memory.add(record.text, record.source);
  }
}
