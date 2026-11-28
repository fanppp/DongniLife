import { CloudChatMessage, CloudContentPart, CloudTextPart } from '../../ports/model/CloudModelPort';

export const CHAT_IMAGE_ATTACHMENT_ONLY_PROMPT: string = '请分析这张图片。';
export const CHAT_IMAGE_ATTACHMENT_MAX_COUNT: number = 9;
// 云端 planner（vLLM limit-mm-per-prompt）每个请求最多携带的图片数；
// 历史图片与本轮多附件都按此预算裁剪，只保留最新的若干张。
export const CHAT_CLOUD_IMAGE_MAX_COUNT: number = 1;
export const CHAT_HISTORY_IMAGE_PLACEHOLDER: string = '（历史图片已省略，仅保留最新图片）';

/**
 * 云端每请求图片预算的唯一实现（单一底座）。唯一调用点是 CloudModelClient.buildChatRequestBody——
 * 所有发往云端模型的请求（主聊天 ChatReactAgent / 子 Agent AgentRuntime / 首页推荐 / 分享洞察 / 邮件分析…）
 * 都必经那里，因此各上层路径不得再自己裁一遍。
 * 从最新消息往前、消息内也从后往前，实际放行 CHAT_CLOUD_IMAGE_MAX_COUNT 张 image_url 就停，
 * 其余 image_url 移除并在该消息文本末尾追加占位，tool_calls / tool_call_id 原样保留。
 * 按实际送出张数计预算（不按不同 URL 数）：同一张图在多条消息里重复出现时也只放行一张。
 */
export function applyCloudImageBudget(messages: CloudChatMessage[]): CloudChatMessage[] {
  let budget = CHAT_CLOUD_IMAGE_MAX_COUNT;
  let allowance: boolean[][] = messages.map((): boolean[] => []);
  for (let i = messages.length - 1; i >= 0 && budget > 0; i--) {
    let content = messages[i].content;
    if (!Array.isArray(content)) continue;
    let flags = new Array<boolean>(content.length).fill(false);
    for (let j = content.length - 1; j >= 0 && budget > 0; j--) {
      if (content[j].type === 'image_url') { flags[j] = true; budget -= 1; }
    }
    allowance[i] = flags;
  }
  return messages.map((message: CloudChatMessage, index: number): CloudChatMessage => {
    let content = message.content;
    if (!Array.isArray(content)) return message;
    let kept: CloudContentPart[] = [];
    let dropped = 0;
    for (let j = 0; j < content.length; j++) {
      // 预算耗尽后经过的消息 allowance 为空数组：其中的 image_url 一律不放行
      let allowed = allowance[index].length > 0 && allowance[index][j];
      if (content[j].type === 'image_url' && !allowed) { dropped += 1; continue; }
      kept.push(content[j]);
    }
    if (dropped === 0) return message;
    let next: CloudChatMessage = { role: message.role, content: appendImagePlaceholder(kept), name: message.name,
      tool_calls: message.tool_calls, tool_call_id: message.tool_call_id };
    return next;
  });
}

/** 被裁掉图片的消息：文本末尾追加占位，保证 content 仍是合法的多模态 parts（至少一个 text part）。 */
function appendImagePlaceholder(parts: CloudContentPart[]): CloudContentPart[] {
  let result: CloudContentPart[] = parts.slice();
  let textPart: CloudTextPart | undefined = undefined;
  for (let i = 0; i < result.length; i++) {
    if (result[i].type === 'text') { textPart = result[i] as CloudTextPart; break; }
  }
  if (textPart === undefined) {
    result.unshift({ type: 'text', text: CHAT_HISTORY_IMAGE_PLACEHOLDER });
    return result;
  }
  let merged: CloudTextPart = { type: 'text',
    text: textPart.text.length > 0 ? textPart.text + '\n' + CHAT_HISTORY_IMAGE_PLACEHOLDER : CHAT_HISTORY_IMAGE_PLACEHOLDER };
  let at = result.indexOf(textPart);
  result[at] = merged;
  return result;
}

export function normalizeChatImageAttachments(uris: string[]): string[] {
  let normalized: string[] = [];
  for (let i = 0; i < uris.length && normalized.length < CHAT_IMAGE_ATTACHMENT_MAX_COUNT; i++) {
    let uri = uris[i].trim();
    if (uri.length > 0 && normalized.indexOf(uri) < 0) normalized.push(uri);
  }
  return normalized;
}

export function chatCloudUserContentWithImages(text: string, imageDataUrls: string[]): string | CloudContentPart[] {
  let normalizedText = text.trim();
  let images = normalizeChatImageAttachments(imageDataUrls);
  if (images.length === 0) return normalizedText;
  let parts: CloudContentPart[] = [
    { type: 'text', text: normalizedText.length > 0 ? normalizedText : CHAT_IMAGE_ATTACHMENT_ONLY_PROMPT }
  ];
  for (let i = 0; i < images.length; i++) parts.push({ type: 'image_url', image_url: { url: images[i] } });
  return parts;
}
