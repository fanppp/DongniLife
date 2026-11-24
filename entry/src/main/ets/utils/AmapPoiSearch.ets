import { AppRequests } from './AppRequests';
import { JSON as ArkJSON } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';
import { ManagedCancellationToken, ManagedResource, ManagedResourceLease, ManagedResourceRegistry } from '../agent-core/runtime/OperationLifecycle';

const AMAP_PLACE_TEXT_URL = 'https://restapi.amap.com/v3/place/text';
const AMAP_PLACE_AROUND_URL = 'https://restapi.amap.com/v3/place/around';

type AmapJson = Record<string, Object | string | number | boolean | null>;

class AmapPoiHttpResource implements ManagedResource {
  private request: http.HttpRequest | null = null;
  attach(request: http.HttpRequest): void { this.request = request; }
  async close(): Promise<void> {
    if (this.request !== null && !AppRequests.destroyHttp(this.request)) throw new Error('POI request remains active');
  }
}

export interface AmapPoiItem {
  name: string;
  address: string;
  district: string;
  latitude: number;
  longitude: number;
}

// 高德关键词搜索（搜索式地图选点）：返回 POI 名称、地址和高德坐标经纬度。
export class AmapPoiSearch {
  static async search(keyword: string, apiKey: string): Promise<AmapPoiItem[]> {
    let key = apiKey.trim();
    if (key.length === 0) {
      throw new Error('未配置高德 Web 服务 Key');
    }
    let trimmed = keyword.trim();
    if (trimmed.length === 0) {
      return [];
    }
    let url = AMAP_PLACE_TEXT_URL +
      '?keywords=' + encodeURIComponent(trimmed) +
      '&offset=15' +
      '&page=1' +
      '&extensions=base' +
      '&output=json' +
      '&key=' + encodeURIComponent(key);
    let payload = await AmapPoiSearch.requestJson(url);
    if (AmapPoiSearch.getString(payload, 'status') !== '1') {
      throw new Error('高德搜索失败：' + AmapPoiSearch.getString(payload, 'info'));
    }
    let pois = payload['pois'];
    if (!Array.isArray(pois)) {
      return [];
    }
    let items: AmapPoiItem[] = [];
    (pois as AmapJson[]).forEach((poi: AmapJson) => {
      let location = AmapPoiSearch.getString(poi, 'location');
      let parts = location.split(',');
      if (parts.length < 2) { return; }
      let longitude = Number(parts[0]);
      let latitude = Number(parts[1]);
      if (isNaN(latitude) || isNaN(longitude)) { return; }
      let address = AmapPoiSearch.getString(poi, 'address');
      items.push({
        name: AmapPoiSearch.getString(poi, 'name'),
        address: typeof address === 'string' ? address : '',
        district: AmapPoiSearch.getString(poi, 'pname') + AmapPoiSearch.getString(poi, 'cityname') +
          AmapPoiSearch.getString(poi, 'adname'),
        latitude: latitude,
        longitude: longitude
      });
    });
    return items;
  }

  /**
   * P3 周边搜索（place/around，TripScenarioDesign §7.4 在途推荐）：
   * 给定高德坐标（regeocode 副产物），返回半径内 top N 的 POI 名称列表。
   * 失败/为空返回 []（调用方宁缺毋滥，不出空尾巴文案）。
   */
  static async searchAroundNames(latitude: number, longitude: number, radiusMeters: number,
    limit: number, apiKey: string, cancellation?: ManagedCancellationToken,
    resources?: ManagedResourceRegistry): Promise<string[]> {
    let key = apiKey.trim();
    if (key.length === 0) { return []; }
    let url = AMAP_PLACE_AROUND_URL +
      '?location=' + encodeURIComponent(longitude.toFixed(6) + ',' + latitude.toFixed(6)) +
      '&radius=' + Math.max(100, Math.min(50000, Math.round(radiusMeters))).toString() +
      '&offset=' + Math.max(1, Math.min(25, Math.round(limit))).toString() +
      '&page=1' +
      '&extensions=base' +
      '&output=json' +
      '&key=' + encodeURIComponent(key);
    let payload = await AmapPoiSearch.requestJson(url, cancellation, resources);
    if (AmapPoiSearch.getString(payload, 'status') !== '1') {
      throw new Error('高德周边搜索失败：' + AmapPoiSearch.getString(payload, 'info'));
    }
    let pois = payload['pois'];
    if (!Array.isArray(pois)) { return []; }
    let names: string[] = [];
    (pois as AmapJson[]).forEach((poi: AmapJson) => {
      let name = AmapPoiSearch.getString(poi, 'name');
      if (name.length > 0 && names.length < limit) { names.push(name); }
    });
    return names;
  }

  private static async requestJson(url: string, cancellation?: ManagedCancellationToken,
    resources?: ManagedResourceRegistry): Promise<AmapJson> {
    if (cancellation !== undefined && cancellation.cancelled) throw new Error('请求已取消');
    let resource = new AmapPoiHttpResource();
    let lease: ManagedResourceLease | undefined = undefined;
    let httpReq: http.HttpRequest | null = null;
    let unsubscribe: () => void = (): void => {};
    try {
      if (resources !== undefined) lease = resources.register('network', resource);
      httpReq = AppRequests.createHttp();
      resource.attach(httpReq);
      if (resources !== undefined && lease !== undefined) {
        let registered = lease;
        AppRequests.onHttpDestroyed(httpReq, (): void => { resources.confirmClosed(registered); });
      }
      let pending = AppRequests.requestCancellable(httpReq, url, {
        method: http.RequestMethod.GET,
        connectTimeout: 10000,
        readTimeout: 20000,
        expectDataType: http.HttpDataType.STRING
      });
      let activeRequest = httpReq;
      if (cancellation !== undefined) unsubscribe = cancellation.subscribe((): void => AppRequests.cancelHttp(activeRequest));
      let response = await pending;
      if (cancellation !== undefined && cancellation.cancelled) throw new Error('请求已取消');
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new Error('HTTP ' + response.responseCode.toString());
      }
      return ArkJSON.parse(String(response.result)) as AmapJson;
    } finally {
      unsubscribe();
      if ((httpReq === null || AppRequests.destroyHttp(httpReq)) && resources !== undefined && lease !== undefined) {
        resources.unregister(lease);
      }
    }
  }

  private static getString(map: AmapJson, key: string): string {
    let value = map[key];
    if (typeof value === 'string') {
      return value;
    }
    if (typeof value === 'number' || typeof value === 'boolean') {
      return String(value);
    }
    return '';
  }
}
