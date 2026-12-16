import { summarizeText } from '../../datamanager/DataManagerUtils';
import { recBusinessDate, recLocalDateKey } from '../RecTime';
import { REC_EVIDENCE_SIGNAL_PREFIX } from '../RecEvidence';
import {
  RecCandidate,
  RecContext,
  RecEvidence,
  RecScenario,
  RecScenarioDeps,
  RecSignal,
  RecSafeContext,
  RecTrigger,
  REC_TRIGGER_LOCATION_FENCE,
  REC_TRIGGER_TRIP_PLANNED
} from '../RecTypes';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { RecSignals, parseSignalDateRange, REC_SIGNALS_FILE_TRIP } from '../RecSignals';
import { dataManagerWarn } from '../../datamanager/DataManagerLog';
import { stringifyJsonCompat, parseJsonCompat } from '../../utils/JsonCompat';

// P3 场景：行程位置推荐（设计稿 docs/TripScenarioDesign.md §7）。
// 触发：trip_planned（save_trip 落盘）/ location_fence（围栏迁移或到达目的地城市）。
// 生成：端侧模板候选 R1 行前提醒 / R2 在途推荐 / R3 到家联动；证据 = signal-<id>。
// 反馈：仅 R2（trip-in-）completed 消费信号；R1/R3 completed 不消费（行程未走完）。
// 隐私：place/arrivedCity/pois 是端侧原文，只进池与 UI 展示，绝不外发（本场景不调 LLM）。

export const TRIP_SCENARIO_ID: string = 'trip';

const MODULE = 'TripScenario';
const DAY_MS: number = 24 * 60 * 60 * 1000;

// 围栏触发 payload（§5.3）：probe 层（网络/定位）产物，经 trigger.payload JSON 传入。
export interface TripFencePayload {
  fenceLabel: string;    // '在家'|'在公司'|'离家Xkm'|''（语义标签，无坐标）
  fenceChanged: boolean; // 本次是否迁移事件（R3 只对 true 生效）
  arrivedCity: string;   // canonical 归一化后的当前城市（''=未反查/失败）
  pois: string[];        // 到达时 place/around top3 名称（端侧原文只进模板）
}

export function emptyTripFencePayload(): TripFencePayload {
  return { fenceLabel: '', fenceChanged: false, arrivedCity: '', pois: [] };
}

/** 逐字段类型检查解析 payload；任何缺失/类型错 → 空 payload（绝不 throw）。 */
export function parseTripFencePayload(text: string): TripFencePayload {
  if (text.trim().length === 0) { return emptyTripFencePayload(); }
  try {
    let raw = parseJsonCompat<TripFencePayload>(text);
    if (raw === null || typeof raw !== 'object') { return emptyTripFencePayload(); }
    let out = emptyTripFencePayload();
    if (typeof raw.fenceLabel === 'string') { out.fenceLabel = raw.fenceLabel; }
    if (typeof raw.fenceChanged === 'boolean') { out.fenceChanged = raw.fenceChanged; }
    if (typeof raw.arrivedCity === 'string') { out.arrivedCity = raw.arrivedCity; }
    if (Array.isArray(raw.pois)) {
      let pois: string[] = [];
      for (let i = 0; i < raw.pois.length; i++) {
        if (typeof raw.pois[i] === 'string') { pois.push(raw.pois[i]); }
      }
      out.pois = pois;
    }
    return out;
  } catch (e) {
    return emptyTripFencePayload();
  }
}

// 城市名 canonical 归一化（§7.3 规则表）：trim → 全角转半角 → 去行政尾缀 → 小写。
// 到达判定 = 归一化后全等；不做包含/模糊匹配（宁漏报不误报）。
const CITY_SUFFIXES: string[] = ['特别行政区', '自治州', '地区', '盟', '市'];

export function normalizeCityName(name: string): string {
  if (typeof name !== 'string') { return ''; }
  let out = fullwidthToHalfwidth(name).trim();
  for (let i = 0; i < CITY_SUFFIXES.length; i++) {
    let suffix = CITY_SUFFIXES[i];
    if (out.length > suffix.length && out.endsWith(suffix)) {
      out = out.substring(0, out.length - suffix.length);
      break; // 只剥一层尾缀
    }
  }
  return out.toLowerCase();
}

