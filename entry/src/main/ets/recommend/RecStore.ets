import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import {
  RecAuditRecord,
  RecFeedbackDocument,
  RecFeedbackEntry,
  RecFeedbackLogDocument,
  RecFeedbackRecord,
  RecPoolDocument,
  RecPoolItem
} from './RecTypes';

// 持久化（设计稿 §8）：pool.json + feedback.json + audit/，复用 DataManagerStorage。
// 每个读/写/反馈入口先 prune 过期项（三处统一调用）。feedback.json 走串行写队列。
// 审计只增不删；写失败置 persisted 标记不反杀业务（同 SubAgentAudit 旁路原则）。

const REC_ROOT = 'recommend';
const POOL_FILE = 'recommend/pool.json';
const FEEDBACK_FILE = 'recommend/feedback.json';
const FEEDBACK_LOG_FILE = 'recommend/feedback-log.json';

function emptyPool(): RecPoolDocument {
  return { generated_at: '', scenario_hashes: {}, items: [] };
}

function emptyFeedback(): RecFeedbackDocument {
  return { entries: [] };
}

function emptyFeedbackLog(): RecFeedbackLogDocument {
  return { records: [] };
}

export class RecStore {
  private storage: DataManagerStorage;
  private filesDir: string;
  private feedbackChain: Promise<void> = Promise.resolve();

  constructor(filesDir: string, storage: DataManagerStorage) {
    this.filesDir = filesDir;
    this.storage = storage;
  }

  private root(): string {
    return this.storage.join(this.filesDir, REC_ROOT);
  }

  private auditDir(): string {
    return this.storage.join(this.root(), 'audit');
  }

  ensureDirs(): void {
    this.storage.ensureDir(this.root());
    this.storage.ensureDir(this.auditDir());
  }

  // —— 池 ——

  /** 读池前先 prune 过期项（§7.1）。 */
  loadPool(nowMs: number): RecPoolDocument {
    let pool = this.storage.readJson<RecPoolDocument>(this.storage.join(this.filesDir, POOL_FILE), emptyPool());
    return this.prunePool(pool, nowMs);
  }

  private prunePool(pool: RecPoolDocument, nowMs: number): RecPoolDocument {
    let kept: RecPoolItem[] = [];
    for (let i = 0; i < pool.items.length; i++) {
      let item = pool.items[i];
      if (this.isExpired(item, nowMs)) { continue; }
      kept.push(item);
    }
    let pruned: RecPoolDocument = {
      generated_at: pool.generated_at,
      scenario_hashes: pool.scenario_hashes,
      items: kept
    };
    return pruned;
  }

  private isExpired(item: RecPoolItem, nowMs: number): boolean {
    if (item.expiresAt.length === 0) { return false; }
    let expiry = new Date(item.expiresAt).getTime();
    if (isNaN(expiry)) { return false; }
    return expiry <= nowMs;
  }

  /** 写池：调用方负责传入已 prune 的 items；这里再兜底 prune 一次后原子写。 */
  writePool(pool: RecPoolDocument, nowMs: number): void {
    this.ensureDirs();
    let pruned = this.prunePool(pool, nowMs);
    this.storage.writeJsonAtomic(this.storage.join(this.filesDir, POOL_FILE), pruned as Object);
  }

  readScenarioHash(pool: RecPoolDocument, scenarioId: string): string {
    let value = pool.scenario_hashes[scenarioId];
    return value === undefined ? '' : value;
  }

  // —— 反馈（串行写队列，同 SubAgentMemory） ——

  loadFeedback(): RecFeedbackDocument {
    return this.storage.readJson<RecFeedbackDocument>(this.storage.join(this.filesDir, FEEDBACK_FILE), emptyFeedback());
  }

  private enqueueFeedback(op: () => void): Promise<void> {
    let next = this.feedbackChain.then((): void => { op(); });
    this.feedbackChain = next.catch((): void => {});
    return next;
  }

