import { AppLogger, AppModuleLogger } from '../utils/AppLogger';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { parseJsonCompat, stringifyJsonCompat } from '../utils/JsonCompat';
import { formatLocalDateKey, localWeekdayLabel } from '../utils/DateUtils';
import { cachedUserProfilePromptBlock } from '../utils/UserProfilePrompt';
import { ChatTool, ChatToolExecutionContext, ChatToolRegistry } from '../utils/ChatToolRegistry';
import { ChatReactAgentRunOptions } from '../utils/ChatReactAgent';
import { CloudChatMessage, CloudContentPart, CloudImagePart, CloudImageUrl, CloudModelConfig, CloudTextPart } from '../utils/CloudModelClient';
import { SubAgentSandbox } from './SubAgentSandbox';
import { SubAgentMemory, SubAgentMemoryEntry } from './SubAgentMemory';
import { createMemoryTools } from './SubAgentMemoryTools';
import { SubAgentAudit } from './SubAgentAudit';
import { SubAgentLoop, SubAgentLoopFactory } from './SubAgentLoop';
import { SubAgentRegistry } from './SubAgentRegistry';
import {
  SubAgentRunResult,
  SubAgentSpec,
  SubAgentToolEnv,
  SubAgentToolCallRecord,
  SubAgentToolResultProbe
} from './SubAgentTypes';

// 执行器（设计稿 §7b/§7c）：组装 prompt/工具/沙箱，经 Loop 跑一轮，三段式审计。

const SAVE_MEMORY_TOOL_NAME = 'save_memory';
const RECALL_MEMORY_TOOL_NAME = 'recall_memory';
const TOOL_NAME_PATTERN = /^[a-z0-9_-]+$/;
const TRACE_TOOL_PREFIX = '工具：';
const TRACE_ARGS_MARKER = '\n参数：';
const TRACE_RESULT_MARKER = '\n结果：';

// save_memory 工具参数 schema（具名 interface，不用匿名内联类型）。
interface SaveMemoryArgs {
  text?: string;
}
interface RecallMemoryArgs {
  limit?: number;
}
interface SaveMemoryParams {
  type: string;
  description: string;
  properties: Record<string, Object>;
  additionalProperties: boolean;
}
interface SchemaStringProp {
  type: string;
  description: string;
}
interface SchemaNumberProp {
  type: string;
  description: string;
}
interface ToolOkPayload {
  ok: boolean;
}
interface SaveMemoryOkPayload extends ToolOkPayload {
  id: string;
}
interface RecallMemoryOkPayload extends ToolOkPayload {
  entries: SubAgentMemoryEntry[];
}
interface ToolErrorPayload {
  ok: boolean;
  error: string;
}

export class SubAgentRunner {
  private registry: SubAgentRegistry;
  private loopFactory: SubAgentLoopFactory;
  private storage: DataManagerStorage;

  constructor(registry: SubAgentRegistry, loopFactory: SubAgentLoopFactory,
    storage: DataManagerStorage) {
    this.registry = registry;
    this.loopFactory = loopFactory;
    this.storage = storage;
  }

