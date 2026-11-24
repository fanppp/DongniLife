import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { geoLocationManager } from '@kit.LocationKit';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { dataManagerInfo, dataManagerWarn } from '../datamanager/DataManagerLog';
import { UserProfileStore, UserProfileValue, userProfileValueHasCoordinate } from './UserProfileStore';
import { GalleryReverseGeocoder } from './gallery/GalleryReverseGeocoder';
import { ManagedCancellationToken, ManagedResource, ManagedResourceLease, ManagedResourceRegistry } from '../agent-core/runtime/OperationLifecycle';
import {
  RecFenceTransition,
  RecGeoPoint,
  RecLocationCache,
  RecLocationState,
  recApplyFenceObservation,
  recFenceLabel,
  REC_LOC_HOME,
  REC_LOC_WORK
} from '../recommend/LocationLabel';
import { RecSignal } from '../recommend/RecTypes';

// P3 定位探测服务（TripScenarioDesign §6）：把「当前在哪」变成「语义标签 + 围栏迁移事件」。
// 推荐管线专属（放 utils 但只被 Index 推荐链路调用）；坐标只在 probe 内部使用，
// 对外产物只有语义标签与 canonical 城市名，坐标绝不进 trigger/payload/池/审计。
// 失败安全：任何一步异常 → ok:false，绝不 throw 到调用方。

const MODULE = 'RecLocationService';
const PROBE_THROTTLE_MS: number = 10 * 60 * 1000; // 10 分钟（仅计成功定位）
const LOCATE_TIMEOUT_MS: number = 8000;
const STATE_FILE = 'recommend/location-state.json';
const APPROX_PERMISSION: Permissions = 'ohos.permission.APPROXIMATELY_LOCATION';

class RecLocationProviderResource implements ManagedResource {
  private pending: boolean = true;
  settled(): void { this.pending = false; }
  async close(): Promise<void> {
    if (this.pending) throw new Error('location provider remains active');
  }
}

async function recTrackProvider<T>(start: () => Promise<T>, resources?: ManagedResourceRegistry): Promise<T> {
  if (resources === undefined) return await start();
  let resource = new RecLocationProviderResource();
  let lease: ManagedResourceLease = resources.register('provider', resource);
  try {
    return await start();
  } finally {
    resource.settled();
    resources.confirmClosed(lease);
  }
}

export interface RecProbeResult {
  ok: boolean;          // 定位是否成功
  throttled: boolean;   // 本次被节流跳过（消费方区分「失败」与「没探测」）
  label: string;        // recFenceLabel 产物（失败时 = 缓存标签）
  transition: RecFenceTransition | null;
  city: string;         // canonical 前的原始城市名（''=未反查/失败；归一化在调用方）
  point: RecGeoPoint | null;       // WGS84 原始坐标，仅本次调用内使用；绝不持久化/入池
  amapPoint: RecGeoPoint | null;   // 高德坐标（regeocode 副产物），searchAround 用
}

export interface RecProbeOptions {
  context: common.UIAbilityContext;
  filesDir: string;
  amapKey: string;
  hasActiveTripSignal: boolean; // 有未过期且未到达的 trip 信号才做城市反查（省配额）
  nowMs: number;
  canContinue?: () => boolean;
  cancellation?: ManagedCancellationToken;
  resources?: ManagedResourceRegistry;
}

export class RecLocationService {
  private static storage: DataManagerStorage = new DataManagerStorage();

  /** deps.locationLabel 的同步消费入口；开关关闭后为 ''。 */
  static cachedLabel(): string {
    return RecLocationCache.cachedLabel();
  }

  /** 设置页关开关：bump 代际 + 清缓存 + 删基线文件（§8）。 */
  static clearCache(filesDir: string): void {
    RecLocationCache.clear();
    try {
      let path = RecLocationService.storage.join(filesDir, STATE_FILE);
      RecLocationService.storage.removeFile(path);
    } catch (e) {
      dataManagerWarn(MODULE + ' clear state file failed: ' + (e as Error).message);
    }
  }

  /** 「位置服务」开关状态（preferences 语义：文件不存在 = 默认关）。 */
  static isEnabled(filesDir: string): boolean {
    try {
      let path = RecLocationService.storage.join(filesDir, 'recommend', 'location-settings.json');
      let doc = RecLocationService.storage.readJson<LocationSettingsDoc | null>(path, null);
      return doc !== null && doc.enabled === true;
    } catch (e) {
      return false;
    }
  }

  static setEnabled(filesDir: string, enabled: boolean): void {
    let path = RecLocationService.storage.join(filesDir, 'recommend', 'location-settings.json');
    let doc: LocationSettingsDoc = { enabled: enabled };
    RecLocationService.storage.writeJsonAtomic(path, doc as Object);
  }

