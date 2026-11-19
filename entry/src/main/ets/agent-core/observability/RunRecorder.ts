import { ModelPort, ModelRequest, ModelResponse, ModelStreamListener } from '../ports/AgentPorts';
import { AgentScope } from '../runtime/AgentScope';

export interface RecordedModelExchange {
  sequence: number;
  request: ModelRequest;
  response: ModelResponse;
}

export interface RunRecord {
  schemaVersion: number;
  agentId: string;
  runId: string;
  promptHash: string;
  exchanges: RecordedModelExchange[];
  createdAt: number;
}

export function stableTextHash(value: string): string {
  let hash = 2166136261;
  for (let i = 0; i < value.length; i++) {
    hash ^= value.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  return (hash >>> 0).toString(16);
}

export interface RunRecorder {
  record(exchange: RecordedModelExchange, scope: AgentScope): Promise<void>;
  finish(record: RunRecord, scope: AgentScope): Promise<void>;
  fail?(error: Error, scope: AgentScope): Promise<void>;
}

export class NoopRunRecorder implements RunRecorder {
  async record(_exchange: RecordedModelExchange, _scope: AgentScope): Promise<void> { }
  async finish(_record: RunRecord, _scope: AgentScope): Promise<void> { }
  async fail(_error: Error, _scope: AgentScope): Promise<void> { }
}

export class InMemoryRunRecorder implements RunRecorder {
  private exchanges: Map<string, RecordedModelExchange[]> = new Map<string, RecordedModelExchange[]>();
  private records: Map<string, RunRecord> = new Map<string, RunRecord>();

  async record(exchange: RecordedModelExchange, scope: AgentScope): Promise<void> {
    let current = this.exchanges.get(scope.runId);
    if (current === undefined) {
      current = [];
      this.exchanges.set(scope.runId, current);
    }
    current.push({ sequence: exchange.sequence, request: exchange.request, response: exchange.response });
  }

  async finish(record: RunRecord, scope: AgentScope): Promise<void> {
    let captured = record.exchanges.length === 0 ? this.getExchanges(scope.runId) : record.exchanges.slice();
    this.exchanges.delete(scope.runId);
    this.records.set(scope.runId, {
      schemaVersion: record.schemaVersion,
      agentId: record.agentId,
      runId: record.runId,
      promptHash: record.promptHash,
      exchanges: captured,
      createdAt: record.createdAt
    });
  }

  async fail(error: Error, scope: AgentScope): Promise<void> {
    let captured = this.getExchanges(scope.runId);
    this.exchanges.delete(scope.runId);
    this.records.set(scope.runId, {
      schemaVersion: 1, agentId: scope.agentId, runId: scope.runId,
      promptHash: 'failed:' + error.message, exchanges: captured, createdAt: new Date().getTime()
    });
  }

  getExchanges(runId: string): RecordedModelExchange[] {
    let current = this.exchanges.get(runId);
    return current === undefined ? [] : current.slice();
  }

  getRecord(runId: string): RunRecord | null {
    let record = this.records.get(runId);
    if (record === undefined) {
      return null;
    }
    return {
      schemaVersion: record.schemaVersion,
      agentId: record.agentId,
      runId: record.runId,
      promptHash: record.promptHash,
      exchanges: record.exchanges.slice(),
      createdAt: record.createdAt
    };
  }
}

export class ReplayModelPort implements ModelPort {
  private exchanges: RecordedModelExchange[];
  private cursor: number = 0;

  constructor(exchanges: RecordedModelExchange[]) {
    this.exchanges = exchanges.slice();
  }

  async complete(_request: ModelRequest): Promise<ModelResponse> {
    let exchange = this.next();
    this.assertRequest(_request, exchange.request);
    return exchange.response;
  }

  async stream(_request: ModelRequest, listener: ModelStreamListener): Promise<ModelResponse> {
    let exchange = this.next();
    this.assertRequest(_request, exchange.request);
    let response = exchange.response;
    if (response.content.length > 0) {
      listener.onContentDelta(response.content);
    }
    return response;
  }

  cancel(): void { }

  private next(): RecordedModelExchange {
    if (this.cursor >= this.exchanges.length) {
      throw new Error('Replay model exchanges exhausted.');
    }
    let exchange = this.exchanges[this.cursor];
    this.cursor += 1;
    return exchange;
  }

  private assertRequest(actual: ModelRequest, expected: ModelRequest): void {
    if (actual.model !== expected.model || actual.maxTokens !== expected.maxTokens ||
      actual.temperature !== expected.temperature || actual.messages.length !== expected.messages.length ||
      actual.tools.length !== expected.tools.length) {
      throw new Error('Replay model request mismatch.');
    }
  }
}
