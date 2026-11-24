import { ChatMessage, ChatSessionRecord } from '../../domain/chat/ChatSessionTypes';
import { CloudChatMessage } from '../../ports/model/CloudModelPort';
import {
  ChatContextBudgetSettings, ChatContextCompressionSplit,
  buildCloudContextMessagesWithCurrentRequest, buildCloudContextMessagesAfterExistingSummaryCoverage,
  contextSummaryMessageCountForCoverage, estimateCloudContextTokens, messagesAfterExistingContextSummaryCoverage,
  messagesAfterKnownContextSummaryCoverage, messagesWithoutCurrentRequest, nonRetreatingContextSummaryUntilMessageId,
  shouldAppendContextCompressionNotice, shouldCompressCloudContext,
  splitChatMessagesForContextCompressionExact, buildLocalExtractiveChatSummary, buildLocalExtractiveFallbackSummary
} from '../../domain/chat/ChatContextBudget';
import { CloudChatContextPreparation } from '../../domain/chat/ChatPageViewModelTypes';
import { ChatContextCompositionPort } from '../../ports/chat/ChatTurnPort';

export interface ChatContextComposerDependencies {
  settings: ChatContextBudgetSettings;
  systemMessage: CloudChatMessage;
  summarize: (previousSummary: string, olderMessages: ChatMessage[]) => Promise<string>;
}

export class ChatContextComposer implements ChatContextCompositionPort {
  private deps: ChatContextComposerDependencies;

  constructor(deps: ChatContextComposerDependencies) { this.deps = deps; }

  async compose(activeSession: ChatSessionRecord, currentUserMessage: ChatMessage):
    Promise<CloudChatContextPreparation> {
    let history = messagesWithoutCurrentRequest(activeSession.messages, currentUserMessage.id);
    let full = buildCloudContextMessagesWithCurrentRequest(this.deps.systemMessage, '', history, currentUserMessage);
    let originalTokens = estimateCloudContextTokens(full);
    let previous = activeSession.contextSummary === undefined ? '' : activeSession.contextSummary.trim();
    let coverage = previous.length === 0 || activeSession.contextSummaryUntilMessageId === undefined ? '' :
      activeSession.contextSummaryUntilMessageId;
    let previousCount = activeSession.contextSummaryMessageCount === undefined ?
      contextSummaryMessageCountForCoverage(history, coverage, 0) : activeSession.contextSummaryMessageCount;
    if (!shouldCompressCloudContext(full, this.deps.settings) && previous.length === 0) {
      return this.result(full, false, false, 'none', '', '', 0, originalTokens, originalTokens, 0, false, currentUserMessage);
    }
    let tail = previous.length > 0 ? messagesAfterExistingContextSummaryCoverage(history, coverage) : history;
    let split = splitChatMessagesForContextCompressionExact(tail, this.deps.settings.keepRecentTurns);
    let summary = previous;
    if (split.olderMessages.length > 0) summary = await this.deps.summarize(previous, split.olderMessages);
    if (summary.length === 0 && split.olderMessages.length > 0) {
      summary = buildLocalExtractiveChatSummary(previous, split.olderMessages);
    }
    let compressed = buildCloudContextMessagesWithCurrentRequest(this.deps.systemMessage, summary,
      split.retainedMessages, currentUserMessage);
    let retained = split.retainedRoundCount;
    while (shouldCompressCloudContext(compressed, this.deps.settings) && retained > 0) {
      let previousOlderCount = split.olderMessages.length;
      let nextSplit = splitChatMessagesForContextCompressionExact(tail, retained - 1);
      let addedMessages = nextSplit.olderMessages.slice(previousOlderCount);
      if (addedMessages.length > 0) {
        let addition = buildLocalExtractiveFallbackSummary(addedMessages);
        let nextSummary = buildLocalExtractiveChatSummary(summary, addedMessages);
        if (nextSummary.indexOf(addition) < 0) break;
        summary = nextSummary;
      }
      retained -= 1;
      split = nextSplit;
      compressed = buildCloudContextMessagesWithCurrentRequest(this.deps.systemMessage, summary,
        split.retainedMessages, currentUserMessage);
    }
    let nextCoverage = nonRetreatingContextSummaryUntilMessageId(history, coverage, split.summaryUntilMessageId);
    let estimated = estimateCloudContextTokens(compressed);
    let updated = summary !== previous || nextCoverage !== coverage;
    let count = contextSummaryMessageCountForCoverage(history, nextCoverage, previousCount);
    return this.result(compressed, summary.length > 0, updated, updated ? (previous.length > 0 ? 'updated' : 'created') : 'reused',
      summary, nextCoverage, count, estimated, originalTokens, split.retainedRoundCount,
      shouldCompressCloudContext(compressed, this.deps.settings), currentUserMessage,
      shouldAppendContextCompressionNotice(activeSession.messages, updated));
  }

  private result(messages: CloudChatMessage[], using: boolean, updated: boolean,
    action: 'none' | 'created' | 'reused' | 'updated', summary: string, coverage: string, count: number,
    estimated: number, original: number, retained: number, overBudget: boolean,
    current: ChatMessage, notice: boolean = false): CloudChatContextPreparation {
    let tail = messages.length > 0 && messages[messages.length - 1].role === 'user' &&
      typeof messages[messages.length - 1].content === 'string' &&
      messages[messages.length - 1].content === current.content.trim();
    return { messages: messages, usingCompressedContext: using, summaryUpdated: updated,
      noticeNeeded: notice, compressionAction: action, summary: summary,
      summaryUntilMessageId: coverage, summaryMessageCount: count, estimatedTokens: estimated,
      originalEstimatedTokens: original, retainedRounds: retained, currentRequestAtTail: tail,
      overBudgetAfterCompression: overBudget };
  }
}
