import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';
import { AgentSandbox } from '../../services/agent/AgentSandbox';
import { AgentAuditRecord, AgentToolCallRecord } from '../../services/agent/AgentTypes';
import { LegacyAuditRecord, normalizeAgentAuditRecord } from '../../domain/agent/AgentAuditMigration';
import { AtomicTextWriter } from './AtomicTextWriter';

// 审计写入端口（设计稿 §4.6）：四方法显式区分 start/append/finish/fail，
// 任一返回 false=写失败，订阅者只记 error+置 isPersisted=false，绝不影响 run 结果。
// 生产实现=SandboxAuditWriter（沙箱文件写，沿用现 AgentAudit 落盘语义）；
// 评测/验收=FailingAuditWriter（指定阶段返回 false，证明写失败语义）。
// 终态唯一性由订阅者保证（§4.6）：finish/fail 互斥，单次 run 只调其一。

export interface AuditWriter {
  writeStart(record: AgentAuditRecord): Promise<boolean>;
  writeAppend(record: AgentAuditRecord): Promise<boolean>;
  writeFinish(record: AgentAuditRecord): Promise<boolean>;
  writeFail(record: AgentAuditRecord): Promise<boolean>;
}

const CONTENT_PREVIEW_MAX_LENGTH = 500;

export function auditRedactText(value: string): string {
  return value.length === 0 ? '' : '[redacted]';
}

/** contentPreview 的唯一生成处（§8：只能由现有截断函数生成，不在循环层重复实现）。 */
export function auditContentPreview(content: string): string {
  if (content.length <= CONTENT_PREVIEW_MAX_LENGTH) {
    return content;
  }
  return content.substring(0, CONTENT_PREVIEW_MAX_LENGTH) + '...';
}

export function createEmptyAuditRecord(runId: string, agentId: string, startedAt: string,
  userMessage: string, systemPromptSha256: string, model: string): AgentAuditRecord {
  return {
    schemaVersion: 1,
    runId: runId,
    agentId: agentId,
    startedAt: startedAt,
    finishedAt: '',
    userMessage: auditRedactText(userMessage),
    systemPromptSha256: systemPromptSha256,
    model: model,
    registeredTools: [],
    iterations: 0,
    toolCallCount: 0,
    toolCalls: [],
    reachedLimit: false,
    finishReason: 'running',
    content: '',
    memoryEntryCount: 0,
    toolCallsComplete: true
  };
}

// 生产实现：沙箱 audit/<runId>.json，原子写。路径按 record.runId 派生（订阅者注册
// 一次跨 run 复用）。三段式（running→终态覆写同一文件）与现 AgentAudit 一致；
// 写失败置标记不抛。
export class SandboxAuditWriter implements AuditWriter {
  private sandbox: AgentSandbox;

  constructor(sandbox: AgentSandbox) {
    this.sandbox = sandbox;
  }

  async writeStart(record: AgentAuditRecord): Promise<boolean> {
    return this.write(record);
  }

  async writeAppend(record: AgentAuditRecord): Promise<boolean> {
    return this.write(record);
  }

  async writeFinish(record: AgentAuditRecord): Promise<boolean> {
    return this.write(record);
  }

  async writeFail(record: AgentAuditRecord): Promise<boolean> {
    return this.write(record);
  }

  private async write(record: AgentAuditRecord): Promise<boolean> {
    try {
      if (record.schemaVersion !== undefined && record.schemaVersion !== 1) return false;
      let path = 'audit/' + record.runId + '.json';
      let safe: AgentAuditRecord = {
        schemaVersion: 1,
        runId: record.runId, agentId: record.agentId, startedAt: record.startedAt, finishedAt: record.finishedAt,
        userMessage: auditRedactText(record.userMessage), systemPromptSha256: record.systemPromptSha256,
        model: record.model, registeredTools: record.registeredTools.slice(), iterations: record.iterations,
        toolCallCount: record.toolCallCount, toolCalls: record.toolCalls.map((call: AgentToolCallRecord): AgentToolCallRecord => ({
          toolName: call.toolName, argumentsText: auditRedactText(call.argumentsText), success: call.success,
          terminal: call.terminal, contentPreview: auditRedactText(call.contentPreview)
        })), reachedLimit: record.reachedLimit, finishReason: record.finishReason,
        content: auditRedactText(record.content), memoryEntryCount: record.memoryEntryCount,
        toolCallsComplete: record.toolCallsComplete
      };
      await AtomicTextWriter.writeChecked(this.sandbox.storageRef(), this.sandbox.resolve(path),
        stringifyJsonCompat(safe as Object, 2) + '\n', (): boolean => {
          let content = this.sandbox.readTextForUpdate(path);
          if (content === null) return true;
          let previous = parseJsonCompat<LegacyAuditRecord | null>(content);
          return normalizeAgentAuditRecord(previous, record.agentId, record.runId) !== null;
        });
      return true;
    } catch (e) {
      return false;
    }
  }
}

// 评测/验收替身：按阶段配置返回 false，模拟写失败；记录被调用的阶段序列供断言。
export interface FailingStageConfig {
  failStart: boolean;
  failAppend: boolean;
  failFinish: boolean;
  failFail: boolean;
}

export class FailingAuditWriter implements AuditWriter {
  private config: FailingStageConfig;
  private delegate: AuditWriter | null;
  calls: string[] = [];
  private persisted: boolean = true;

  constructor(config: FailingStageConfig, delegate?: AuditWriter) {
    this.config = config;
    this.delegate = delegate === undefined ? null : delegate;
  }

  async writeStart(record: AgentAuditRecord): Promise<boolean> {
    this.calls.push('start');
    return this.apply('start', this.config.failStart, record);
  }

  async writeAppend(record: AgentAuditRecord): Promise<boolean> {
    this.calls.push('append');
    return this.apply('append', this.config.failAppend, record);
  }

  async writeFinish(record: AgentAuditRecord): Promise<boolean> {
    this.calls.push('finish');
    return this.apply('finish', this.config.failFinish, record);
  }

  async writeFail(record: AgentAuditRecord): Promise<boolean> {
    this.calls.push('fail');
    return this.apply('fail', this.config.failFail, record);
  }

  private async apply(stage: string, shouldFail: boolean, record: AgentAuditRecord): Promise<boolean> {
    if (shouldFail) {
      this.persisted = false;
      return false;
    }
    if (this.delegate !== null) {
      let ok = await this.delegateWrite(stage, record);
      if (!ok) {
        this.persisted = false;
      }
      return ok;
    }
    return true;
  }

  private async delegateWrite(stage: string, record: AgentAuditRecord): Promise<boolean> {
    let writer = this.delegate as AuditWriter;
    if (stage === 'start') {
      return writer.writeStart(record);
    }
    if (stage === 'append') {
      return writer.writeAppend(record);
    }
    if (stage === 'fail') {
      return writer.writeFail(record);
    }
    return writer.writeFinish(record);
  }

  isPersisted(): boolean {
    return this.persisted;
  }
}

// 把工具调用记录序列化进审计 events（保留现 AgentAudit 的 toolCall 结构化留痕）。
export function formatToolCallForAudit(record: AgentToolCallRecord): string {
  return stringifyJsonCompat(record as Object);
}
