import { AgentScope } from '../runtime/AgentScope';
import { AgentPluginContext } from '../runtime/AgentPlugin';
import { RuntimeMessage } from '../runtime/AgentRuntimeTypes';

export interface ContextPolicy {
  maxMessages: number;
}

export class AgentContextComposer {
  private policy: ContextPolicy;

  constructor(policy: ContextPolicy) {
    this.policy = policy;
  }

  async compose(systemPrompt: string, history: RuntimeMessage[], current: RuntimeMessage[],
    scope: AgentScope, pluginContext: AgentPluginContext,
    transform: (messages: RuntimeMessage[], context: AgentPluginContext) => Promise<RuntimeMessage[]>): Promise<RuntimeMessage[]> {
    let messages: RuntimeMessage[] = [{ role: 'system', content: systemPrompt }];
    let retained = history.slice();
    if (this.policy.maxMessages > 0 && retained.length > this.policy.maxMessages) {
      retained = retained.slice(retained.length - this.policy.maxMessages);
    }
    messages = messages.concat(retained).concat(current);
    return transform(messages, pluginContext);
  }
}
