import { AppLogger, AppModuleLogger } from '../../utils/AppLogger';
import {
  AGENT_EVENT_END,
  AGENT_EVENT_START,
  AGENT_EVENT_TOOL_END,
  AgentEndEvent,
  AgentEvent,
  AgentStartEvent,
  ToolExecutionEndEvent
} from './AgentAdapterTypes';
import {
  AuditWriter,
  auditRedactText,
  createEmptyAuditRecord
} from './AuditWriter';
import { AgentAuditRecord, AgentToolCallRecord } from '../../services/agent/AgentTypes';
import { AgentMemory } from '../../services/agent/AgentMemory';
import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';

// 审计事件订阅者（设计稿 §4.2/§4.6）：把 adapter 类型化事件落成三段式审计，
// Structured Runtime events are consumed directly; no trace-string parsing is needed.
// 不变量：终态只由 agent_end 提交一次（finishReason='error'→writeFail，其余→writeFinish）；
// agent_error/run_cancelled 不写终态（只供日志/UI）。写失败只记 error+置 persisted=false，
// 绝不影响 run（§8）。每个 run 一个订阅者实例（owner 唯一）。

export class AuditEventSubscriber {
  private writer: AuditWriter;
  private memory: AgentMemory;
  private log: AppModuleLogger;
  private record: AgentAuditRecord | null = null;
  private persisted: boolean = true;
  private terminalWritten: boolean = false;
  private pending: Promise<void> = Promise.resolve();

  constructor(writer: AuditWriter, memory: AgentMemory) {
    this.writer = writer;
    this.memory = memory;
    this.log = AppLogger.forModule('AgentAudit');
  }

  onEvent(event: AgentEvent): void {
    switch (event.kind) {
      case AGENT_EVENT_START:
        this.onStart(event as AgentStartEvent);
        break;
      case AGENT_EVENT_TOOL_END:
        this.onToolEnd(event as ToolExecutionEndEvent);
        break;
      case AGENT_EVENT_END:
        this.onEnd(event as AgentEndEvent);
        break;
      default:
        break;
    }
  }

  private persistStart(): void {
    if (this.record === null) {
      return;
    }
    this.enqueue('start', this.record);
  }

  private enqueue(stage: string, record: AgentAuditRecord): void {
    let snapshot = parseJsonCompat<AgentAuditRecord>(stringifyJsonCompat(record as Object));
    this.pending = this.pending.then(async (): Promise<void> => {
      let ok = false;
      try {
        if (stage === 'start') ok = await this.writer.writeStart(snapshot);
        else if (stage === 'append') ok = await this.writer.writeAppend(snapshot);
        else if (stage === 'fail') ok = await this.writer.writeFail(snapshot);
        else ok = await this.writer.writeFinish(snapshot);
      } catch (_error) {}
      if (!ok) {
        this.persisted = false;
        try { this.log.error('audit write ' + stage + ' failed runId=' + snapshot.runId); } catch (_error) {}
      }
    });
  }

  async flush(): Promise<void> { await this.pending; }

  private onStart(event: AgentStartEvent): void {
    this.record = createEmptyAuditRecord(event.runId, event.agentId,
      new Date(event.at).toISOString(), event.userMessage, event.systemPromptSha256, event.model);
    this.record.registeredTools = event.registeredTools.slice();
    this.terminalWritten = false;
    this.persisted = true;
    this.persistStart();
  }

  private onToolEnd(event: ToolExecutionEndEvent): void {
    if (this.record === null || this.terminalWritten || event.runId !== this.record.runId ||
      event.agentId !== this.record.agentId) {
      return;
    }
    let toolCall: AgentToolCallRecord = {
      toolName: event.toolName,
      argumentsText: auditRedactText(event.argumentsText),
      success: event.success,
      terminal: event.terminal,
      contentPreview: auditRedactText(event.contentPreview)
    };
    this.record.toolCalls.push(toolCall);
    this.record.toolCallCount += 1;
    this.enqueue('append', this.record);
  }

  // 终态唯一提交（§4.6）：agent_end 是 finish 与 fail 的唯一入口。
  private onEnd(event: AgentEndEvent): void {
    if (this.record === null || this.terminalWritten || event.runId !== this.record.runId ||
      event.agentId !== this.record.agentId) {
      return;
    }
    this.terminalWritten = true;
    this.record.finishedAt = new Date(event.at).toISOString();
    this.record.iterations = event.iterations;
    this.record.toolCallCount = event.toolCallCount;
    this.record.reachedLimit = event.reachedLimit;
    this.record.memoryEntryCount = this.memory.list().length;
    this.record.toolCallsComplete = this.record.toolCalls.length === event.toolCallCount;
    if (event.finishReason === 'error') {
      this.record.finishReason = 'error';
      this.record.content = '';
      this.enqueue('fail', this.record);
      return;
    }
    this.record.finishReason = event.finishReason;
    this.record.content = auditRedactText(event.content);
    this.enqueue('finish', this.record);
  }

  isPersisted(): boolean {
    return this.persisted;
  }
}
