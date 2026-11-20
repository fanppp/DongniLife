import { FileStorePort } from '../ports/AgentPorts';
import { AgentScope } from '../runtime/AgentScope';
import { RuntimeEvent, RuntimeEventSink } from '../runtime/AgentRuntimeTypes';
import { RuntimeEventFanout } from '../events/RuntimeEventFanout';
import { RuntimeMetricsSink } from './MetricsSink';
import { RuntimeAlertSink, RuntimeTraceSink } from './TraceAlertSinks';
import { SecretRedactor, NoopSecretRedactor } from './FileRunRecorder';

/** Platform-neutral observability wiring. Platform code only supplies FileStorePort. */
export class RuntimeObservability implements RuntimeEventSink {
  readonly metrics: RuntimeMetricsSink = new RuntimeMetricsSink();
  readonly traces: RuntimeTraceSink = new RuntimeTraceSink();
  readonly alerts: RuntimeAlertSink = new RuntimeAlertSink();
  private fanout: RuntimeEventFanout;
  private files?: FileStorePort;
  private root: string;
  private redactor: SecretRedactor;

  constructor(files?: FileStorePort, root: string = 'runtime-observability', redactor?: SecretRedactor) {
    this.files = files;
    this.root = root;
    this.redactor = redactor === undefined ? new NoopSecretRedactor() : redactor;
    this.fanout = new RuntimeEventFanout([this.metrics, this.traces, this.alerts]);
  }

  onEvent(event: RuntimeEvent): void {
    this.fanout.onEvent(event);
    if (this.files !== undefined) {
      void this.persist(event).catch((_error: Error): void => {
        // Persistence is best-effort and must never surface as an unhandled rejection.
      });
    }
  }

  sinks(): RuntimeEventSink[] { return [this]; }

  private async persist(event: RuntimeEvent): Promise<void> {
    if (this.files === undefined) return;
    let safe: Object = {
      kind: event.kind, eventId: event.eventId, traceId: event.traceId === undefined ? event.scope.traceId : event.traceId,
      spanId: event.spanId, at: event.at, payloadVersion: event.payloadVersion,
      parentRunId: event.parentRunId, agentId: event.scope.agentId, runId: event.scope.runId,
      seq: event.seq, schemaVersion: event.schemaVersion, iteration: event.iteration,
      toolCallId: event.toolCallId, toolName: event.toolName,
      argumentsText: event.argumentsText === undefined ? undefined : this.redactor.redact(event.argumentsText),
      content: event.content === undefined ? undefined : this.redactor.redact(event.content),
      error: event.error === undefined ? undefined : this.redactor.redact(event.error),
      success: event.success, terminal: event.terminal, durationMs: event.durationMs
    };
    let path = this.root + '/' + event.scope.auditNamespace + '/traces/' + event.scope.runId + '.jsonl';
    let previous = await this.files.read(path);
    let line = JSON.stringify(safe);
    await this.files.write(path, (previous === null ? '' : previous) + line + '\n');
  }
}
