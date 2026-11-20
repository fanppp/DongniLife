import { AgentSessionDescriptor, AgentSessionEntry, AgentSessionEvent, AgentSessionMessage, AgentSessionStore } from './AgentSessionTypes';

/** Stateful transcript owner, analogous to pi's Agent session wrapper. */
export class AgentSession {
  private store: AgentSessionStore;
  private descriptorValue: AgentSessionDescriptor;
  private messages: AgentSessionMessage[] = [];
  private loaded: boolean = false;
  private sequenceValue: number = 0;
  private entries: AgentSessionEntry[] = [];
  private listeners: ((event: AgentSessionEvent) => void)[] = [];

  constructor(store: AgentSessionStore, descriptor: AgentSessionDescriptor) {
    this.store = store;
    this.descriptorValue = descriptor;
  }

  get descriptor(): AgentSessionDescriptor { return this.descriptorValue; }

  async load(): Promise<AgentSessionMessage[]> {
    if (!this.loaded) {
      this.messages = await this.store.load();
      this.entries = this.messages.map((message: AgentSessionMessage, index: number): AgentSessionEntry => ({
        sequence: index + 1, type: 'message', createdAt: message.createdAt === undefined ? new Date().getTime() : message.createdAt,
        message: message
      }));
      this.sequenceValue = this.entries.length;
      this.loaded = true;
      this.publish({ type: 'loaded', sessionId: this.descriptorValue.sessionId, sequence: this.sequenceValue });
    }
    return this.messages.slice();
  }

  async append(message: AgentSessionMessage): Promise<void> {
    await this.store.append(message);
    this.messages.push(message);
    this.sequenceValue += 1;
    this.entries.push({ sequence: this.sequenceValue, type: 'message',
      createdAt: message.createdAt === undefined ? new Date().getTime() : message.createdAt, message: message });
    this.loaded = true;
    this.publish({ type: 'entry_appended', sessionId: this.descriptorValue.sessionId, sequence: this.sequenceValue });
  }

  async replace(messages: AgentSessionMessage[]): Promise<void> {
    await this.store.replace(messages);
    this.messages = messages.slice();
    this.entries = this.messages.map((message: AgentSessionMessage, index: number): AgentSessionEntry => ({
      sequence: index + 1, type: 'message', createdAt: message.createdAt === undefined ? new Date().getTime() : message.createdAt,
      message: message
    }));
    this.sequenceValue = this.entries.length;
    this.loaded = true;
    this.publish({ type: 'replaced', sessionId: this.descriptorValue.sessionId, sequence: this.sequenceValue });
  }

  snapshot(): AgentSessionMessage[] { return this.messages.slice(); }

  entrySnapshot(): AgentSessionEntry[] { return this.entries.slice(); }

  subscribe(listener: (event: AgentSessionEvent) => void): () => void {
    this.listeners.push(listener);
    return (): void => { this.listeners = this.listeners.filter((item): boolean => item !== listener); };
  }

  async compact(summary: string, firstKeptIndex: number): Promise<void> {
    await this.load();
    let kept = this.messages.slice(firstKeptIndex);
    await this.store.replace(kept);
    this.messages = kept;
    this.sequenceValue += 1;
    this.entries.push({ sequence: this.sequenceValue, type: 'compaction', createdAt: new Date().getTime(),
      payload: { summary: summary, firstKeptIndex: firstKeptIndex } as Object });
    this.publish({ type: 'compacted', sessionId: this.descriptorValue.sessionId, sequence: this.sequenceValue });
  }

  private publish(event: AgentSessionEvent): void {
    let snapshot = this.listeners.slice();
    for (let i = 0; i < snapshot.length; i++) snapshot[i](event);
  }
}
