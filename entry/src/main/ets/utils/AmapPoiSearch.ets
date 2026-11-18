import { AppRequests } from './AppRequests';
import { JSON as ArkJSON } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';

const AMAP_PLACE_TEXT_URL = 'https://restapi.amap.com/v3/place/text';

type AmapJson = Record<string, Object | string | number | boolean | null>;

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

  private static async requestJson(url: string): Promise<AmapJson> {
    let httpReq = AppRequests.createHttp();
    try {
      let response = await httpReq.request(url, {
        method: http.RequestMethod.GET,
        connectTimeout: 10000,
        readTimeout: 20000,
        expectDataType: http.HttpDataType.STRING
      });
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new Error('HTTP ' + response.responseCode.toString());
      }
      return ArkJSON.parse(String(response.result)) as AmapJson;
    } finally {
      AppRequests.destroyHttp(httpReq);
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
