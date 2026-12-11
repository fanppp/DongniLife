import { fileIo as fs } from '@kit.CoreFileKit';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { ExpressRecord } from '../domain/records/ExpressRecordPolicy';
import { parseJsonCompat, stringifyJsonCompat } from '../utils/JsonCompat';
import { RecSignal } from './RecTypes';

// 外部信号存储（设计稿 §7.2 / TripScenarioDesign §5.2）：
//   P2 快递信号 → recommend/signals/express.json
//   P3 行程信号 → recommend/signals/trip.json
// 文件持久化（不用 AppStorage）：App 重启不丢未消费信号；消费后标记，幂等键含
// 信号 id 集合，重复消费不重复出推荐。

// 受控文件名：只接受这两个模块级常量（防路径注入/误写，构造器内校验）
export const REC_SIGNALS_FILE_EXPRESS: string = 'recommend/signals/express.json';
export const REC_SIGNALS_FILE_TRIP: string = 'recommend/signals/trip.json';

const SIGNAL_TTL_DAYS = 3;
const SIGNAL_TTL_MIN_DAYS = 1;
const SIGNAL_TTL_MAX_DAYS = 60;

export interface RecSignalDocument {
  signals: RecSignal[];
  expressHistory?: ExpressSignalHistoryEntry[];
  expressLegacyImported?: boolean;
}

interface ExpressSignalHistoryEntry {
  ownerKey: string;
  record: ExpressRecord;
}

function emptySignalDoc(): RecSignalDocument {
  return { signals: [] };
}

/** 每条信号有效 TTL 天数：缺省/非法 → 默认 3 天（express 行为零变化）。 */
function effectiveTtlDays(signal: RecSignal): number {
  let days = signal.ttlDays;
  if (typeof days === 'number' && days >= SIGNAL_TTL_MIN_DAYS && days <= SIGNAL_TTL_MAX_DAYS) {
    return days;
  }
  return SIGNAL_TTL_DAYS;
}

/** 解析 trip 信号 time='YYYY-MM-DD~YYYY-MM-DD'；失败返回 null（信号不动/不参与）。 */
export interface RecSignalDateRange {
  start: string;
  end: string;
}

export function parseSignalDateRange(time: string): RecSignalDateRange | null {
  if (typeof time !== 'string') { return null; }
  let parts = time.split('~');
  if (parts.length !== 2) { return null; }
  let start = parts[0].trim();
  let end = parts[1].trim();
  let datePattern = /^\d{4}-\d{2}-\d{2}$/;
  if (!datePattern.test(start) || !datePattern.test(end)) { return null; }
  if (isNaN(new Date(start + 'T00:00:00').getTime()) || isNaN(new Date(end + 'T00:00:00').getTime())) {
    return null;
  }
  if (end < start) { return null; }
  return { start: start, end: end };
}

export class RecSignals {
  private storage: DataManagerStorage;
  private filesDir: string;

  constructor(filesDir: string, storage: DataManagerStorage,
    fileName: string = REC_SIGNALS_FILE_EXPRESS) {
    // 受控文件名校验：编程错误早暴露（设计稿 §5.2）
    if (fileName !== REC_SIGNALS_FILE_EXPRESS && fileName !== REC_SIGNALS_FILE_TRIP) {
      throw new Error('RecSignals: uncontrolled file name: ' + fileName);
    }
    this.filesDir = filesDir;
    this.storage = storage;
    this.fileName = fileName;
  }

  private fileName: string;

  private path(): string {
    return this.storage.join(this.filesDir, this.fileName);
  }

  /** 未过期信号列表（读时惰性清理过期项）。 */
  load(nowMs: number): RecSignal[] {
    let doc = this.readDocument();
    let kept: RecSignal[] = [];
    let changed = false;
    for (let i = 0; i < doc.signals.length; i++) {
      let signal = doc.signals[i];
      let detected = new Date(signal.detectedAt).getTime();
      if (isNaN(detected) || nowMs - detected > effectiveTtlDays(signal) * 24 * 60 * 60 * 1000) {
        changed = true;
        continue; // 过期丢弃
      }
      kept.push(signal);
    }
    if (changed) {
      this.captureLegacyExpress(doc);
      doc.signals = kept;
      this.writeAll(doc);
    }
    return kept;
  }

