import { FileStorePort } from '../ports/AgentPorts';
import { AgentScope } from '../runtime/AgentScope';
import { RuntimeEvent, RuntimeEventSink, withScopeTrace } from '../runtime/AgentRuntimeTypes';
import { RuntimeEventFanout } from '../events/RuntimeEventFanout';
import { RuntimeMetricsSink } from './MetricsSink';
import { RuntimeAlertSink, RuntimeTraceSink } from './TraceAlertSinks';
import { SecretRedactor, OmitSensitiveRedactor } from './FileRunRecorder';

/** Platform-neutral observability wiring. Platform code only supplies FileStorePort. */
export class RuntimeObservability implements RuntimeEventSink {
  readonly metrics: RuntimeMetricsSink = new RuntimeMetricsSink();
  readonly traces: RuntimeTraceSink = new RuntimeTraceSink();
  readonly alerts: RuntimeAlertSink = new RuntimeAlertSink();
  private fanout: RuntimeEventFanout;
  private files?: FileStorePort;
  private root: string;
  private redactor: SecretRedactor;
  private pendingWrites: Map<string, Promise<void>> = new Map<string, Promise<void>>();

  constructor(files?: FileStorePort, root: string = 'runtime-observability', redactor?: SecretRedactor) {
    this.files = files;
    this.root = root;
    this.redactor = redactor === undefined ? new OmitSensitiveRedactor() : redactor;
    this.fanout = new RuntimeEventFanout([this.metrics, this.traces, this.alerts]);
  }

  onEvent(event: RuntimeEvent): void {
    let safe = withScopeTrace(event);
    safe.argumentsText = event.argumentsText === undefined ? undefined : this.redactor.redact(event.argumentsText);
    safe.content = event.content === undefined ? undefined : this.redactor.redact(event.content);
    safe.error = event.error === undefined ? undefined : this.redactor.redact(event.error);
    this.fanout.onEvent(safe);
    if (this.files !== undefined) {
      void this.persist(safe).catch((_error: Error): void => {
        this.alerts.onEvent({ kind: 'error', scope: event.scope, iteration: event.iteration,
          error: 'trace_persistence_failed' });
      });
    }
  }

  sinks(): RuntimeEventSink[] { return [this]; }

  async flush(scope: AgentScope): Promise<void> {
    let path = this.tracePath(scope);
    let pending = this.pendingWrites.get(path);
    if (pending !== undefined) await pending.catch((_error: Error): void => {});
  }

  private tracePath(scope: AgentScope): string {
    return this.root + '/' + scope.auditNamespace + '/traces/' + scope.runId + '.jsonl';
  }

  private async persist(event: RuntimeEvent): Promise<void> {
    if (this.files === undefined) return;
    let safe: Object = {
      kind: event.kind, eventId: event.eventId, traceId: event.traceId === undefined ? event.scope.traceId : event.traceId,
      spanId: event.spanId, at: event.at, payloadVersion: event.payloadVersion,
      parentRunId: event.parentRunId, agentId: event.scope.agentId, runId: event.scope.runId,
      seq: event.seq, schemaVersion: event.schemaVersion, iteration: event.iteration,
      toolCallId: event.toolCallId, toolName: event.toolName,
      argumentsText: event.argumentsText, content: event.content, error: event.error,
      success: event.success, terminal: event.terminal, durationMs: event.durationMs
    };
    let path = this.tracePath(event.scope);
    let line = JSON.stringify(safe);
    let files = this.files;
    let previousWrite = this.pendingWrites.get(path);
    let ready = previousWrite === undefined ? Promise.resolve() : previousWrite.catch((_error: Error): void => {});
    let pending = ready.then(async (): Promise<void> => {
      let previous = await files.read(path);
      await files.write(path, (previous === null ? '' : previous) + line + '\n');
    });
    this.pendingWrites.set(path, pending);
    try { await pending; }
    finally { if (this.pendingWrites.get(path) === pending) this.pendingWrites.delete(path); }
  }
}
