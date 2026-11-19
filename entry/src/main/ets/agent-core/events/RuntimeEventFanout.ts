import { RuntimeEvent, RuntimeEventSink } from '../runtime/AgentRuntimeTypes';

export class RuntimeEventFanout implements RuntimeEventSink {
  private sinks: RuntimeEventSink[];

  constructor(sinks: RuntimeEventSink[]) {
    this.sinks = sinks.slice();
  }

  onEvent(event: RuntimeEvent): void {
    for (let i = 0; i < this.sinks.length; i++) {
      try {
        this.sinks[i].onEvent(event);
      } catch (_error) {
        // Observability failures must not fail the agent run.
      }
    }
  }
}