  /**
   * 追加一条信号。同 id 已存在则更新（截图重复保存/行程重存场景）。
   * 更新分支做到达状态不变量合并（TripScenarioDesign §5.2）：
   *   arrived = 旧true || 新true；arrivedCity/arrivedPois 新值非空取新、否则保留旧。
   * express 信号这些字段恒 undefined/false，合并逻辑对其行为零影响。
   */
  add(signal: RecSignal): boolean {
    let doc = this.readDocument();
    this.addToDocument(doc, signal);
    this.writeAll(doc);
    return true;
  }

  readExpressHistory(ownerKey: string): ExpressRecord[] {
    let doc = this.readDocument();
    this.captureLegacyExpress(doc);
    return (doc.expressHistory ?? [])
      .filter((entry: ExpressSignalHistoryEntry): boolean => entry.ownerKey === ownerKey)
      .map<ExpressRecord>((entry: ExpressSignalHistoryEntry): ExpressRecord => entry.record);
  }

  addExpressRecord(record: ExpressRecord, ownerKey: string): void {
    let doc = this.readDocument();
    this.captureLegacyExpress(doc);
    let history = doc.expressHistory ?? [];
    history.push({ ownerKey, record });
    doc.expressHistory = history;
    this.addToDocument(doc, {
      id: record.id, kind: 'express', place: record.station, order: record.pickupCode,
      time: '', detectedAt: record.recordedAt
    });
    this.writeAll(doc);
  }

  setExpressRecordStatus(id: string, status: string): void {
    if (this.fileName !== REC_SIGNALS_FILE_EXPRESS) { return; }
    const doc = this.readDocument();
    this.captureLegacyExpress(doc);
    const entry = (doc.expressHistory ?? [])
      .find((candidate: ExpressSignalHistoryEntry): boolean => candidate.record.id === id);
    if (entry === undefined || entry.record.status === status) { return; }
    entry.record.status = status;
    this.writeAll(doc);
  }

  importLegacyExpress(source: RecSignals, ownerKey: string, nowMs: number): void {
    if (ownerKey.length === 0 || this.fileName !== REC_SIGNALS_FILE_EXPRESS ||
      source.fileName !== REC_SIGNALS_FILE_EXPRESS || this.path() === source.path()) { return; }
    const destination = this.readDocument();
    if (destination.expressLegacyImported === true) { return; }
    const legacy = source.readDocument();
    source.captureLegacyExpress(legacy);
    const history = destination.expressHistory ?? [];
    const knownIds = new Set<string>(history.map((entry: ExpressSignalHistoryEntry): string => entry.record.id));
    const knownSources = new Set<string>(history.map((entry: ExpressSignalHistoryEntry): string => entry.record.sourceKey));
    const legacySignals = new Map<string, RecSignal>();
    for (const signal of legacy.signals) { legacySignals.set(signal.id, signal); }
    for (const entry of legacy.expressHistory ?? []) {
      if (entry.ownerKey !== '' && entry.ownerKey !== ownerKey) { continue; }
      const record = entry.record;
      if (knownIds.has(record.id) || knownSources.has(record.sourceKey)) { continue; }
      history.push({ ownerKey, record });
      knownIds.add(record.id);
      knownSources.add(record.sourceKey);
      const signal = legacySignals.get(record.id);
      if (signal === undefined || record.status === '已完成') { continue; }
      const age = nowMs - Date.parse(signal.detectedAt);
      if (Number.isFinite(age) && age >= 0 && age <= effectiveTtlDays(signal) * 24 * 60 * 60 * 1000) {
        this.addToDocument(destination, signal);
      }
    }
    destination.expressHistory = history;
    destination.expressLegacyImported = true;
    this.writeAll(destination);
  }

  private captureLegacyExpress(doc: RecSignalDocument): void {
    if (this.fileName !== REC_SIGNALS_FILE_EXPRESS) { return; }
    let history = doc.expressHistory ?? [];
    let known = new Set<string>();
    for (const entry of history) { known.add(entry.record.id); }
    for (const signal of doc.signals) {
      if (signal.kind !== 'express' || known.has(signal.id)) { continue; }
      let record: ExpressRecord = {
        sourceKey: signal.id, id: signal.id, recordedAt: signal.detectedAt,
        station: signal.place, pickupCode: signal.order, status: '待取件'
      };
      history.push({ ownerKey: '', record });
    }
    doc.expressHistory = history;
  }

  private addToDocument(doc: RecSignalDocument, signal: RecSignal): void {
    let replaced = false;
    let signals: RecSignal[] = [];
    for (let i = 0; i < doc.signals.length; i++) {
      if (doc.signals[i].id === signal.id) {
        signals.push(RecSignals.mergeArrivalState(doc.signals[i], signal));
        replaced = true;
      } else {
        signals.push(doc.signals[i]);
      }
    }
    if (!replaced) {
      signals.push(signal);
    }
    doc.signals = signals;
  }

