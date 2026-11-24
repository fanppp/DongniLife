export function cancelledChatContent(streamedContent: string, timedOut: boolean): string {
  let content = streamedContent.trim();
  let reason = timedOut ? '本次回复已超时。' : '已取消本次回复。';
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
