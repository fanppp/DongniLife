import { AgentSessionDescriptor, AgentSessionMessage, AgentSessionStore } from './AgentSessionTypes';

/** Stateful transcript owner, analogous to pi's Agent session wrapper. */
export class AgentSession {
  private store: AgentSessionStore;
  private descriptorValue: AgentSessionDescriptor;
  private messages: AgentSessionMessage[] = [];
  private loaded: boolean = false;

  constructor(store: AgentSessionStore, descriptor: AgentSessionDescriptor) {
    this.store = store;
    this.descriptorValue = descriptor;
  }

  get descriptor(): AgentSessionDescriptor { return this.descriptorValue; }

  async load(): Promise<AgentSessionMessage[]> {
    if (!this.loaded) {
      this.messages = await this.store.load();
      this.loaded = true;
    }
    return this.messages.slice();
  }

  async append(message: AgentSessionMessage): Promise<void> {
    await this.store.append(message);
    this.messages.push(message);
    this.loaded = true;
  }

  async replace(messages: AgentSessionMessage[]): Promise<void> {
    await this.store.replace(messages);
    this.messages = messages.slice();
    this.loaded = true;
  }

  snapshot(): AgentSessionMessage[] { return this.messages.slice(); }
}
