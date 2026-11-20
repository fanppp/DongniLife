import { AgentExecutionTarget } from './AgentAdapterTypes';

// Agent target registry: id -> resident execution target, app-process lifetime.
// 只做映射 + list，无跨实例写入口（与旧 AgentRegistry 只读纪律一致）。
// ask_sub_agent 经此找到目标 Agent 实例转发；不同实例可并行，同实例 busy 互斥。

export class AgentTargetRegistry {
  private instances: AgentExecutionTarget[] = [];

  register(adapter: AgentExecutionTarget): void {
    let id = adapter.getDescriptor().id;
    if (this.get(id) !== null) {
      throw new Error('agent adapter already registered: ' + id);
    }
    this.instances.push(adapter);
  }

  get(agentId: string): AgentExecutionTarget | null {
    for (let i = 0; i < this.instances.length; i++) {
      if (this.instances[i].getDescriptor().id === agentId) {
        return this.instances[i];
      }
    }
    return null;
  }

  list(): AgentExecutionTarget[] {
    return this.instances.slice();
  }
}