  /**
   * 跑一轮子 Agent 任务。history/imageDataUrls 为可选扩展：
   * - history：多轮对话历史（子 Agent 聊天页传入，元素是 role=user/assistant 的纯文本消息）
   * - imageDataUrls：本轮用户消息附带的图片（jpeg data URL），主会话 ask_sub_agent 透传
   * 循环本体仍是与主 Agent 同一套 ChatReactAgent（经 SubAgentLoop 端口）。
   */
  async run(agentId: string, userMessage: string, config: CloudModelConfig,
    filesDir: string, history?: CloudChatMessage[], imageDataUrls?: string[]): Promise<SubAgentRunResult> {
    let spec = this.registry.get(agentId);
    if (spec === null) {
      throw new Error('sub agent not registered: ' + agentId);
    }
    let log = AppLogger.forModule('SubAgent:' + agentId);
    let sandbox = new SubAgentSandbox(filesDir, agentId, this.storage);
    sandbox.ensureBaseDirs();
    let memory = new SubAgentMemory(sandbox);
    let runId = this.allocateRunId(sandbox);
    let startedAt = new Date().toISOString();
    let systemPrompt = this.buildSystemPrompt(spec, memory);
    let systemPromptSha256 = this.storage.sha256Text(systemPrompt);
    let audit = new SubAgentAudit(sandbox, runId, agentId, startedAt, userMessage,
      systemPromptSha256, config.plannerModel);
    audit.start();
    if (!audit.isPersisted()) {
      log.error('audit start persist failed runId=' + runId);
    }

    let toolRegistry = new ChatToolRegistry();
    let env: SubAgentToolEnv = {
      sandbox: sandbox,
      memory: memory,
      audit: audit,
      log: log,
      filesDir: filesDir
    };
    let registeredTools = this.registerTools(toolRegistry, spec, env);
    audit.setRegisteredTools(registeredTools);

    let messages: CloudChatMessage[] = [
      { role: 'system', content: systemPrompt }
    ];
    if (history !== undefined) {
      for (let i = 0; i < history.length; i++) {
        messages.push(history[i]);
      }
    }
    messages.push({
      role: 'user',
      content: SubAgentRunner.buildUserContent(userMessage, imageDataUrls)
    });
    let options: ChatReactAgentRunOptions = {
      filesDir: sandbox.root,
      sessionId: runId,
      userMessage: userMessage,
      maxIterations: spec.maxIterations,
      maxTokens: spec.maxTokens,
      enableThinking: spec.enableThinking,
      onTrace: (line: string): void => { this.onTrace(audit, line, log); }
    };

    let loop: SubAgentLoop = this.loopFactory(toolRegistry);
    try {
      let result = await loop.run(messages, config, options);
      this.markTerminalIfNeeded(audit, result.finishReason);
      let finishReason = this.mapFinishReason(result.finishReason, result.reachedLimit);
      audit.finish(finishReason, result.content, result.iterations,
        result.toolCallCount, result.reachedLimit, memory.list().length);
      if (!audit.isPersisted()) {
        log.error('audit finish persist failed runId=' + runId);
      }
      return this.buildResult(audit, agentId, result.content, result.iterations,
        result.toolCallCount, result.reachedLimit, finishReason);
    } catch (e) {
      let err = e as Error;
      audit.fail(err.message, memory.list().length);
      if (!audit.isPersisted()) {
        log.error('audit fail persist failed runId=' + runId);
      }
      throw err;
    }
  }

  private allocateRunId(sandbox: SubAgentSandbox): string {
    let base = SubAgentRunner.formatRunTimestamp(new Date());
    let candidate = base;
    let suffix = 2;
    while (sandbox.exists('audit/' + candidate + '.json')) {
      candidate = base + '-' + suffix.toString();
      suffix += 1;
    }
    return candidate;
  }

  private static formatRunTimestamp(date: Date): string {
    let pad = (n: number, width: number): string => n.toString().padStart(width, '0');
    return date.getFullYear().toString() + pad(date.getMonth() + 1, 2) + pad(date.getDate(), 2) +
      '-' + pad(date.getHours(), 2) + pad(date.getMinutes(), 2) + pad(date.getSeconds(), 2) +
      '-' + pad(date.getMilliseconds(), 3);
  }

  /** 无图片时保持纯文本（与主聊天一致），有图片时组装 OpenAI 多模态 content parts。 */
  private static buildUserContent(userMessage: string, imageDataUrls?: string[]): string | CloudContentPart[] {
    if (imageDataUrls === undefined || imageDataUrls.length === 0) {
      return userMessage;
    }
    let text = userMessage.trim().length > 0 ? userMessage.trim() : '请分析这张图片。';
    let textPart: CloudTextPart = { type: 'text', text: text };
    let parts: CloudContentPart[] = [textPart];
    for (let i = 0; i < imageDataUrls.length; i++) {
      let imageUrl: CloudImageUrl = { url: imageDataUrls[i] };
      let imagePart: CloudImagePart = { type: 'image_url', image_url: imageUrl };
      parts.push(imagePart);
    }
    return parts;
  }

  private buildSystemPrompt(spec: SubAgentSpec, memory: SubAgentMemory): string {
    let now = new Date();
    let dateLine = '当前日期: ' + formatLocalDateKey(now) + '，' + localWeekdayLabel(now) + '。';
    let digest = memory.promptDigest();
    let memoryBlock = digest.length > 0 ? '\n\n# 你的长期记忆（仅本助手可见）\n' + digest : '';
    let userProfileBlock = cachedUserProfilePromptBlock();
    let profileSection = userProfileBlock.length > 0 ? '\n\n' + userProfileBlock : '';
    return spec.systemPrompt + '\n\n' + dateLine + memoryBlock + profileSection;
  }