function fullwidthToHalfwidth(text: string): string {
  let result = '';
  for (let i = 0; i < text.length; i++) {
    let code = text.charCodeAt(i);
    if (code === 0x3000) {
      result += ' ';
    } else if (code >= 0xFF01 && code <= 0xFF5E) {
      result += String.fromCharCode(code - 0xFEE0);
    } else {
      result += text.charAt(i);
    }
  }
  return result;
}

/** 解析后的行程信号（time='start~end' 解析成功才进入场景）。 */
export interface TripSignalInfo {
  signal: RecSignal;
  startDate: string; // YYYY-MM-DD
  endDate: string;
}

export function parseTripSignals(signals: RecSignal[]): TripSignalInfo[] {
  let out: TripSignalInfo[] = [];
  for (let i = 0; i < signals.length; i++) {
    let signal = signals[i];
    if (signal.kind !== 'trip') { continue; }
    let range = parseSignalDateRange(signal.time);
    if (range === null) {
      dataManagerWarn(MODULE + ' drop signal with bad time range: ' + signal.id);
      continue; // 坏信号丢弃不炸整次触发
    }
    out.push({ signal: signal, startDate: range.start, endDate: range.end });
  }
  return out;
}

export class TripScenario implements RecScenario {
  id: string = TRIP_SCENARIO_ID;
  private storage: DataManagerStorage;
  private filesDirProvider: () => string;
  // 最近一次装配的 payload（ruleCandidates 同步签名限制下的场景内暂存；
  // RecService 串行 onTrigger，装配与生成之间无并发）
  private lastPayload: TripFencePayload = emptyTripFencePayload();

  private reviewWeather?: () => Promise<void>;

  constructor(storage: DataManagerStorage, filesDirProvider: () => string, reviewWeather?: () => Promise<void>) {
    this.reviewWeather = reviewWeather;
    this.storage = storage;
    this.filesDirProvider = filesDirProvider;
  }

  match(trigger: RecTrigger): RecTrigger | null {
    if (trigger.scenarioId !== TRIP_SCENARIO_ID) { return null; }
    if (trigger.kind === REC_TRIGGER_TRIP_PLANNED || trigger.kind === REC_TRIGGER_LOCATION_FENCE) {
      return trigger;
    }
    return null;
  }

  async assemble(deps: RecScenarioDeps, trigger: RecTrigger): Promise<RecContext> {
    if (trigger.kind === REC_TRIGGER_TRIP_PLANNED && this.reviewWeather) void this.reviewWeather();
    let now = deps.now();
    let payload = parseTripFencePayload(trigger.payload);
    this.lastPayload = payload;
    let signals = deps.readSignals().filter((s: RecSignal): boolean => s.kind === 'trip');
    let contextHash = this.computeContextHash(signals, payload);
    return {
      scenarioId: TRIP_SCENARIO_ID,
      now: now.toISOString(),
      timeSlot: '', // trip 不依赖餐段
      businessDate: recBusinessDate(now),
      profileLines: [],
      meals: [],
      eatEvents: [],
      signals: signals,
      locationLabel: deps.locationLabel(),
      contextHash: contextHash
    };
  }

  private computeContextHash(signals: RecSignal[], payload: TripFencePayload): string {
    let parts: string[] = [];
    for (let i = 0; i < signals.length; i++) {
      let s = signals[i];
      parts.push(s.id + ':' + s.place + ':' + s.time + ':' + (s.arrived === true ? '1' : '0'));
    }
    parts.sort();
    let pois = payload.pois.slice();
    pois.sort();
    let material = 'trip-ctx-v2\u001e' + parts.join('\u001f') +
      '\u001e' + payload.fenceLabel + '\u001e' + (payload.fenceChanged ? '1' : '0') +
      '\u001e' + payload.arrivedCity + '\u001e' + pois.join('\u001f');
    return this.storage.sha256Text(material);
  }

