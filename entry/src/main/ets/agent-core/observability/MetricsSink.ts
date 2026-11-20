import { RuntimeEvent, RuntimeEventSink } from '../runtime/AgentRuntimeTypes';

export class RuntimeMetricsSink implements RuntimeEventSink {
  private counts: Map<string, number> = new Map<string, number>();
  private toolCounts: Map<string, number> = new Map<string, number>();

  onEvent(event: RuntimeEvent): void {
    this.counts.set(event.kind, (this.counts.get(event.kind) === undefined ? 0 : this.counts.get(event.kind)!) + 1);
    if (event.kind === 'tool_start' && event.toolName !== undefined) {
      this.toolCounts.set(event.toolName, (this.toolCounts.get(event.toolName) === undefined ? 0 : this.toolCounts.get(event.toolName)!) + 1);
    }
  }

  count(kind: string): number { return this.counts.get(kind) === undefined ? 0 : this.counts.get(kind)!; }
  toolCount(name: string): number { return this.toolCounts.get(name) === undefined ? 0 : this.toolCounts.get(name)!; }
}
