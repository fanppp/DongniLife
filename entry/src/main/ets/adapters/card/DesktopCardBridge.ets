import { Want } from '@kit.AbilityKit';
import { AppLogger } from '../../utils/AppLogger';

/**
 * 桌面卡片 → App 的意图桥：卡片 router 动作带 {desktopCard:'chat'|'attach'} 拉起 EntryAbility，
 * 这里把它放进 AppStorage；Index 用 @StorageProp @Watch 消费（与 share / agentRoute 同一模式）。
 *
 *  - 'chat'   切到聊天 tab 并聚焦输入框（用户直接打字）
 *  - 'attach' 切到聊天 tab 并弹来源菜单（拍照/相册，复用聊天页「+」逻辑）
 */
export const DESKTOP_CARD_INTENT_KEY: string = 'desktopCardIntent';

/** 每次请求都换一个 token，即使同一意图连点两次也能触发 @Watch。 */
export class DesktopCardBridge {
  static enqueueWant(want: Want): void {
    try {
      if (want.parameters === undefined) return;
      const intent = String(want.parameters['desktopCard'] ?? '');
      if (intent !== 'chat' && intent !== 'attach') return;
      AppStorage.setOrCreate(DESKTOP_CARD_INTENT_KEY, intent + ':' + new Date().getTime().toString());
      AppLogger.info('DesktopCard', 'intent enqueued: ' + intent);
    } catch (e) {
      AppLogger.warnCause('DesktopCard', 'enqueue want failed', e as Error);
    }
  }

  /** Index 消费：返回意图并清空。 */
  static consume(): string {
    const raw = AppStorage.get<string>(DESKTOP_CARD_INTENT_KEY) ?? '';
    if (raw.length === 0) return '';
    AppStorage.setOrCreate(DESKTOP_CARD_INTENT_KEY, '');
    return raw.split(':')[0];
  }
}