  private static mergeArrivalState(old: RecSignal, incoming: RecSignal): RecSignal {
    let merged: RecSignal = {
      id: incoming.id,
      kind: incoming.kind,
      place: incoming.place,
      order: incoming.order,
      time: incoming.time,
      detectedAt: incoming.detectedAt
    };
    if (incoming.ttlDays !== undefined) { merged.ttlDays = incoming.ttlDays; }
    merged.arrived = old.arrived === true || incoming.arrived === true;
    let city = incoming.arrivedCity;
    if (city !== undefined && city.length > 0) {
      merged.arrivedCity = city;
    } else if (old.arrivedCity !== undefined && old.arrivedCity.length > 0) {
      merged.arrivedCity = old.arrivedCity;
    }
    let pois = incoming.arrivedPois;
    if (pois !== undefined && pois.length > 0) {
      merged.arrivedPois = pois;
    } else if (old.arrivedPois !== undefined && old.arrivedPois.length > 0) {
      merged.arrivedPois = old.arrivedPois;
    }
    return merged;
  }

  /** 消费成功出推荐后调用：删除信号（一次性信号语义）。 */
  consume(signalIds: string[]): void {
    let doc = this.readDocument();
    this.captureLegacyExpress(doc);
    let kept: RecSignal[] = [];
    for (let i = 0; i < doc.signals.length; i++) {
      if (signalIds.indexOf(doc.signals[i].id) < 0) {
        kept.push(doc.signals[i]);
      }
    }
    if (kept.length !== doc.signals.length) {
      doc.signals = kept;
      for (const entry of doc.expressHistory ?? []) {
        if (signalIds.indexOf(entry.record.id) >= 0) { entry.record.status = '已完成'; }
      }
      this.writeAll(doc);
    }
  }

  /**
   * 删除日期区间与 [startDate,endDate] 闭区间重叠、且 id != exceptId 的信号
   * （TripScenarioDesign §5.2/§9：save_trip 覆盖旧行程，杜绝旧目的地 stale 补发）。
   * 区间解析失败的信号不动。只在 trip.json 上调用。返回被移除的信号，供调用方同步其下游对象。
   */
  consumeOverlapping(startDate: string, endDate: string, exceptId: string): RecSignal[] {
    let doc = this.readDocument();
    let kept: RecSignal[] = [];
    let removed: RecSignal[] = [];
    for (let i = 0; i < doc.signals.length; i++) {
      let signal = doc.signals[i];
      if (signal.id === exceptId) {
        kept.push(signal);
        continue;
      }
      let range = parseSignalDateRange(signal.time);
      if (range === null) {
        kept.push(signal); // 解析失败不动
        continue;
      }
      // 闭区间重叠：start <= otherEnd && end >= otherStart（字符串日期序即时间序）
      let overlaps = startDate <= range.end && endDate >= range.start;
      if (overlaps) {
        removed.push(signal);
      } else {
        kept.push(signal);
      }
    }
    if (kept.length !== doc.signals.length) {
      doc.signals = kept;
      this.writeAll(doc);
    }
    return removed;
  }

  private readDocument(): RecSignalDocument {
    const path = this.path();
    if (this.fileName !== REC_SIGNALS_FILE_EXPRESS) {
      return this.storage.readJson<RecSignalDocument>(path, emptySignalDoc());
    }
    const text = this.storage.readTextForUpdate(path);
    return text === null ? emptySignalDoc() : parseJsonCompat<RecSignalDocument>(text);
  }

  private writeAll(doc: RecSignalDocument): void {
    const path = this.path();
    if (this.fileName !== REC_SIGNALS_FILE_EXPRESS) {
      this.storage.writeJsonAtomic(path, doc as Object);
      return;
    }
    // The history and reminder share a file so completion and creation each use one rename.
    const temporary = path + '.express-write';
    this.storage.ensureDir(this.storage.dirname(path));
    this.storage.prepareExternalWrite(path);
    const file = fs.openSync(temporary, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      try {
        fs.writeSync(file.fd, stringifyJsonCompat(doc as Object));
        fs.fsyncSync(file.fd);
      } finally {
        fs.closeSync(file);
      }
      fs.renameSync(temporary, path);
      this.storage.invalidateExternalWrite(path);
    } catch (error) {
      try { fs.unlinkSync(temporary); } catch (_cleanupError) {}
      throw error as Error;
    }
  }
}