  private registerTools(toolRegistry: ChatToolRegistry, spec: SubAgentSpec,
    env: SubAgentToolEnv): string[] {
    let names: string[] = [];
    // 框架内置记忆工具
    let builtin = this.createBuiltinMemoryTools(env);
    for (let i = 0; i < builtin.length; i++) {
      this.assertToolNameUsable(builtin[i].name, names, spec.id);
      toolRegistry.registerTool(builtin[i]);
      names.push(builtin[i].name);
    }
    // spec 领域工具
    let specTools = spec.createTools(env);
    for (let i = 0; i < specTools.length; i++) {
      this.assertToolNameUsable(specTools[i].name, names, spec.id);
      toolRegistry.registerTool(specTools[i]);
      names.push(specTools[i].name);
    }
    return names;
  }

  private assertToolNameUsable(name: string, usedNames: string[], agentId: string): void {
    if (!TOOL_NAME_PATTERN.test(name)) {
      throw new Error('invalid tool name in agent ' + agentId + ': ' + name);
    }
    // 注册期显式校验，不依赖 registerTool 的静默替换语义。
    if (usedNames.indexOf(name) >= 0) {
      throw new Error('duplicate tool name in agent ' + agentId + ': ' + name);
    }
  }

  private createBuiltinMemoryTools(env: SubAgentToolEnv): ChatTool[] {
    return createMemoryTools(env.memory);
  }

  /**
   * onTrace 回调（设计稿 §7b 步骤7）：按已知 trace 格式提取 toolName/args/result，
   * 无论成败都写入结构化 toolCalls；success 经 SubAgentToolResultProbe 判定。
   * 提取失败（格式漂移）只记 trace 原文 + warn，不进 toolCalls（toolCallsComplete 会失真）。
   */
  private onTrace(audit: SubAgentAudit, line: string, log: AppModuleLogger): void {
    audit.appendTrace(line);
    let record = SubAgentRunner.parseTraceLine(line);
    if (record === null) {
      log.warn('trace format drift, toolCall not structured: ' + line);
      return;
    }
    audit.appendToolCall(record);
  }

  private static parseTraceLine(line: string): SubAgentToolCallRecord | null {
    if (!line.startsWith(TRACE_TOOL_PREFIX)) {
      return null;
    }
    let argsIndex = line.indexOf(TRACE_ARGS_MARKER);
    let resultIndex = line.indexOf(TRACE_RESULT_MARKER);
    if (argsIndex < 0 || resultIndex < 0 || resultIndex < argsIndex) {
      return null;
    }
    let toolName = line.substring(TRACE_TOOL_PREFIX.length, argsIndex);
    let argumentsText = line.substring(argsIndex + TRACE_ARGS_MARKER.length, resultIndex);
    let content = line.substring(resultIndex + TRACE_RESULT_MARKER.length);
    let success = SubAgentRunner.judgeSuccess(content);
    return {
      toolName: toolName,
      argumentsText: argumentsText,
      success: success,
      terminal: false,
      contentPreview: SubAgentAudit.contentPreview(content)
    };
  }

  private static judgeSuccess(content: string): boolean {
    try {
      let probe = parseJsonCompat<SubAgentToolResultProbe>(content);
      if (probe !== null && typeof probe === 'object' && probe.ok === false) {
        return false;
      }
      return true;
    } catch (e) {
      // 非 JSON（正常工具自由文本结果）→ 视为成功
      return true;
    }
  }

  /** finishReason==='tool_terminal' 时把最后一条 toolCall 标 terminal=true（唯一规则）。 */
  private markTerminalIfNeeded(audit: SubAgentAudit, finishReason: string): void {
    if (finishReason !== 'tool_terminal') {
      return;
    }
    let record = audit.currentRecord();
    if (record.toolCalls.length === 0) {
      return;
    }
    record.toolCalls[record.toolCalls.length - 1].terminal = true;
  }

  private mapFinishReason(raw: string, reachedLimit: boolean): string {
    if (reachedLimit) {
      return 'limit';
    }
    if (raw === 'tool_terminal') {
      return 'tool_terminal';
    }
    return 'stop';
  }

  private buildResult(audit: SubAgentAudit, agentId: string, content: string,
    iterations: number, toolCallCount: number, reachedLimit: boolean,
    finishReason: string): SubAgentRunResult {
    return {
      runId: audit.currentRecord().runId,
      agentId: agentId,
      content: content,
      iterations: iterations,
      toolCallCount: toolCallCount,
      reachedLimit: reachedLimit,
      finishReason: finishReason,
      auditPersisted: audit.isPersisted()
    };
  }
}