  /**
   * 端侧模板候选（§7.3）：每信号最多 1 条，优先序 R2 > R3 > R1。
   * 同步纯函数（payload 来自 assemble 暂存，RecService 串行保证一致性）。
   */
  ruleCandidates(ctx: RecContext): RecCandidate[] {
    let payload = this.lastPayload;
    let trips = parseTripSignals(ctx.signals);
    let nowDate = new Date(ctx.now);
    let todayKey = recLocalDateKey(nowDate);
    let tomorrowKey = recLocalDateKey(new Date(nowDate.getTime() + DAY_MS));
    let candidates: RecCandidate[] = [];
    // R3 只出一条（到家联动与具体信号绑定，取最近的明日行程）
    let homeCandidate: RecCandidate | null = null;

    for (let i = 0; i < trips.length && i < 5; i++) {
      let trip = trips[i];
      let signal = trip.signal;
      let arrived = signal.arrived === true;
      // R2 在途推荐：payload.arrivedCity 非空且与信号 place canonical 全等 且 pois 非空
      if (payload.arrivedCity.length > 0 && payload.pois.length > 0 &&
        normalizeCityName(payload.arrivedCity) === normalizeCityName(signal.place)) {
        candidates.push(this.buildArrivedCandidate(signal, payload));
        continue; // 每信号最多 1 条
      }
      // R3 到家联动：迁移事件 + 到在家 + 该信号明天出发
      if (homeCandidate === null && payload.fenceChanged && payload.fenceLabel === '在家' &&
        trip.startDate === tomorrowKey) {
        homeCandidate = this.buildHomeCandidate(signal);
        continue;
      }
      // R1 行前提醒：今天/明天出发且未到达
      if (!arrived && (trip.startDate === todayKey || trip.startDate === tomorrowKey)) {
        candidates.push(this.buildPreTripCandidate(signal, trip.startDate === todayKey));
      }
    }
    if (homeCandidate !== null) {
      candidates.push(homeCandidate);
    }
    return candidates;
  }

  private buildPreTripCandidate(signal: RecSignal, isToday: boolean): RecCandidate {
    let title = '出发去' + signal.place;
    let desc = isToday ? '车票证件充电器，出发前过一遍。' : '明天出发，今晚收拾好行李。';
    let evidence: RecEvidence[] = [
      { ref: REC_EVIDENCE_SIGNAL_PREFIX + signal.id, label: '你保存的行程安排' }
    ];
    return {
      id: 'trip-pre-' + signal.id,
      scenarioId: TRIP_SCENARIO_ID,
      title: summarizeText(title, 20),
      desc: summarizeText(desc, 60),
      reason: summarizeText('你的行程安排', 20),
      topic: 'trip-pre-' + signal.id,
      evidence: evidence,
      category: 'trip',
      generatedBy: 'rule-template'
    };
  }

  private buildArrivedCandidate(signal: RecSignal, payload: TripFencePayload): RecCandidate {
    let title = '到' + signal.place + '了';
    let poiParts: string[] = [];
    for (let i = 0; i < payload.pois.length && i < 2; i++) {
      poiParts.push(payload.pois[i]);
    }
    let desc = poiParts.length > 0 ? '附近可以去：' + poiParts.join('、') + '。' : '你正在旅行中，注意安全。';
    let evidence: RecEvidence[] = [
      { ref: REC_EVIDENCE_SIGNAL_PREFIX + signal.id, label: '你保存的行程安排' }
    ];
    return {
      id: 'trip-in-' + signal.id,
      scenarioId: TRIP_SCENARIO_ID,
      title: summarizeText(title, 20),
      desc: summarizeText(desc, 60),
      reason: summarizeText('你正在旅行中', 20),
      topic: 'trip-in-' + signal.id,
      evidence: evidence,
      category: 'trip',
      generatedBy: 'rule-template'
    };
  }

  private buildHomeCandidate(signal: RecSignal): RecCandidate {
    let title = '到家了';
    let desc = '明天要去' + signal.place + '，行李收拾好了吗？';
    let evidence: RecEvidence[] = [
      { ref: REC_EVIDENCE_SIGNAL_PREFIX + signal.id, label: '你保存的行程安排' }
    ];
    return {
      id: 'trip-home-' + signal.id,
      scenarioId: TRIP_SCENARIO_ID,
      title: summarizeText(title, 20),
      desc: summarizeText(desc, 60),
      reason: summarizeText('明天有行程', 20),
      topic: 'trip-home-' + signal.id,
      evidence: evidence,
      category: 'trip',
      generatedBy: 'rule-template'
    };
  }

