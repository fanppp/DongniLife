import { RuntimeEvent, RuntimeEventSink } from '../runtime/AgentRuntimeTypes';

export class RuntimeTraceSink implements RuntimeEventSink {
  private traces: Map<string, RuntimeEvent[]> = new Map<string, RuntimeEvent[]>();

  onEvent(event: RuntimeEvent): void {
    let traceId = event.traceId === undefined ? event.scope.traceId : event.traceId;
    let events = this.traces.get(traceId);
    if (events === undefined) {
      events = [];
      this.traces.set(traceId, events);
    }
    events.push(event);
  }

  events(traceId: string): RuntimeEvent[] {
    let events = this.traces.get(traceId);
    return events === undefined ? [] : events.slice();
  }

  clear(traceId: string): void { this.traces.delete(traceId); }
}

export interface RuntimeAlert {
  traceId: string;
  agentId: string;
  runId: string;
  kind: string;
  message: string;
}

export class RuntimeAlertSink implements RuntimeEventSink {
  private alerts: RuntimeAlert[] = [];

  onEvent(event: RuntimeEvent): void {
    if (event.kind !== 'error' && event.kind !== 'checkpoint_error' && event.kind !== 'mcp_dispose_error' &&
      event.kind !== 'run_loop_detected') {
      return;
    }
    this.alerts.push({ traceId: event.traceId === undefined ? event.scope.traceId : event.traceId,
      agentId: event.scope.agentId, runId: event.scope.runId, kind: event.kind,
      message: event.error === undefined ? event.kind : event.error });
  }

  list(): RuntimeAlert[] { return this.alerts.slice(); }
  clear(): void { this.alerts = []; }
}
