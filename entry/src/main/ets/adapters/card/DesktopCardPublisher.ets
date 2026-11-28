import { formBindingData, formProvider } from '@kit.FormKit';
import { common } from '@kit.AbilityKit';
import { HomeTaskSuggestion } from '../../domain/home/HomeTaskSuggestion';
import { RecPoolItem } from '../../recommend/RecTypes';
import { AppLogger } from '../../utils/AppLogger';
import { DesktopCardItem, DesktopCardSnapshot, DesktopCardStore } from '../../services/card/DesktopCardStore';

/**
 * 桌面卡发布器：推荐快照 → 信箱 → 刷所有已登记的桌面卡。
 * 只在 App 侧推荐刷新后调用（"算好存着"），卡片进程永不跑模型。
 */
export class DesktopCardPublisher {
  private readonly store: DesktopCardStore;

  constructor(context: common.Context) {
    this.store = new DesktopCardStore(context);
  }

  /**
   * @param moment   此刻推荐（首页同一份快照）
   * @param guess    猜你喜欢（首页同一份快照）
   */
  publish(moment: RecPoolItem[], guess: HomeTaskSuggestion[]): void {
    const snapshot: DesktopCardSnapshot = {
      moment: DesktopCardPublisher.fromPool(moment, 1),
      guess: DesktopCardPublisher.fromSuggestions(guess, 2),
      updatedAt: new Date().toISOString()
    };
    try {
      this.store.writeSnapshot(snapshot);
    } catch (e) {
      AppLogger.warnCause('DesktopCard', 'write snapshot failed', e as Error);
      return;
    }
    const data = formBindingData.createFormBindingData({
      'momentJson': JSON.stringify(snapshot.moment),
      'guessJson': JSON.stringify(snapshot.guess),
      'updatedAt': snapshot.updatedAt
    } as Record<string, Object>);
    for (const formId of this.store.formIds()) {
      formProvider.updateForm(formId, data)
        .then((): void => { AppLogger.info('DesktopCard', 'card updated ' + formId); })
        .catch((e: Error): void => { AppLogger.warnCause('DesktopCard', 'updateForm failed ' + formId, e); });
    }
  }

  /** 只放展示所需字段；不带 evidence/原文/坐标。 */
  private static fromPool(items: RecPoolItem[], limit: number): DesktopCardItem[] {
    const out: DesktopCardItem[] = [];
    for (const item of items) {
      if (out.length >= limit) break;
      out.push({ id: item.candidate.id, topic: item.candidate.topic, title: item.candidate.title, desc: item.candidate.desc });
    }
    return out;
  }

  /** 猜你喜欢没有 topic/反馈冷却：topic 给空串，卡面不渲染它的反馈按钮。 */
  private static fromSuggestions(items: HomeTaskSuggestion[], limit: number): DesktopCardItem[] {
    const out: DesktopCardItem[] = [];
    for (const item of items) {
      if (out.length >= limit) break;
      out.push({ id: item.id, topic: '', title: item.title, desc: item.reason });
    }
    return out;
  }
}
