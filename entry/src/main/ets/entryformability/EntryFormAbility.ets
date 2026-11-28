/**
 * 桌面服务卡片提供方（4*4 智能卡）。
 *
 * 卡片进程不跑模型（设计稿 P4"算好存着"）：
 *  - onAddForm / onUpdateForm：同步读 DesktopCardStore 信箱 → BindingData 出卡
 *  - onFormEvent(message)：卡片按钮回传
 *      {method:'feedback', kind, topic, itemId} → 直接写 RecStore 反馈（不唤醒 App）
 *      router 类动作（问懂你 / 加图）在卡片侧直接 postCardAction router 拉起 EntryAbility，不经这里
 *  - onRemoveForm：注销 formId
 *
 * onAddForm 必须同步返回 BindingData，所以全部用 preferences Sync 系 API，不能 await。
 */
import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DesktopCardSnapshot, DesktopCardStore } from '../services/card/DesktopCardStore';
import { RecStore } from '../recommend/RecStore';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';

const TAG: string = 'DesktopCardForm';
const DOMAIN: number = 0xFF00;

/** 卡片 message 事件载荷（postCardAction 的 params）。 */
interface CardMessage {
  method?: string;
  kind?: string;     // feedback: 'useful' | 'dismissed' | 'completed'
  topic?: string;
  itemId?: string;
}

export default class EntryFormAbility extends FormExtensionAbility {
  private store(): DesktopCardStore { return new DesktopCardStore(this.context); }

  onAddForm(want: Want): formBindingData.FormBindingData {
    const params: Record<string, Object> = (want.parameters ?? {}) as Record<string, Object>;
    const formId = String(params[formInfo.FormParam.IDENTITY_KEY] ?? '');
    hilog.info(DOMAIN, TAG, '[onAddForm] %{public}s', formId);
    if (formId.length > 0) this.store().addFormId(formId);
    return formBindingData.createFormBindingData(EntryFormAbility.binding(this.store().readSnapshot()));
  }

  onUpdateForm(formId: string): void {
    const data = formBindingData.createFormBindingData(EntryFormAbility.binding(this.store().readSnapshot()));
    formProvider.updateForm(formId, data)
      .then((): void => { hilog.info(DOMAIN, TAG, 'updateForm ok %{public}s', formId); })
      .catch((e: Error): void => { hilog.warn(DOMAIN, TAG, 'updateForm fail %{public}s %{public}s', formId, e.message); });
  }

  onFormEvent(formId: string, message: string): void {
    hilog.info(DOMAIN, TAG, '[onFormEvent] %{public}s %{public}s', formId, message);
    let msg: CardMessage | null = null;
    try { msg = JSON.parse(message) as CardMessage; } catch (_) { return; }
    if (msg === null || msg.method !== 'feedback') return;
    const kind = msg.kind ?? '';
    const topic = msg.topic ?? '';
    const itemId = msg.itemId ?? '';
    if (kind.length === 0 || topic.length === 0 || itemId.length === 0) return;
    // 反馈直接落推荐池的 feedback.json：下次 App 刷新推荐时同一份文件生效（与首页三态按钮同源）
    try {
      new RecStore(this.context.filesDir, new DataManagerStorage()).recordFeedback(topic, itemId, kind, Date.now());
      hilog.info(DOMAIN, TAG, 'feedback recorded topic=%{public}s kind=%{public}s', topic, kind);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'feedback failed %{public}s', (e as Error).message);
    }
  }

  onRemoveForm(formId: string): void {
    hilog.info(DOMAIN, TAG, '[onRemoveForm] %{public}s', formId);
    this.store().removeFormId(formId);
  }

  onCastToNormalForm(formId: string): void {
    // 转为普通卡片后不再刷新，注销即可
    this.store().removeFormId(formId);
  }

  onAcquireFormState(_want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }

  /** BindingData 顶层 key = 卡面 @LocalStorageProp 名。 */
  private static binding(snapshot: DesktopCardSnapshot): Record<string, Object> {
    const map: Record<string, Object> = {
      'momentJson': JSON.stringify(snapshot.moment),
      'guessJson': JSON.stringify(snapshot.guess),
      'updatedAt': snapshot.updatedAt
    };
    return map;
  }
}
