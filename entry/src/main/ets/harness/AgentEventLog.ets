import { AppLogger, AppModuleLogger } from '../utils/AppLogger';
import { stringifyJsonCompat } from '../utils/JsonCompat';
import {
  AGENT_EVENT_CONTEXT_COMPRESSED,
  AGENT_EVENT_END,
  AGENT_EVENT_ERROR,
  AGENT_EVENT_MESSAGE_UPDATE,
  AGENT_EVENT_RUN_CANCELLED,
  AGENT_EVENT_START,
  AGENT_EVENT_THINKING_UPDATE,
  AGENT_EVENT_TOOL_END,
  AGENT_EVENT_TOOL_START,
  AGENT_EVENT_TURN_END,
  AGENT_EVENT_TURN_START,
  AgentEndEvent,
  AgentErrorEvent,
  AgentEvent,
  AgentStartEvent,
  ContextCompressedEvent,
  ToolExecutionEndEvent,
  ToolExecutionStartEvent
} from './AgentHarnessTypes';

// 事件→hilog 的通用订阅者（设计稿 §4.2 可观测性）：对话链路的统一日志出口，
// 替代散落各处的 appendCloudLog/dataManagerInfo。delta 类高频事件只记长度，
// 不刷屏；其余事件记关键字段。

export class AgentEventLog {
  private log: AppModuleLogger;

  constructor() {
    this.log = AppLogger.forModule('AgentHarness');
  }

  onEvent(event: AgentEvent): void {
    let head = '[' + event.agentId + '/' + event.runId + '] ' + event.kind;
    switch (event.kind) {
      case AGENT_EVENT_START: {
        let e = event as AgentStartEvent;
        this.log.info(head + ' model=' + e.model + ' tools=' + e.registeredTools.join(',') +
          ' promptChars=' + e.userMessage.length.toString());
        break;
      }
      case AGENT_EVENT_MESSAGE_UPDATE: {
        // 高频：不打每条 delta，避免刷屏（终稿在 agent_end 有汇总）
        break;
      }
      case AGENT_EVENT_THINKING_UPDATE: {
        break;
      }
      case AGENT_EVENT_TOOL_START: {
        let e = event as ToolExecutionStartEvent;
        this.log.info(head + ' tool=' + e.toolName);
        break;
      }
      case AGENT_EVENT_TOOL_END: {
        let e = event as ToolExecutionEndEvent;
        this.log.info(head + ' tool=' + e.toolName + ' success=' + e.success.toString() +
          ' terminal=' + e.terminal.toString() + ' ms=' + e.durationMs.toString());
        break;
      }
      case AGENT_EVENT_CONTEXT_COMPRESSED: {
        let e = event as ContextCompressedEvent;
        this.log.info(head + ' tokens ' + e.originalEstimatedTokens.toString() + '->' +
          e.estimatedTokens.toString() + ' retainedRounds=' + e.retainedRounds.toString());
        break;
      }
      case AGENT_EVENT_TURN_START:
      case AGENT_EVENT_TURN_END: {
        this.log.info(head);
        break;
      }
      case AGENT_EVENT_RUN_CANCELLED: {
        this.log.warn(head + ' run cancelled');
        break;
      }
      case AGENT_EVENT_ERROR: {
        let e = event as AgentErrorEvent;
        this.log.error(head + ' ' + e.message);
        break;
      }
      case AGENT_EVENT_END: {
        let e = event as AgentEndEvent;
        this.log.info(head + ' finishReason=' + e.finishReason + ' iterations=' + e.iterations.toString() +
          ' toolCalls=' + e.toolCallCount.toString() + ' contentChars=' + e.content.length.toString());
        break;
      }
      default: {
        this.log.info(head + ' ' + stringifyJsonCompat(event as Object));
        break;
      }
    }
  }
}
