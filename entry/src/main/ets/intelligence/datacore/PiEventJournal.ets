// 领域事件待投递日志（docs/PersonalIntelligenceLoopArchitecture.md §10.2）。
// 业务记录存储（餐食账本、行程信号）与 PersonalIntelligence HAR 之间无法形成原子事务：
// 业务写入成功后先登记事件，运行时可用时再重放进 HAR。登记按"动作 + 命名空间 + 键"去重，
// 同一键只保留最新一条；重放成功才移除，失败保留并在下次刷新时重试。

import type { PiSourceEnvelopeV1 } from './PiSourceEnvelope';

/** 日志上限：运行时长期不可用时丢弃最旧的登记，避免无限增长。 */
export const PI_JOURNAL_MAX_ENTRIES: number = 200;

export const PI_JOURNAL_PUBLISH: string = 'publish';
export const PI_JOURNAL_RETRACT: string = 'retract';

export interface PiJournalEntry {
  id: string;
  action: string;
  namespace: string;
  key: string;
  envelope: string;
  createdAt: string;
}

export interface PiJournalDocument {
  entries: PiJournalEntry[];
}

/** 日志载体的最小端口：生产实现为按身份分区的原子文件，测试可用内存实现。 */
export interface PiJournalStore {
  load(): string;
  save(content: string): void;
}

export class DataCoreEventJournal {
  private readonly store: PiJournalStore;

  constructor(store: PiJournalStore) {
    this.store = store;
  }

  appendPublish(envelope: PiSourceEnvelopeV1, now: string): void {
    const entry: PiJournalEntry = { id: PI_JOURNAL_PUBLISH + '\u001f' + envelope.namespace + '\u001f' + envelope.key,
      action: PI_JOURNAL_PUBLISH, namespace: envelope.namespace, key: envelope.key,
      envelope: JSON.stringify(envelope), createdAt: now };
    this.upsert(entry);
  }

  appendRetract(namespace: string, key: string, now: string): void {
    const entry: PiJournalEntry = { id: PI_JOURNAL_RETRACT + '\u001f' + namespace + '\u001f' + key,
      action: PI_JOURNAL_RETRACT, namespace: namespace, key: key, envelope: '', createdAt: now };
    this.upsert(entry);
  }

  list(): PiJournalEntry[] {
    return this.read().entries;
  }

  remove(ids: string[]): void {
    this.modify((document: PiJournalDocument): void => {
      const kept: PiJournalEntry[] = [];
      for (let i = 0; i < document.entries.length; i++) {
        if (ids.indexOf(document.entries[i].id) < 0) kept.push(document.entries[i]);
      }
      document.entries = kept;
    });
  }

  size(): number { return this.read().entries.length; }

  private upsert(entry: PiJournalEntry): void {
    this.modify((document: PiJournalDocument): void => {
      const kept: PiJournalEntry[] = [];
      for (let i = 0; i < document.entries.length; i++) {
        if (document.entries[i].id !== entry.id) kept.push(document.entries[i]);
      }
      kept.push(entry);
      if (kept.length > PI_JOURNAL_MAX_ENTRIES) kept.splice(0, kept.length - PI_JOURNAL_MAX_ENTRIES);
      document.entries = kept;
    });
  }

  private modify(update: (document: PiJournalDocument) => void): void {
    const document = this.read();
    update(document);
    this.store.save(JSON.stringify(document));
  }

  private read(): PiJournalDocument {
    const text = this.store.load();
    const empty: PiJournalDocument = { entries: [] };
    if (!text.trim()) return empty;
    try {
      const parsed = JSON.parse(text) as PiJournalDocument;
      if (parsed === null || typeof parsed !== 'object' || !Array.isArray(parsed.entries)) return empty;
      const entries: PiJournalEntry[] = [];
      for (let i = 0; i < parsed.entries.length; i++) {
        const entry = parsed.entries[i];
        if (entry === null || typeof entry !== 'object' || typeof entry.id !== 'string' ||
          typeof entry.action !== 'string' || typeof entry.namespace !== 'string' || typeof entry.key !== 'string' ||
          typeof entry.envelope !== 'string' || typeof entry.createdAt !== 'string') continue;
        entries.push({ id: entry.id, action: entry.action, namespace: entry.namespace, key: entry.key,
          envelope: entry.envelope, createdAt: entry.createdAt });
      }
      const document: PiJournalDocument = { entries: entries };
      return document;
    } catch (_) { return empty; }
  }
}
