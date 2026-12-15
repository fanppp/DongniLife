import type { AgentSessionStore } from '../../adapters/agent/AgentAdapterTypes';
import type { HealthMealReceiptPort } from './HealthMealTools';
import { createChatMessage, CHAT_MESSAGE_KIND_CHAT } from '../../domain/chat/ChatSessionTypes';

const RECEIPT_ID_PREFIX: string = 'receipt-';

/** 成功回执写入会话：子Agent历史只存 user + 最终 assistant，工具结果不落盘的话下一轮不知道已记录。 */
export function mealSessionReceipt(store: AgentSessionStore): HealthMealReceiptPort {
  return async (text: string): Promise<void> => {
    const message = createChatMessage(RECEIPT_ID_PREFIX + new Date().getTime().toString(),
      'assistant', CHAT_MESSAGE_KIND_CHAT, text, new Date().getTime());
    await store.appendAssistant(message);
  };
}
