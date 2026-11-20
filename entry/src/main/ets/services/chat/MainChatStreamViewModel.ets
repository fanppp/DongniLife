import { buildAssistantStreamingRenderContent, createChatStreamThinkingState, parseChatStreamThinkingDelta,
  ChatStreamThinkingState } from '../../pages/chat/ChatSessionTypes';

export interface MainChatStreamSnapshot {
  content: string;
  visibleContent: string;
  thinkingContent: string;
  toolTraceLines: string[];
}

export class MainChatStreamViewModel {
  private thinkingEnabled: boolean;
  private state: ChatStreamThinkingState;
  private snapshotValue: MainChatStreamSnapshot = {
    content: '', visibleContent: '', thinkingContent: '', toolTraceLines: []
  };

  constructor(thinkingEnabled: boolean) {
    this.thinkingEnabled = thinkingEnabled;
    this.state = createChatStreamThinkingState(thinkingEnabled);
  }

  apply(kind: string, content?: string, toolName?: string, argumentsText?: string): MainChatStreamSnapshot {
    if (kind === 'message_update') {
      let delta = content === undefined ? '' : content;
      this.snapshotValue.content += delta;
      if (this.thinkingEnabled) {
        let parsed = parseChatStreamThinkingDelta(delta, this.state);
        this.state = parsed.state;
        this.snapshotValue.thinkingContent += parsed.thinkingDelta;
        this.snapshotValue.visibleContent += parsed.contentDelta;
      }
    } else if (kind === 'tool_end') {
      this.snapshotValue.toolTraceLines.push('工具：' + (toolName === undefined ? '' : toolName) +
        '\n参数：' + (argumentsText === undefined ? '' : argumentsText) +
        '\n结果：' + (content === undefined ? '' : content));
    }
    return this.snapshot();
  }

  renderContent(): string {
    return this.thinkingEnabled ? buildAssistantStreamingRenderContent(
      this.snapshotValue.visibleContent, this.snapshotValue.thinkingContent) : this.snapshotValue.content;
  }

  snapshot(): MainChatStreamSnapshot {
    return { content: this.snapshotValue.content, visibleContent: this.snapshotValue.visibleContent,
      thinkingContent: this.snapshotValue.thinkingContent,
      toolTraceLines: this.snapshotValue.toolTraceLines.slice() };
  }
}
