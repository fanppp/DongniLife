export interface ManagedEventClock {
  nowMs(): number;
}

export interface ManagedEventPayload {
  readonly kind: string;
}

export interface ManagedEventEnvelope<T extends ManagedEventPayload = ManagedEventPayload> {
  eventId: string;
  operationId: string;
  traceId: string;
  parentOperationId?: string;
  generation: number;
  seq: number;
  at: number;
  payloadVersion: number;
  payload: T;
}

export interface ManagedEventOperation {
  readonly operationId: string;
  readonly traceId: string;
  readonly parentOperationId: string | undefined;
  acceptsEvents(): boolean;
}

export class ManagedEventGate<T extends ManagedEventPayload = ManagedEventPayload> {
  private readonly operation: ManagedEventOperation;
  private readonly clock: ManagedEventClock;
  private readonly generation: number;
  private lastSeq: number = 0;
  private eventIds: string[] = [];
  private closed: boolean = false;

  constructor(operation: ManagedEventOperation, clock: ManagedEventClock, generation: number) {
    this.operation = operation;
    this.clock = clock;
    this.generation = generation;
  }

  emit(payload: T): ManagedEventEnvelope<T> | null {
    if (this.closed || !this.operation.acceptsEvents()) return null;
    let seq = this.lastSeq + 1;
    let prefix = this.operation.operationId + ':' + this.generation.toString() + ':';
    while (Number.isSafeInteger(seq) && this.eventIds.indexOf(prefix + seq.toString()) >= 0) seq++;
    if (!Number.isSafeInteger(seq)) return null;
    let event: ManagedEventEnvelope<T> = { eventId: prefix + seq.toString(),
      operationId: this.operation.operationId, traceId: this.operation.traceId,
      parentOperationId: this.operation.parentOperationId, generation: this.generation,
      seq: seq, at: this.clock.nowMs(), payloadVersion: 1, payload: payload };
    return this.accept(event) ? event : null;
  }

  accept(event: ManagedEventEnvelope<T>): boolean {
    if (this.closed || !this.operation.acceptsEvents() || event.operationId !== this.operation.operationId ||
      event.traceId !== this.operation.traceId || event.parentOperationId !== this.operation.parentOperationId ||
      event.generation !== this.generation ||
      !Number.isSafeInteger(event.seq) || event.seq <= this.lastSeq || !Number.isFinite(event.at) ||
      !Number.isSafeInteger(event.payloadVersion) || event.payloadVersion < 1 || event.payload.kind.length === 0 ||
      this.eventIds.indexOf(event.eventId) >= 0 || event.eventId.length === 0) return false;
    this.lastSeq = event.seq;
    this.eventIds.push(event.eventId);
    return true;
  }

  close(): void { this.closed = true; }
}
