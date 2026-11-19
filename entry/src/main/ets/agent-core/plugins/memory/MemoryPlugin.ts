import { AgentPlugin, AgentPluginContext } from '../../runtime/AgentPlugin';

export interface MemoryRecord {
  id: string;
  text: string;
  source: string;
  createdAt: number;
}

export interface MemoryPort {
  digest(scope: AgentPluginContext['scope']): Promise<string>;
  save(record: MemoryRecord, scope: AgentPluginContext['scope']): Promise<void>;
}

export interface MemoryMessage {
  role?: string;
  content?: string;
}

export class MemoryPlugin implements AgentPlugin {
  readonly id: string;
  readonly failureMode: 'fail-open' | 'fail-closed' = 'fail-open';
  private memory: MemoryPort;

  constructor(id: string, memory: MemoryPort) {
    this.id = id;
    this.memory = memory;
  }

  async beforeContext(messages: Object[], context: AgentPluginContext): Promise<Object[]> {
    let digest = await this.memory.digest(context.scope);
    if (digest.length === 0) {
      return messages;
    }
    let memoryMessage: MemoryMessage = {
      role: 'system',
      content: '# Agent 长期记忆\n' + digest
    };
    return [memoryMessage as Object].concat(messages);
  }

  async save(text: string, source: string, context: AgentPluginContext): Promise<void> {
    let value = text.trim();
    if (value.length === 0) {
      return;
    }
    let record: MemoryRecord = {
      id: context.scope.runId + '-memory-' + new Date().getTime().toString(),
      text: value,
      source: source,
      createdAt: new Date().getTime()
    };
    await this.memory.save(record, context.scope);
  }
}
