import { FileStorePort } from '../ports/AgentPorts';
import { AgentScope } from '../runtime/AgentScope';
import { RecordedModelExchange, RunRecord, RunRecorder } from './RunRecorder';

export interface SecretRedactor {
  redact(value: string): string;
}

export class NoopSecretRedactor implements SecretRedactor {
  redact(value: string): string { return value; }
}

export class OmitSensitiveRedactor implements SecretRedactor {
  redact(value: string): string { return value.length === 0 ? '' : '[redacted]'; }
}

export class FileRunRecorder implements RunRecorder {
  private files: FileStorePort;
  private root: string;
  private redactor: SecretRedactor;
  private pending: Map<string, RecordedModelExchange[]> = new Map<string, RecordedModelExchange[]>();

  constructor(files: FileStorePort, root: string, redactor?: SecretRedactor) {
    this.files = files;
    this.root = root;
    this.redactor = redactor === undefined ? new OmitSensitiveRedactor() : redactor;
  }

  async record(exchange: RecordedModelExchange, scope: AgentScope): Promise<void> {
    let values = this.pending.get(scope.runId);
    if (values === undefined) {
      values = [];
      this.pending.set(scope.runId, values);
    }
    values.push(this.sanitizeExchange(exchange));
  }

  async finish(record: RunRecord, scope: AgentScope): Promise<void> {
    let exchanges = this.pending.get(scope.runId);
    let finalRecord: RunRecord = {
      schemaVersion: record.schemaVersion, agentId: record.agentId, runId: record.runId,
      promptHash: record.promptHash, exchanges: exchanges === undefined ?
        record.exchanges.map((exchange: RecordedModelExchange): RecordedModelExchange => this.sanitizeExchange(exchange)) : exchanges,
      createdAt: record.createdAt
    };
    await this.files.write(this.path(scope, scope.runId), JSON.stringify(finalRecord));
    this.pending.delete(scope.runId);
  }

  async fail(error: Error, scope: AgentScope): Promise<void> {
    let exchanges = this.pending.get(scope.runId);
    let record: RunRecord = {
      schemaVersion: 1, agentId: scope.agentId, runId: scope.runId,
      promptHash: 'failed', exchanges: exchanges === undefined ? [] : exchanges,
      createdAt: new Date().getTime()
    };
    await this.files.write(this.path(scope, scope.runId), JSON.stringify({ record: record, error: this.redactor.redact(error.message) }));
    this.pending.delete(scope.runId);
  }

  private path(scope: AgentScope, runId: string): string {
    return this.root + '/' + scope.auditNamespace + '/runs/' + runId + '.json';
  }

  private sanitizeExchange(exchange: RecordedModelExchange): RecordedModelExchange {
    // 安全契约（SEC-OBS-02）：账本不落用户原文 / 图片 / 工具参数，全部经 redactor。
    // 排查"模型为什么没调工具"走 facts 账本（记录工具真实返回与错误原文），不靠这里。
    return { sequence: exchange.sequence,
      request: { model: exchange.request.model, maxTokens: exchange.request.maxTokens, temperature: exchange.request.temperature,
        messages: exchange.request.messages.map((message) => ({ role: message.role,
          content: this.redactor.redact(message.content), imageDataUrls: undefined })),
        tools: exchange.request.tools.map((tool) => ({ name: tool.name,
          description: this.redactor.redact(tool.description), parameters: {} })) },
      response: { content: this.redactor.redact(exchange.response.content), finishReason: exchange.response.finishReason,
        toolCalls: exchange.response.toolCalls.map((call) => ({ id: call.id, name: call.name,
          argumentsText: this.redactor.redact(call.argumentsText) })) } };
  }
}
