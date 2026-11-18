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
