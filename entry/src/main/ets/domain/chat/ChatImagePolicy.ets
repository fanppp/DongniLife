import { CloudContentPart } from '../../ports/model/CloudModelPort';

export const CHAT_IMAGE_ATTACHMENT_ONLY_PROMPT: string = '请分析这张图片。';
export const CHAT_IMAGE_ATTACHMENT_MAX_COUNT: number = 9;
// 云端 planner（vLLM limit-mm-per-prompt）每个请求最多携带的图片数；
// 历史图片与本轮多附件都按此预算裁剪，只保留最新的若干张。
export const CHAT_CLOUD_IMAGE_MAX_COUNT: number = 1;
export const CHAT_HISTORY_IMAGE_PLACEHOLDER: string = '（历史图片已省略，仅保留最新图片）';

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
