import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { RecSignal } from './RecTypes';

// 外部信号存储（设计稿 §7.2）：分享链路识别出的快递取件信号持久化在
// <filesDir>/recommend/signals/express.json。
// 文件持久化（不用 AppStorage）：App 重启不丢未消费信号；消费后标记，幂等键含
// 信号 id 集合，重复消费不重复出推荐。

const SIGNALS_FILE = 'recommend/signals/express.json';
const SIGNAL_TTL_DAYS = 3;

export interface RecSignalDocument {
  signals: RecSignal[];
}

function emptySignalDoc(): RecSignalDocument {
  return { signals: [] };
}

export class RecSignals {
  private storage: DataManagerStorage;
  private filesDir: string;

  constructor(filesDir: string, storage: DataManagerStorage) {
    this.filesDir = filesDir;
    this.storage = storage;
  }

  private path(): string {
    return this.storage.join(this.filesDir, SIGNALS_FILE);
  }

  /** 未过期信号列表（读时惰性清理过期项）。 */
  load(nowMs: number): RecSignal[] {
    let doc = this.storage.readJson<RecSignalDocument>(this.path(), emptySignalDoc());
    let kept: RecSignal[] = [];
    let changed = false;
    for (let i = 0; i < doc.signals.length; i++) {
      let signal = doc.signals[i];
      let detected = new Date(signal.detectedAt).getTime();
      if (isNaN(detected) || nowMs - detected > SIGNAL_TTL_DAYS * 24 * 60 * 60 * 1000) {
        changed = true;
        continue; // 过期丢弃
      }
      kept.push(signal);
    }
    if (changed) {
      this.writeAll(kept);
    }
    return kept;
  }

  /**
   * 追加一条信号。同 id 已存在则更新（截图重复保存场景）。
   * 返回是否有新增/变化（供调用方决定是否触发推荐）。
   */
  add(signal: RecSignal): boolean {
    let doc = this.storage.readJson<RecSignalDocument>(this.path(), emptySignalDoc());
    let replaced = false;
    let signals: RecSignal[] = [];
    for (let i = 0; i < doc.signals.length; i++) {
      if (doc.signals[i].id === signal.id) {
        signals.push(signal);
        replaced = true;
      } else {
        signals.push(doc.signals[i]);
      }
    }
    if (!replaced) {
      signals.push(signal);
    }
    this.writeAll(signals);
    return true;
  }

  /** 消费成功出推荐后调用：删除信号（一次性信号语义）。 */
  consume(signalIds: string[]): void {
    let doc = this.storage.readJson<RecSignalDocument>(this.path(), emptySignalDoc());
    let kept: RecSignal[] = [];
    for (let i = 0; i < doc.signals.length; i++) {
      if (signalIds.indexOf(doc.signals[i].id) < 0) {
        kept.push(doc.signals[i]);
      }
    }
    if (kept.length !== doc.signals.length) {
      this.writeAll(kept);
    }
  }

  private writeAll(signals: RecSignal[]): void {
    let doc: RecSignalDocument = { signals: signals };
    this.storage.writeJsonAtomic(this.path(), doc as Object);
  }
}
