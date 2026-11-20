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
  auditContentPreview,
  createEmptyAuditRecord
} from './AuditWriter';
import { AgentAuditRecord, AgentToolCallRecord } from '../../services/agent/AgentTypes';
import { AgentMemory } from '../../services/agent/AgentMemory';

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
    if (!this.writer.writeStart(this.record)) {
      this.persisted = false;
      this.log.error('audit writeStart failed runId=' + this.record.runId);
    }
  }

  private onStart(event: AgentStartEvent): void {
    this.record = createEmptyAuditRecord(event.runId, event.agentId,
      new Date(event.at).toISOString(), event.userMessage, event.systemPromptSha256, event.model);
    this.record.registeredTools = event.registeredTools.slice();
    this.terminalWritten = false;
    this.persisted = true;
    this.persistStart();
  }

  private onToolEnd(event: ToolExecutionEndEvent): void {
    if (this.record === null) {
      return;
    }
    let toolCall: AgentToolCallRecord = {
      toolName: event.toolName,
      argumentsText: event.argumentsText,
      success: event.success,
      terminal: event.terminal,
      contentPreview: auditContentPreview(event.contentPreview)
    };
    this.record.toolCalls.push(toolCall);
    this.record.toolCallCount += 1;
    if (!this.writer.writeAppend(this.record)) {
      this.persisted = false;
      this.log.error('audit writeAppend failed runId=' + this.record.runId);
    }
  }

  // 终态唯一提交（§4.6）：agent_end 是 finish 与 fail 的唯一入口。
  private onEnd(event: AgentEndEvent): void {
    if (this.record === null || this.terminalWritten) {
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
      if (!this.writer.writeFail(this.record)) {
        this.persisted = false;
        this.log.error('audit writeFail failed runId=' + this.record.runId);
      }
      return;
    }
    this.record.finishReason = event.finishReason;
    this.record.content = event.content;
    if (!this.writer.writeFinish(this.record)) {
      this.persisted = false;
      this.log.error('audit writeFinish failed runId=' + this.record.runId);
    }
  }

  isPersisted(): boolean {
    return this.persisted;
  }
}
