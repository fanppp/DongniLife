import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { stringifyJsonCompat } from '../utils/JsonCompat';
import { SubAgentSandbox } from './SubAgentSandbox';
import {
  SubAgentAuditRecord,
  SubAgentToolCallRecord
} from './SubAgentTypes';

// 审计（设计稿 §7b/§7c）：三段式——start 先落盘 running 记录 → 事件内存攒 →
// 终态覆写同一 runId 文件（finish/fail 互斥，单次 run 只走其一）。
// 审计是旁路：任何写入失败只置 persisted=false 并抛出给 Runner 记录，不反杀业务。
// 审计文件永不删除；孤儿 running 记录 = 崩溃 run，读取方视为未完成。

const CONTENT_PREVIEW_MAX_LENGTH = 500;

export class SubAgentAudit {
  private sandbox: SubAgentSandbox;
  private storage: DataManagerStorage;
  private record: SubAgentAuditRecord;
  private events: string[] = [];
  private seq: number = 0;
  private persisted: boolean = true;
  private relativePath: string;

  constructor(sandbox: SubAgentSandbox, runId: string, agentId: string,
    startedAt: string, userMessage: string, systemPromptSha256: string, model: string) {
    this.sandbox = sandbox;
    this.storage = sandbox.storageRef();
    this.relativePath = 'audit/' + runId + '.json';
    this.record = {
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

  /** started 记录先落盘（崩溃时至少留痕）。失败置 persisted=false，不抛给业务。 */
  start(): void {
    this.writeRecord();
  }

  setRegisteredTools(toolNames: string[]): void {
    this.record.registeredTools = toolNames.slice();
  }

  appendTrace(line: string): void {
    this.seq += 1;
    this.events.push(this.formatEvent('trace', line));
  }

  appendToolCall(record: SubAgentToolCallRecord): void {
    this.seq += 1;
    this.record.toolCalls.push(record);
    this.events.push(this.formatEvent('tool', stringifyJsonCompat(record as Object)));
  }

  private formatEvent(kind: string, payload: string): string {
    return stringifyJsonCompat({
      seq: this.seq,
      at: new Date().toISOString(),
      kind: kind,
      payload: payload
    } as SubAgentEventPayload);
  }

  /** 终态：正常完成（finish 与 fail 互斥，单次 run 只走其一）。 */
  finish(finishReason: string, content: string, iterations: number,
    toolCallCount: number, reachedLimit: boolean, memoryEntryCount: number): void {
    this.record.finishReason = finishReason;
    this.record.content = content;
    this.record.iterations = iterations;
    this.record.toolCallCount = toolCallCount;
    this.record.reachedLimit = reachedLimit;
    this.record.memoryEntryCount = memoryEntryCount;
    this.record.toolCallsComplete = this.record.toolCalls.length === toolCallCount;
    this.record.finishedAt = new Date().toISOString();
    this.writeRecord();
  }

  /** 终态：异常路径，失败也留痕。 */
  fail(errorMessage: string, memoryEntryCount: number): void {
    this.record.finishReason = 'error';
    this.record.content = '';
    this.record.memoryEntryCount = memoryEntryCount;
    this.record.toolCallsComplete = this.record.toolCalls.length === this.record.toolCallCount;
    this.record.finishedAt = new Date().toISOString();
    this.seq += 1;
    this.events.push(this.formatEvent('error', errorMessage));
    this.writeRecord();
  }

  private writeRecord(): void {
    try {
      this.sandbox.writeJsonAtomic(this.relativePath, this.record as Object);
    } catch (e) {
      // 旁路原则：写失败只置标记，不抛出（由 Runner 经 isPersisted 感知并 log.error）。
      this.persisted = false;
    }
  }

  /** start/finish/fail 实际调用的写入全部成功才为 true（设计稿 §7c）。 */
  isPersisted(): boolean {
    return this.persisted;
  }

  currentRecord(): SubAgentAuditRecord {
    return this.record;
  }

  static contentPreview(content: string): string {
    if (content.length <= CONTENT_PREVIEW_MAX_LENGTH) {
      return content;
    }
    return content.substring(0, CONTENT_PREVIEW_MAX_LENGTH) + '...';
  }
}

interface SubAgentEventPayload {
  seq: number;
  at: string;
  kind: string;
  payload: string;
}
