export interface EventEnvelope<T> {
  eventId: string;
  traceId: string;
  spanId: string;
  parentRunId: string;
  agentId: string;
  runId: string;
  seq: number;
  at: number;
  payloadVersion: number;
  kind: string;
  payload: T;
}
