import { ChatMessage, ChatSessionRecord, ChatSessionSummary } from './ChatSessionTypes';
import { ChatVoiceMetadata } from './VoiceInteractionTypes';

function copyVoice(voice: ChatVoiceMetadata): ChatVoiceMetadata {
  return { input: voice.input, provider: voice.provider, status: voice.status, transcript: voice.transcript,
    confidence: voice.confidence, audioUri: voice.audioUri, voice: voice.voice, error: voice.error,
    createdAt: voice.createdAt };
}

export function copyChatMessage(message: ChatMessage): ChatMessage {
  let copy: ChatMessage = { id: message.id, role: message.role, kind: message.kind, content: message.content,
    thinkingContent: message.thinkingContent, thinkingCollapsed: message.thinkingCollapsed,
    trace: message.trace.slice(), collapsed: message.collapsed, createdAt: message.createdAt,
    imagePath: message.imagePath, imagePaths: message.imagePaths === undefined ? undefined : message.imagePaths.slice(),
    streamingActive: message.streamingActive, streamingVersion: message.streamingVersion };
  if (message.voice !== undefined) copy.voice = copyVoice(message.voice);
  return copy;
}

export function copyChatSessionSummary(session: ChatSessionSummary): ChatSessionSummary {
  return { id: session.id, title: session.title, mode: session.mode, fileName: session.fileName,
    createdAt: session.createdAt, updatedAt: session.updatedAt, messageCount: session.messageCount,
    lastMessagePreview: session.lastMessagePreview, customTitle: session.customTitle,
    pinned: session.pinned, pinnedAt: session.pinnedAt };
}

export function copyChatSessionRecord(session: ChatSessionRecord): ChatSessionRecord {
  return { id: session.id, title: session.title, mode: session.mode, createdAt: session.createdAt,
    updatedAt: session.updatedAt, messages: session.messages.map((message: ChatMessage): ChatMessage => copyChatMessage(message)),
    contextSummary: session.contextSummary, contextSummaryUpdatedAt: session.contextSummaryUpdatedAt,
    contextSummaryUntilMessageId: session.contextSummaryUntilMessageId,
    contextSummaryMessageCount: session.contextSummaryMessageCount, customTitle: session.customTitle,
    pinned: session.pinned, pinnedAt: session.pinnedAt };
}
