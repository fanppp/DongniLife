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

export interface ReplaySnapshot {
  schemaVersion: number;
  exchanges: RecordedModelExchange[];
}

export function stableTextHash(value: string): string {
  let hash = 2166136261;
  for (let i = 0; i < value.length; i++) {
    hash ^= value.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  return (hash >>> 0).toString(16);
}

function requestFingerprint(request: ModelRequest): string {
  return JSON.stringify({ model: request.model, maxTokens: request.maxTokens,
    temperature: request.temperature,
    messages: request.messages.map((message) => ({ role: message.role, content: message.content,
      imageDataUrls: message.imageDataUrls, imagePaths: message.imagePaths, toolCallId: message.toolCallId,
      toolCalls: message.toolCalls === undefined ? undefined :
        message.toolCalls.map((call) => ({ id: call.id, name: call.name, argumentsText: call.argumentsText })) })),
    tools: request.tools.map((tool) => ({ name: tool.name, description: tool.description, parameters: tool.parameters })) });
}

function copyExchange(exchange: RecordedModelExchange): RecordedModelExchange {
  return { sequence: exchange.sequence,
    request: { model: exchange.request.model, maxTokens: exchange.request.maxTokens,
      temperature: exchange.request.temperature,
      messages: exchange.request.messages.map((message) => ({ role: message.role, content: message.content,
        imageDataUrls: message.imageDataUrls === undefined ? undefined : message.imageDataUrls.slice(),
        imagePaths: message.imagePaths === undefined ? undefined : message.imagePaths.slice(),
        toolCallId: message.toolCallId, toolCalls: message.toolCalls === undefined ? undefined :
          message.toolCalls.map((call) => ({ id: call.id, name: call.name, argumentsText: call.argumentsText })) })),
      tools: exchange.request.tools.map((tool) => ({ name: tool.name, description: tool.description,
        parameters: JSON.parse(JSON.stringify(tool.parameters)) as Object })) },
    response: { content: exchange.response.content, finishReason: exchange.response.finishReason,
      toolCalls: exchange.response.toolCalls.map((call) => ({ id: call.id, name: call.name,
        argumentsText: call.argumentsText })) } };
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
    current.push(copyExchange(exchange));
  }

  async finish(record: RunRecord, scope: AgentScope): Promise<void> {
    let captured = record.exchanges.length === 0 ? this.getExchanges(scope.runId) : record.exchanges.map(copyExchange);
    this.exchanges.delete(scope.runId);
    this.records.set(scope.runId, {
      schemaVersion: record.schemaVersion,
      agentId: record.agentId,
      runId: record.runId,
      promptHash: record.promptHash,
      exchanges: captured.map(copyExchange),
      createdAt: record.createdAt
    });
  }

  async fail(error: Error, scope: AgentScope): Promise<void> {
    let captured = this.getExchanges(scope.runId);
    this.exchanges.delete(scope.runId);
    this.records.set(scope.runId, {
      schemaVersion: 1, agentId: scope.agentId, runId: scope.runId,
      promptHash: 'failed:' + error.message, exchanges: captured.map(copyExchange), createdAt: new Date().getTime()
    });
  }

  getExchanges(runId: string): RecordedModelExchange[] {
    let current = this.exchanges.get(runId);
    return current === undefined ? [] : current.map(copyExchange);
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
      exchanges: record.exchanges.map(copyExchange),
      createdAt: record.createdAt
    };
  }
}

export class ReplayModelPort implements ModelPort {
  private exchanges: RecordedModelExchange[];
  private cursor: number = 0;

  constructor(exchanges: RecordedModelExchange[]) {
    this.exchanges = exchanges.map(copyExchange);
  }

  static fromSnapshot(snapshot: ReplaySnapshot, expectedSchemaVersion: number = 1): ReplayModelPort {
    if (snapshot.schemaVersion !== expectedSchemaVersion) {
      throw new Error('Replay snapshot schema mismatch: expected ' + expectedSchemaVersion.toString() +
        ', got ' + snapshot.schemaVersion.toString());
    }
    return new ReplayModelPort(snapshot.exchanges);
  }

  async complete(_request: ModelRequest): Promise<ModelResponse> {
    let exchange = this.next(_request);
    return copyExchange(exchange).response;
  }

  async stream(_request: ModelRequest, listener: ModelStreamListener): Promise<ModelResponse> {
    let exchange = this.next(_request);
    let response = exchange.response;
    if (response.content.length > 0) {
      listener.onContentDelta(response.content);
    }
    return copyExchange({ sequence: exchange.sequence, request: exchange.request, response: response }).response;
  }

  cancel(): void { }

  private next(request: ModelRequest): RecordedModelExchange {
    if (this.cursor >= this.exchanges.length) {
      throw new Error('Replay model exchanges exhausted.');
    }
    let exchange = this.exchanges[this.cursor];
    this.assertRequest(request, exchange.request);
    this.cursor += 1;
    return exchange;
  }

  private assertRequest(actual: ModelRequest, expected: ModelRequest): void {
    if (requestFingerprint(actual) !== requestFingerprint(expected)) {
      throw new Error('Replay model request mismatch.');
    }
  }
}
