import { CloudContentPart } from '../../ports/model/CloudModelPort';

export const CHAT_IMAGE_ATTACHMENT_ONLY_PROMPT: string = '请分析这张图片。';
export const CHAT_IMAGE_ATTACHMENT_MAX_COUNT: number = 9;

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
