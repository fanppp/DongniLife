export const CHAT_MODE_CLOUD_AGENT: string = 'cloud_agent';
export const CHAT_MODE_LOCAL_INFERENCE: string = 'local_inference';

export function chatModeLabel(mode: string): string {
  if (mode === CHAT_MODE_LOCAL_INFERENCE) return '本地推理';
  return '云端智能体';
}
