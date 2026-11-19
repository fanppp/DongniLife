import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { stringifyJsonCompat } from '../utils/JsonCompat';
import { SubAgentSandbox } from '../agents/SubAgentSandbox';
import { SubAgentAuditRecord, SubAgentToolCallRecord } from '../agents/SubAgentTypes';

// 审计写入端口（设计稿 §4.6）：四方法显式区分 start/append/finish/fail，
// 任一返回 false=写失败，订阅者只记 error+置 isPersisted=false，绝不影响 run 结果。
// 生产实现=SandboxAuditWriter（沙箱文件写，沿用现 SubAgentAudit 落盘语义）；
// 评测/验收=FailingAuditWriter（指定阶段返回 false，证明写失败语义）。
// 终态唯一性由订阅者保证（§4.6）：finish/fail 互斥，单次 run 只调其一。

export interface AuditWriter {
  writeStart(record: SubAgentAuditRecord): boolean;
  writeAppend(record: SubAgentAuditRecord): boolean;
  writeFinish(record: SubAgentAuditRecord): boolean;
  writeFail(record: SubAgentAuditRecord): boolean;
}

const CONTENT_PREVIEW_MAX_LENGTH = 500;

/** contentPreview 的唯一生成处（§8：只能由现有截断函数生成，不在循环层重复实现）。 */
export function auditContentPreview(content: string): string {
  if (content.length <= CONTENT_PREVIEW_MAX_LENGTH) {
    return content;
  }
  return content.substring(0, CONTENT_PREVIEW_MAX_LENGTH) + '...';
}

export function createEmptyAuditRecord(runId: string, agentId: string, startedAt: string,
  userMessage: string, systemPromptSha256: string, model: string): SubAgentAuditRecord {
  return {
    runId: runId,
    agentId: agentId,
    startedAt: startedAt,
    finishedAt: '',
    userMessage: userMessage,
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
// 一次跨 run 复用）。三段式（running→终态覆写同一文件）与现 SubAgentAudit 一致；
// 写失败置标记不抛。
export class SandboxAuditWriter implements AuditWriter {
  private sandbox: SubAgentSandbox;

  constructor(sandbox: SubAgentSandbox) {
    this.sandbox = sandbox;
  }

  writeStart(record: SubAgentAuditRecord): boolean {
    return this.write(record);
  }

  writeAppend(record: SubAgentAuditRecord): boolean {
    return this.write(record);
  }

  writeFinish(record: SubAgentAuditRecord): boolean {
    return this.write(record);
  }

  writeFail(record: SubAgentAuditRecord): boolean {
    return this.write(record);
  }

  private write(record: SubAgentAuditRecord): boolean {
    try {
      this.sandbox.writeJsonAtomic('audit/' + record.runId + '.json', record as Object);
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

  writeStart(record: SubAgentAuditRecord): boolean {
    this.calls.push('start');
    return this.apply('start', this.config.failStart, record);
  }

  writeAppend(record: SubAgentAuditRecord): boolean {
    this.calls.push('append');
    return this.apply('append', this.config.failAppend, record);
  }

  writeFinish(record: SubAgentAuditRecord): boolean {
    this.calls.push('finish');
    return this.apply('finish', this.config.failFinish, record);
  }

  writeFail(record: SubAgentAuditRecord): boolean {
    this.calls.push('fail');
    return this.apply('fail', this.config.failFail, record);
  }

  private apply(stage: string, shouldFail: boolean, record: SubAgentAuditRecord): boolean {
    if (shouldFail) {
      this.persisted = false;
      return false;
    }
    if (this.delegate !== null) {
      let ok = this.delegateWrite(stage, record);
      if (!ok) {
        this.persisted = false;
      }
      return ok;
    }
    return true;
  }

  private delegateWrite(stage: string, record: SubAgentAuditRecord): boolean {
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

// 把工具调用记录序列化进审计 events（保留现 SubAgentAudit 的 toolCall 结构化留痕）。
export function formatToolCallForAudit(record: SubAgentToolCallRecord): string {
  return stringifyJsonCompat(record as Object);
}