  /**
   * 记录一次反馈（§7.1）：主题级累计 + 重复去重（1分钟窗）+ 冷却。
   * useful/completed 解除冷却；dismissCount 达阈值置 7 天冷却。
   */
  recordFeedback(topic: string, poolItemId: string, kind: string, nowMs: number): Promise<void> {
    return this.enqueueFeedback((): void => {
      this.ensureDirs();
      let logPath = this.storage.join(this.filesDir, FEEDBACK_LOG_FILE);
      let log = this.storage.readJson<RecFeedbackLogDocument>(logPath, emptyFeedbackLog());
      // 重复反馈去重：同一 (topic, poolItemId, kind) 1 分钟内只记一次
      let nowIso = new Date(nowMs).toISOString();
      for (let i = 0; i < log.records.length; i++) {
        let rec = log.records[i];
        if (rec.topic === topic && rec.poolItemId === poolItemId && rec.kind === kind) {
          let prevMs = new Date(rec.at).getTime();
          if (!isNaN(prevMs) && nowMs - prevMs < 60000) {
            return; // 去重窗口内，丢弃
          }
        }
      }
      let record: RecFeedbackRecord = { topic: topic, poolItemId: poolItemId, kind: kind, at: nowIso };
      log.records.push(record);
      this.storage.writeJsonAtomic(logPath, log as Object);

      let fbPath = this.storage.join(this.filesDir, FEEDBACK_FILE);
      let fb = this.storage.readJson<RecFeedbackDocument>(fbPath, emptyFeedback());
      let entry = this.findOrCreateEntry(fb, topic, nowIso);
      if (kind === 'useful') { entry.usefulCount += 1; entry.cooldownUntil = ''; }
      else if (kind === 'completed') { entry.completedCount += 1; entry.cooldownUntil = ''; }
      else if (kind === 'dismissed') {
        entry.dismissCount += 1;
        if (entry.dismissCount >= 2) {
          entry.cooldownUntil = new Date(nowMs + 7 * 24 * 60 * 60 * 1000).toISOString();
        }
      }
      entry.lastAt = nowIso;
      this.storage.writeJsonAtomic(fbPath, fb as Object);
    });
  }

  private findOrCreateEntry(fb: RecFeedbackDocument, topic: string, nowIso: string): RecFeedbackEntry {
    for (let i = 0; i < fb.entries.length; i++) {
      if (fb.entries[i].topic === topic) { return fb.entries[i]; }
    }
    let entry: RecFeedbackEntry = {
      topic: topic,
      usefulCount: 0,
      dismissCount: 0,
      completedCount: 0,
      cooldownUntil: '',
      lastAt: nowIso
    };
    fb.entries.push(entry);
    return entry;
  }

  /** topic 是否在冷却中。 */
  isTopicCooling(topic: string, fb: RecFeedbackDocument, nowMs: number): boolean {
    for (let i = 0; i < fb.entries.length; i++) {
      let entry = fb.entries[i];
      if (entry.topic === topic && entry.cooldownUntil.length > 0) {
        let until = new Date(entry.cooldownUntil).getTime();
        if (!isNaN(until) && until > nowMs) { return true; }
      }
    }
    return false;
  }

  topicUsefulCount(topic: string, fb: RecFeedbackDocument): number {
    for (let i = 0; i < fb.entries.length; i++) {
      if (fb.entries[i].topic === topic) { return fb.entries[i].usefulCount; }
    }
    return 0;
  }

  // —— 审计（只增不删，runId 存在性探测命名，同 agents/） ——

  allocateRunId(scenarioId: string, nowMs: number): string {
    let base = scenarioId + '-' + this.formatRunTimestamp(new Date(nowMs));
    let candidate = base;
    let suffix = 2;
    while (this.storage.exists(this.storage.join(this.auditDir(), candidate + '.json'))) {
      candidate = base + '-' + suffix.toString();
      suffix += 1;
    }
    return candidate;
  }

  writeAudit(record: RecAuditRecord): boolean {
    try {
      this.ensureDirs();
      this.storage.writeJsonAtomic(this.storage.join(this.auditDir(), record.runId + '.json'), record as Object);
      return true;
    } catch (e) {
      return false;
    }
  }

  listAuditFiles(): string[] {
    return this.storage.listDir(this.auditDir());
  }

  readAudit(runId: string): RecAuditRecord | null {
    let path = this.storage.join(this.auditDir(), runId + '.json');
    if (!this.storage.exists(path)) { return null; }
    return this.storage.readJson<RecAuditRecord | null>(path, null);
  }

  private formatRunTimestamp(date: Date): string {
    let pad = (n: number, w: number): string => n.toString().padStart(w, '0');
    return date.getFullYear().toString() + pad(date.getMonth() + 1, 2) + pad(date.getDate(), 2) +
      '-' + pad(date.getHours(), 2) + pad(date.getMinutes(), 2) + pad(date.getSeconds(), 2) +
      '-' + pad(date.getMilliseconds(), 3);
  }
}
