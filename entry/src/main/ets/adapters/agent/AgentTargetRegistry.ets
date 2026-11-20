import { AgentExecutionTarget } from './AgentHarnessTypes';

// Agent target registry: id -> resident execution target, app-process lifetime.
// 只做映射 + list，无跨实例写入口（与旧 AgentRegistry 只读纪律一致）。
// ask_sub_agent 经此找到目标实例转发；不同实例可并行，同实例 busy 互斥。

export class AgentTargetRegistry {
  private instances: AgentExecutionTarget[] = [];

  register(harness: AgentExecutionTarget): void {
    let id = harness.getDescriptor().id;
    if (this.get(id) !== null) {
      throw new Error('agent harness already registered: ' + id);
    }
    this.instances.push(harness);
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
