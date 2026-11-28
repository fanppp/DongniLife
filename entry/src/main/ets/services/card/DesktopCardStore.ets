import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { AppLogger } from '../../utils/AppLogger';

/**
 * 桌面服务卡片 ⇄ App 的跨进程快照信箱。
 *
 * 卡片进程不跑模型（设计稿 P4"算好存着"）：App 侧在推荐刷新/记录完成后 writeSnapshot，
 * FormExtension 的 onAddForm/onUpdateForm 同步 readSnapshot 出卡。
 *
 * 全部用 preferences 的 Sync 系 API：onAddForm 必须同步返回 BindingData，不能 await。
 * 每次读写后 removePreferencesFromCache——FormExtension 与 App 是不同进程，
 * 不清缓存另一进程会读到陈旧值（TemplateForm 实测）。
 */

/** 卡面一行的最小数据（只放展示所需，不含任何原文/坐标）。 */
export interface DesktopCardItem {
  id: string;        // pool item id（反馈回写用）
  topic: string;     // 反馈冷却用
  title: string;
  desc: string;
}

export interface DesktopCardSnapshot {
  moment: DesktopCardItem[];   // 此刻推荐（最新 1 条）
  guess: DesktopCardItem[];    // 猜你喜欢（最新 2 条）
  updatedAt: string;
}

const PREFS_NAME = 'desktop_card_mailbox';
const KEY_SNAPSHOT = 'snapshot';
const KEY_FORM_IDS = 'form_ids';

export class DesktopCardStore {
  private readonly context: common.Context;

  constructor(context: common.Context) {
    this.context = context;
  }

  /** App 侧写快照（同步，毫秒级）。 */
  writeSnapshot(snapshot: DesktopCardSnapshot): void {
    try {
      const prefs = this.open();
      prefs.putSync(KEY_SNAPSHOT, JSON.stringify(snapshot));
      prefs.flushSync();
      this.evict();
    } catch (e) {
      AppLogger.warnCause('DesktopCard', 'write snapshot failed', e as Error);
    }
  }

  /** FormExtension 侧读快照（同步）；没有/坏了返回空快照（卡面出待机文案）。 */
  readSnapshot(): DesktopCardSnapshot {
    try {
      this.evict();
      const raw = this.open().getSync(KEY_SNAPSHOT, '') as string;
      if (raw.trim().length === 0) return DesktopCardStore.empty();
      const probe = JSON.parse(raw) as DesktopCardSnapshot;
      if (probe === null || !Array.isArray(probe.moment) || !Array.isArray(probe.guess)) return DesktopCardStore.empty();
      return probe;
    } catch (_) {
      return DesktopCardStore.empty();
    }
  }

  /** 登记/注销 formId（App 侧遍历它 updateForm 远程刷新）。 */
  addFormId(formId: string): void {
    const ids = this.formIds();
    if (ids.indexOf(formId) < 0) { ids.push(formId); this.saveFormIds(ids); }
  }

  removeFormId(formId: string): void {
    const ids = this.formIds().filter((id: string): boolean => id !== formId);
    this.saveFormIds(ids);
  }

  formIds(): string[] {
    try {
      this.evict();
      const raw = this.open().getSync(KEY_FORM_IDS, '[]') as string;
      const probe = JSON.parse(raw) as string[];
      return Array.isArray(probe) ? probe : [];
    } catch (_) {
      return [];
    }
  }

  static empty(): DesktopCardSnapshot {
    return { moment: [], guess: [], updatedAt: '' };
  }

  private saveFormIds(ids: string[]): void {
    try {
      const prefs = this.open();
      prefs.putSync(KEY_FORM_IDS, JSON.stringify(ids));
      prefs.flushSync();
      this.evict();
    } catch (e) {
      AppLogger.warnCause('DesktopCard', 'save form ids failed', e as Error);
    }
  }

  private open(): preferences.Preferences {
    return preferences.getPreferencesSync(this.context, { name: PREFS_NAME });
  }

  /** SDK 只有 callback/promise 版，没有 Sync 版；不 await（fire-and-forget），TemplateForm 实测可用。 */
  private evict(): void {
    try { preferences.removePreferencesFromCache(this.context, PREFS_NAME); } catch (_) { /* 可选 */ }
  }
}