  /** P3 纯端侧模板，不调 LLM（place/pois 是原文，不外发；评测断言恒 null）。 */
  llmPrompt(_safe: RecSafeContext): string | null {
    return null;
  }

  expiresAt(ctx: RecContext, candidate: RecCandidate): string {
    let nowMs = new Date(ctx.now).getTime();
    let signalId = '';
    if (candidate.id.startsWith('trip-in-')) { signalId = candidate.id.substring('trip-in-'.length); }
    else if (candidate.id.startsWith('trip-pre-')) { signalId = candidate.id.substring('trip-pre-'.length); }
    else if (candidate.id.startsWith('trip-home-')) { signalId = candidate.id.substring('trip-home-'.length); }
    let trip = this.findTrip(ctx, signalId);
    if (candidate.id.startsWith('trip-pre-') && trip !== null) {
      // R1 = startDate 当天 23:59 本地
      return endOfLocalDay(trip.startDate, nowMs);
    }
    if (candidate.id.startsWith('trip-in-') && trip !== null) {
      // R2 = min(endDate+1天, now+72h)
      let endDatePlus = new Date(trip.endDate + 'T00:00:00').getTime() + DAY_MS;
      let capped = Math.min(endDatePlus, nowMs + 72 * 60 * 60 * 1000);
      return new Date(capped).toISOString();
    }
    // R3 = 今天 23:59 本地
    return endOfLocalDay(recLocalDateKey(new Date(nowMs)), nowMs);
  }

  private findTrip(ctx: RecContext, signalId: string): TripSignalInfo | null {
    if (signalId.length === 0) { return null; }
    let trips = parseTripSignals(ctx.signals);
    for (let i = 0; i < trips.length; i++) {
      if (trips[i].signal.id === signalId) { return trips[i]; }
    }
    return null;
  }

  /** 仅 R2（trip-in-）completed → 消费信号（行程结束一次性语义）。 */
  onFeedback: (kind: string, candidate: RecCandidate) => void =
    (kind: string, candidate: RecCandidate): void => {
      if (kind !== 'completed') { return; }
      if (!candidate.id.startsWith('trip-in-')) { return; }
      let signalId = candidate.id.substring('trip-in-'.length);
      if (signalId.length === 0) { return; }
      let signals = new RecSignals(this.filesDirProvider(), this.storage, REC_SIGNALS_FILE_TRIP);
      signals.consume([signalId]);
    };
}

function endOfLocalDay(dateKey: string, fallbackMs: number): string {
  let base = new Date(dateKey + 'T23:59:59');
  if (isNaN(base.getTime())) { return new Date(fallbackMs + DAY_MS).toISOString(); }
  return base.toISOString();
}

/** trip 信号 id 生成（save_trip 与评测共用）：'trip-<startCompact>-<hash8>'。 */
export function buildTripSignalId(destination: string, startDate: string, endDate: string,
  storage: DataManagerStorage): string {
  let hash = storage.sha256Text(destination + '|' + startDate + '|' + endDate);
  return 'trip-' + startDate.replace(/-/g, '') + '-' + hash.substring(0, 8);
}

/** save_trip 的 ttlDays 折算：ceil((endDate+1天 - detectedAt)/1天)，clamp [1,60]。 */
export function computeTripTtlDays(endDate: string, detectedAtMs: number): number {
  let endMs = new Date(endDate + 'T00:00:00').getTime() + DAY_MS;
  if (isNaN(endMs)) { return 3; }
  let days = Math.ceil((endMs - detectedAtMs) / DAY_MS);
  if (days < 1) { return 1; }
  if (days > 60) { return 60; }
  return days;
}

/** TripFencePayload → trigger.payload JSON（probe 层构造触发用）。 */
export function stringifyTripFencePayload(payload: TripFencePayload): string {
  return stringifyJsonCompat(payload as Object);
}
