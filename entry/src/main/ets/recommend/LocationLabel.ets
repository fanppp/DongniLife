// 位置语义化（设计稿 §4.1/§6.1）。端侧脱敏层：经纬度 → 语义标签，原始坐标绝不外发。
// P1 恒返回 ''（无定位权限）；P3 接入 geoLocationManager + haversine 围栏 + 高德 regeocode。

export const REC_LOC_HOME: string = '在家';
export const REC_LOC_WORK: string = '在公司';

const FENCE_RADIUS_METERS: number = 300;

export interface RecGeoPoint {
  latitude: number;
  longitude: number;
}

/** P1 占位：无定位能力，恒返回空标签（管线其余部分不依赖位置也能跑）。 */
export function recLocationLabelP1(): string {
  return '';
}

/**
 * haversine 距离（米）。纯数学，端侧计算，P3 围栏判定用。
 * 现在实现并单测，P3 直接接真实坐标。
 */
export function recHaversineMeters(a: RecGeoPoint, b: RecGeoPoint): number {
  let toRad = (deg: number): number => deg * Math.PI / 180;
  let earthRadius = 6371000;
  let dLat = toRad(b.latitude - a.latitude);
  let dLon = toRad(b.longitude - a.longitude);
  let lat1 = toRad(a.latitude);
  let lat2 = toRad(b.latitude);
  let h = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(lat1) * Math.cos(lat2) * Math.sin(dLon / 2) * Math.sin(dLon / 2);
  let c = 2 * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h));
  return earthRadius * c;
}

/**
 * 围栏语义化（P3 用）：当前位置 vs 家/公司坐标 → 在家/在公司/离家Xkm。
 * 只返回语义标签，绝不返回坐标。
 */
export function recFenceLabel(current: RecGeoPoint, home: RecGeoPoint | null,
  work: RecGeoPoint | null): string {
  if (home !== null && recHaversineMeters(current, home) <= FENCE_RADIUS_METERS) {
    return REC_LOC_HOME;
  }
  if (work !== null && recHaversineMeters(current, work) <= FENCE_RADIUS_METERS) {
    return REC_LOC_WORK;
  }
  if (home !== null) {
    let km = Math.round(recHaversineMeters(current, home) / 1000);
    if (km > 0) { return '离家' + km.toString() + 'km'; }
  }
  return '';
}

// —— P3：围栏迁移检测（持久化基线，TripScenarioDesign §6）——
// 纯函数/纯模块状态，零 @kit 依赖，node adapter 可评测。

export interface RecFenceTransition {
  fromLabel: string; // 上次标签（''=基线缺失）
  toLabel: string;   // 本次标签
  at: string;        // ISO
}

export interface RecLocationState {
  schemaVersion: number;
  lastLabel: string;
  updatedAt: string; // ISO
}

export const REC_LOCATION_STATE_VERSION: number = 1;
const FENCE_BASELINE_FRESH_MS: number = 24 * 60 * 60 * 1000;

/** 基线是否可用（版本认识 + 有标签 + 24h 内新鲜）。 */
export function recLocationStateUsable(state: RecLocationState | null, nowMs: number): boolean {
  if (state === null) { return false; }
  if (state.schemaVersion !== REC_LOCATION_STATE_VERSION) { return false; }
  if (typeof state.lastLabel !== 'string' || state.lastLabel.length === 0) { return false; }
  let updated = new Date(state.updatedAt).getTime();
  if (isNaN(updated)) { return false; }
  return nowMs - updated <= FENCE_BASELINE_FRESH_MS;
}

export interface RecFenceStepResult {
  state: RecLocationState;                 // 写回的新基线（调用方持久化）
  transition: RecFenceTransition | null;   // 仅基线新鲜且标签变化时非空
}

/**
 * 一次成功定位观测 → 新基线 + 可选迁移事件。
 * 首次/基线过旧/版本不认识 → 只重建基线不产迁移（防长期离线后误报到家联动）。
 */
export function recApplyFenceObservation(prev: RecLocationState | null, label: string,
  nowMs: number): RecFenceStepResult {
  let nowIso = new Date(nowMs).toISOString();
  let next: RecLocationState = {
    schemaVersion: REC_LOCATION_STATE_VERSION,
    lastLabel: label,
    updatedAt: nowIso
  };
  if (label.length === 0) {
    // 无标签观测（家坐标未配置等）：不产迁移；保留旧基线标签防止抖动
    if (prev !== null && recLocationStateUsable(prev, nowMs)) {
      return { state: { schemaVersion: REC_LOCATION_STATE_VERSION, lastLabel: prev.lastLabel, updatedAt: nowIso }, transition: null };
    }
    return { state: next, transition: null };
  }
  if (!recLocationStateUsable(prev, nowMs)) {
    return { state: next, transition: null }; // 只建基线
  }
  let previous: RecLocationState = prev as RecLocationState;
  if (previous.lastLabel === label) {
    return { state: next, transition: null };
  }
  return {
    state: next,
    transition: { fromLabel: previous.lastLabel, toLabel: label, at: nowIso }
  };
}

/**
 * 进程内标签缓存 + 失效代际（TripScenarioDesign §6）：
 * clearCache（关开关）bump generation；probe 写回前校验代际，防止在途 probe 回写旧值。
 */
export class RecLocationCache {
  private static generationValue: number = 0;
  private static labelValue: string = '';
  private static lastSuccessMs: number = 0;

  static generation(): number {
    return RecLocationCache.generationValue;
  }

  /** 关开关/清缓存：先 bump 代际再清（在途 probe 的写回全部作废）。 */
  static clear(): void {
    RecLocationCache.generationValue += 1;
    RecLocationCache.labelValue = '';
    RecLocationCache.lastSuccessMs = 0;
  }

  /** 成功观测写回（代际不符则丢弃，返回 false）。 */
  static commitIfCurrent(myGeneration: number, label: string, nowMs: number): boolean {
    if (myGeneration !== RecLocationCache.generationValue) { return false; }
    RecLocationCache.labelValue = label;
    RecLocationCache.lastSuccessMs = nowMs;
    return true;
  }

  /** 基线文件写回前的代际校验（写文件动作在调用方）。 */
  static isCurrent(myGeneration: number): boolean {
    return myGeneration === RecLocationCache.generationValue;
  }

  static cachedLabel(): string {
    return RecLocationCache.labelValue;
  }

  static lastSuccessProbeAt(): number {
    return RecLocationCache.lastSuccessMs;
  }
}