  static async probe(opts: RecProbeOptions): Promise<RecProbeResult> {
    let myGeneration = RecLocationCache.generation();
    try {
      if (opts.canContinue !== undefined && !opts.canContinue()) return RecLocationService.failed();
      // 1. 节流：距上次成功定位 <10 分钟 → 用缓存
      if (opts.nowMs - RecLocationCache.lastSuccessProbeAt() < PROBE_THROTTLE_MS &&
        RecLocationCache.lastSuccessProbeAt() > 0) {
        return {
          ok: true, throttled: true, label: RecLocationCache.cachedLabel(),
          transition: null, city: '', point: null, amapPoint: null
        };
      }
      // 2. 开关 + 系统定位服务
      if (!RecLocationService.isEnabled(opts.filesDir)) {
        return RecLocationService.failed();
      }
      let locationOn = false;
      try {
        locationOn = geoLocationManager.isLocationEnabled();
      } catch (e) {
        locationOn = false;
      }
      if (!locationOn) {
        return RecLocationService.failed();
      }
      // 3. 权限（probe 不弹窗；弹窗只发生在设置页开开关时）
      let granted = false;
      try {
        granted = await recTrackProvider<number>((): Promise<number> => abilityAccessCtrl.createAtManager().checkAccessToken(
          opts.context.applicationInfo.accessTokenId, APPROX_PERMISSION), opts.resources) ===
          abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
      } catch (e) {
        granted = false;
      }
      if (opts.canContinue !== undefined && !opts.canContinue()) return RecLocationService.failed();
      if (!granted) {
        return RecLocationService.failed();
      }
      // 4. 单次定位
      let request: geoLocationManager.CurrentLocationRequest = {
        priority: geoLocationManager.LocationRequestPriority.FIRST_FIX,
        scenario: geoLocationManager.LocationRequestScenario.UNSET,
        timeoutMs: LOCATE_TIMEOUT_MS,
        maxAccuracy: 0
      };
      let location = await recTrackProvider<geoLocationManager.Location>(
        (): Promise<geoLocationManager.Location> => geoLocationManager.getCurrentLocation(request), opts.resources);
      if (opts.canContinue !== undefined && !opts.canContinue()) return RecLocationService.failed();
      let point: RecGeoPoint = { latitude: location.latitude, longitude: location.longitude };
      // 5. 家/公司坐标 → 围栏标签（recFenceLabel 首次接活）
      let profile = UserProfileStore.load(opts.context);
      let home = RecLocationService.placePoint(profile['homePlace']);
      let work = RecLocationService.placePoint(profile['workPlace']);
      let label = recFenceLabel(point, home, work);
      // 6. 迁移检测（持久化基线）
      let statePath = RecLocationService.storage.join(opts.filesDir, STATE_FILE);
      let prev = RecLocationService.storage.readJson<RecLocationState | null>(statePath, null);
      let step = recApplyFenceObservation(prev, label, opts.nowMs);
      if (RecLocationCache.isCurrent(myGeneration)) {
        RecLocationService.storage.writeJsonAtomic(statePath, step.state as Object);
      }
      // 7. 写回缓存（代际校验）
      RecLocationCache.commitIfCurrent(myGeneration, label, opts.nowMs);
      if (!RecLocationCache.isCurrent(myGeneration)) {
        // 在途被 clearCache：丢弃本次全部产物（基线已按代际拦截或未写）
        return RecLocationService.failed();
      }
      // 8. 条件城市反查：有活跃 trip 信号 且 不在家/公司
      let city = '';
      let amapPoint: RecGeoPoint | null = null;
      if (opts.hasActiveTripSignal && label !== REC_LOC_HOME && label !== REC_LOC_WORK &&
        opts.amapKey.length > 0) {
        try {
          let record = await new GalleryReverseGeocoder(opts.cancellation, opts.resources)
            .reverse(point.latitude, point.longitude, opts.amapKey);
          if (!RecLocationCache.isCurrent(myGeneration) ||
            (opts.canContinue !== undefined && !opts.canContinue())) return RecLocationService.failed();
          city = record.city.length > 0 ? record.city : record.province; // 直辖市 city 为空回退 province
          amapPoint = { latitude: record.amapLatitude, longitude: record.amapLongitude };
        } catch (e) {
          if (opts.cancellation !== undefined && opts.cancellation.cancelled) return RecLocationService.failed();
          dataManagerWarn(MODULE + ' regeocode failed: ' + (e as Error).message);
          city = '';
        }
      }
      if (!RecLocationCache.isCurrent(myGeneration) ||
        (opts.canContinue !== undefined && !opts.canContinue())) return RecLocationService.failed();
      dataManagerInfo(MODULE + ' probe ok label=' + (label.length > 0 ? label : '(none)') +
        ' transition=' + (step.transition !== null) + ' city=' + (city.length > 0 ? 'yes' : 'no'));
      return {
        ok: true, throttled: false, label: label,
        transition: step.transition, city: city, point: point, amapPoint: amapPoint
      };
    } catch (e) {
      dataManagerWarn(MODULE + ' probe failed: ' + (e as Error).message);
      return RecLocationService.failed();
    }
  }

  /** 有未过期且 arrived!=true 的 trip 信号（城市反查的前置条件；过期项由 load 惰性清理）。 */
  static hasActiveTripSignal(signals: RecSignal[]): boolean {
    for (let i = 0; i < signals.length; i++) {
      let s = signals[i];
      if (s.kind === 'trip' && s.arrived !== true) { return true; }
    }
    return false;
  }

  private static placePoint(value: UserProfileValue | undefined): RecGeoPoint | null {
    if (value === undefined || !userProfileValueHasCoordinate(value)) { return null; }
    return { latitude: value.latitude, longitude: value.longitude };
  }

  private static failed(): RecProbeResult {
    return {
      ok: false, throttled: false, label: RecLocationCache.cachedLabel(),
      transition: null, city: '', point: null, amapPoint: null
    };
  }
}

interface LocationSettingsDoc {
  enabled: boolean;
}
