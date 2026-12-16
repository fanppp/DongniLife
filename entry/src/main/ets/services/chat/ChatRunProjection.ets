import { buildChatActionCardBlock, ChatCardAction } from '../../domain/chat/ChatActionCard';

export function cancelledChatContent(streamedContent: string, timedOut: boolean): string {
  return appendChatStopReason(streamedContent, timedOut ? '本次回复已超时。' : '已取消本次回复。');
}

export function unfinishedChatContent(streamedContent: string, loopDetected: boolean): string {
  let reason = loopDetected ? '检测到工具调用陷入重复，本次回复已提前停止。' : '工具调用轮数已达到上限，本次回复未完成。';
  let retryAction: ChatCardAction = { label: '重试',
    message: loopDetected ? '请换一种方法重试刚才的请求。' : '请重试刚才的请求。' };
  return appendChatStopReason(streamedContent, reason + '\n\n' +
    buildChatActionCardBlock('本次回复未完成，可重试', [retryAction]));
}

function appendChatStopReason(streamedContent: string, reason: string): string {
  let content = streamedContent.trim();
  if (content.length === 0) return reason;
  let lookup = content.toLowerCase();
  let lastOpen = lookup.lastIndexOf('<think>');
  let lastClose = lookup.lastIndexOf('</think>');
  if (lastOpen >= 0 && lastClose < lastOpen) return content + '\n</think>\n\n' + reason;
  return content + '\n\n' + reason;
}

function chatSnapshotFileUri(path: string): string {
  return path.startsWith('file://') ? path : 'file://' + path;
}

export function chatSnapshotImageFromLog(message: string, filesDir: string): string {
  let taggedMatch = message.match(/<img>(.*?)<hw>/);
  if (taggedMatch && taggedMatch[1]) return chatSnapshotFileUri(taggedMatch[1]);
  let absoluteMatch = message.match(/(\/[^\s]+agent_snapshot_[^\s]+\.jpg)/);
  if (absoluteMatch && absoluteMatch[1]) return chatSnapshotFileUri(absoluteMatch[1]);
  let fileNameMatch = message.match(/agent_snapshot_.*?\.jpg/);
  if (fileNameMatch && fileNameMatch[0]) return chatSnapshotFileUri(filesDir + '/' + fileNameMatch[0]);
  return '';
}
