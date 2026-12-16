import { AppRequests } from './AppRequests';
import { JSON as ArkJSON } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';
import { ManagedCancellationToken, ManagedResource, ManagedResourceLease, ManagedResourceRegistry } from '../agent-core/runtime/OperationLifecycle';

const AMAP_PLACE_TEXT_URL = 'https://restapi.amap.com/v3/place/text';
const AMAP_PLACE_AROUND_URL = 'https://restapi.amap.com/v3/place/around';
const AMAP_WALKING_ROUTE_URL = 'https://restapi.amap.com/v3/direction/walking';
const AMAP_DRIVING_ROUTE_URL = 'https://restapi.amap.com/v3/direction/driving';
const AMAP_TRANSIT_ROUTE_URL = 'https://restapi.amap.com/v3/direction/transit/integrated';
const AMAP_DISTRICT_URL = 'https://restapi.amap.com/v3/config/district';
const AMAP_WEATHER_URL = 'https://restapi.amap.com/v3/weather/weatherInfo';
/** 公交规划只返回基础信息，不携带沿途站点，减少返回数据量。 */
const AMAP_ROUTE_EXTENSION_BASE: string = 'base';
/** 路线响应里没有可用的换乘方案。 */
const AMAP_NO_TRANSIT_MESSAGE: string = '高德未返回公交路线';
/** 行政区划查询不返回下级区划。 */
const AMAP_DISTRICT_SUBDISTRICT_NONE: string = '0';
/** 天气查询返回未来几天的预报，而不是实况。 */
const AMAP_WEATHER_EXTENSION_ALL: string = 'all';
/** 地点查询返回扩展信息：评分、人均消费或门票、开放时间。 */
const AMAP_EXTENSIONS_ALL: string = 'all';
/** 行政区划编码的位数。 */
const AMAP_ADCODE_LENGTH: number = 6;
const AMAP_ADCODE_PATTERN: RegExp = /^\d{6}$/;

type AmapJson = Record<string, Object | string | number | boolean | null>;

class AmapPoiHttpResource implements ManagedResource {
  private request: http.HttpRequest | null = null;
  attach(request: http.HttpRequest): void { this.request = request; }
  async close(): Promise<void> {
    if (this.request !== null && !AppRequests.destroyHttp(this.request)) throw new Error('POI request remains active');
  }
}

/** 地点的附加信息：类别、评分、人均消费或门票、开放时间；高德没有给出时为空。 */
export interface AmapPoiItem {
  id: string;
  cityCode: string;
  name: string;
  type: string;
  address: string;
  district: string;
  latitude: number;
  longitude: number;
  /** 高德评分，0 到 5；没有评分为 0。 */
  rating: number;
  /** 人均消费或门票的原文，例如“人均:58元”。 */
  cost: string;
  /** 开放时间的原文，例如“周一至周日 09:00-17:00”。 */
  openTime: string;
}

/** 路线估算：距离（米）与耗时（秒）；地图给出了票价或打车费用时附带费用（元）。 */
export interface AmapRouteEstimate {
  distanceMeters: number;
  durationSeconds: number;
  costCny?: number;
}

export interface AmapTransitOption extends AmapRouteEstimate {
  walkingMeters?: number;
  mode: string;
  instructions?: string[];
}

/** 某一天的天气预报。 */
export interface AmapForecast {
  date: string;
  dayWeather: string;
  nightWeather: string;
  dayTemp: string;
  nightTemp: string;
}

// 高德关键词搜索（搜索式地图选点）：返回 POI 名称、地址和高德坐标经纬度。
export class AmapPoiSearch {
  /** 指定城市时只在该城市范围内搜索，并返回地点编号与城市编码。 */
  static async search(keyword: string, apiKey: string, city: string = '',
    cancellation?: ManagedCancellationToken, resources?: ManagedResourceRegistry): Promise<AmapPoiItem[]> {
    let key = apiKey.trim();
    if (key.length === 0) {
      throw new Error('未配置高德 Web 服务 Key');
    }
    let trimmed = keyword.trim();
    if (trimmed.length === 0) {
      return [];
    }
    let scopedCity = city.trim();
    let url = AMAP_PLACE_TEXT_URL +
      '?keywords=' + encodeURIComponent(trimmed) +
      (scopedCity.length > 0 ? '&city=' + encodeURIComponent(scopedCity) + '&citylimit=true' : '') +
      '&offset=25' +
      '&page=1' +
      '&extensions=' + AMAP_EXTENSIONS_ALL +
      '&output=json' +
      '&key=' + encodeURIComponent(key);
    let payload = await AmapPoiSearch.requestJson(url, cancellation, resources);
    if (AmapPoiSearch.getString(payload, 'status') !== '1') {
      throw new Error('高德搜索失败：' + AmapPoiSearch.getString(payload, 'info'));
    }
    return AmapPoiSearch.poiItems(payload);
  }

  /**
   * 周边搜索：以某个坐标为中心，按类别找附近的地点，例如安排用餐时找附近的餐厅。
   * 起点为“纬度,经度”；半径单位为米。
   */
  static async searchNearby(latitude: number, longitude: number, types: string, radiusMeters: number, offset: number,
    apiKey: string, cancellation?: ManagedCancellationToken, resources?: ManagedResourceRegistry): Promise<AmapPoiItem[]> {
    let key = apiKey.trim();
    if (key.length === 0) {
      throw new Error('未配置高德 Web 服务 Key');
    }
    let url = AMAP_PLACE_AROUND_URL +
      '?location=' + encodeURIComponent(longitude.toFixed(6) + ',' + latitude.toFixed(6)) +
      '&radius=' + Math.round(radiusMeters).toString() +
      (types.trim().length > 0 ? '&types=' + encodeURIComponent(types.trim()) : '') +
      '&offset=' + Math.round(offset).toString() +
      '&page=1' +
      '&extensions=' + AMAP_EXTENSIONS_ALL +
      '&output=json' +
      '&key=' + encodeURIComponent(key);
    let payload = await AmapPoiSearch.requestJson(url, cancellation, resources);
    if (AmapPoiSearch.getString(payload, 'status') !== '1') {
      throw new Error('高德周边搜索失败：' + AmapPoiSearch.getString(payload, 'info'));
    }
    return AmapPoiSearch.poiItems(payload);
  }

  /** 把地点搜索的响应整理成地点列表；没有有效坐标的地点被忽略。 */
  private static poiItems(payload: AmapJson): AmapPoiItem[] {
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
        id: AmapPoiSearch.getString(poi, 'id'),
        cityCode: AmapPoiSearch.getString(poi, 'adcode'),
        name: AmapPoiSearch.getString(poi, 'name'),
        type: AmapPoiSearch.getString(poi, 'type'),
        address: typeof address === 'string' ? address : '',
        district: AmapPoiSearch.getString(poi, 'pname') + AmapPoiSearch.getString(poi, 'cityname') +
          AmapPoiSearch.getString(poi, 'adname'),
        latitude: latitude,
        longitude: longitude,
        rating: AmapPoiSearch.poiRating(poi),
        cost: AmapPoiSearch.poiText(poi, ['cost']),
        openTime: AmapPoiSearch.poiText(poi, ['opentime2', 'opentime', 'open_time'])
      });
    });
    return items;
  }

  /** 高德评分放在扩展信息里；没有评分或无法解析时记为 0。 */
  private static poiRating(poi: AmapJson): number {
    const rating = Number(AmapPoiSearch.poiText(poi, ['rating']));
    return Number.isFinite(rating) && rating > 0 ? rating : 0;
  }

  /** 依次从扩展信息和地点本身读取某个文字字段，取第一个非空值。 */
  private static poiText(poi: AmapJson, fields: string[]): string {
    const biz = poi['biz_ext'] as AmapJson | undefined;
    for (let i = 0; i < fields.length; i++) {
      const fromBiz = biz === undefined ? '' : AmapPoiSearch.getString(biz, fields[i]);
      if (fromBiz.length > 0) return fromBiz;
      const fromPoi = AmapPoiSearch.getString(poi, fields[i]);
      if (fromPoi.length > 0) return fromPoi;
    }
    return '';
  }

  /** 步行路线估算；起点与终点为“经度,纬度”。 */
  static async walkingEstimate(origin: string, destination: string, apiKey: string,
    cancellation?: ManagedCancellationToken, resources?: ManagedResourceRegistry): Promise<AmapRouteEstimate> {
    return AmapPoiSearch.routeEstimate(AMAP_WALKING_ROUTE_URL, origin, destination, apiKey, cancellation, resources);
  }

  /** 驾车路线估算；起点与终点为“经度,纬度”。附带地图给出的打车费用。 */
  static async drivingEstimate(origin: string, destination: string, apiKey: string,
    cancellation?: ManagedCancellationToken, resources?: ManagedResourceRegistry): Promise<AmapRouteEstimate> {
    return AmapPoiSearch.routeEstimate(AMAP_DRIVING_ROUTE_URL, origin, destination, apiKey, cancellation, resources);
  }

  /** 公交路线估算；城市名或行政区划编码必填，附带地图给出的票价。没有换乘方案时抛错，由调用方按粗估处理。 */
  static async transitEstimate(origin: string, destination: string, city: string, apiKey: string,
    cancellation?: ManagedCancellationToken, resources?: ManagedResourceRegistry): Promise<AmapRouteEstimate> {
    if (!apiKey.trim() || !origin || !destination || !city.trim()) throw new Error('缺少高德配置、城市或地点坐标');
    let result = await AmapPoiSearch.requestJson(AMAP_TRANSIT_ROUTE_URL + '?origin=' + encodeURIComponent(origin) +
      '&destination=' + encodeURIComponent(destination) + '&city=' + encodeURIComponent(city.trim()) +
      '&extensions=' + AMAP_ROUTE_EXTENSION_BASE + '&key=' + encodeURIComponent(apiKey.trim()), cancellation, resources);
    let route = result['route'] as AmapJson | undefined;
    let transits = route?.['transits'];
    if (AmapPoiSearch.getString(result, 'status') !== '1' || !Array.isArray(transits) || transits.length === 0) {
      throw new Error(AMAP_NO_TRANSIT_MESSAGE);
    }
    // 取地图排在第一位的换乘方案：耗时与票价直接取自方案，距离为步行距离加上各段乘车距离。
    let transit = transits[0] as AmapJson;
    let duration = Number(AmapPoiSearch.getString(transit, 'duration'));
    if (!Number.isFinite(duration)) throw new Error('高德公交路线缺少耗时');
    let estimate: AmapRouteEstimate = { distanceMeters: AmapPoiSearch.transitDistance(transit), durationSeconds: duration };
    let cost = Number(AmapPoiSearch.getString(transit, 'cost'));
    if (Number.isFinite(cost) && cost > 0) estimate.costCny = cost;
    return estimate;
  }

  /** 高德综合换乘可同时返回含地铁和全公交方案；补查纯公交时使用不坐地铁策略。 */
  static async transitOptions(origin: string, destination: string, city: string, apiKey: string,
    cancellation?: ManagedCancellationToken, strategy = 0): Promise<AmapTransitOption[]> {
    const url = AMAP_TRANSIT_ROUTE_URL + '?origin=' + encodeURIComponent(origin) + '&destination=' +
      encodeURIComponent(destination) + '&city=' + encodeURIComponent(city) + '&extensions=all' +
      '&strategy=' + strategy.toString() + '&key=' + encodeURIComponent(apiKey.trim());
    const result = await AmapPoiSearch.requestJson(url, cancellation, undefined);
    const route = result['route'] as AmapJson | undefined;
    const transits = route?.['transits'];
    if (!Array.isArray(transits) || AmapPoiSearch.getString(result, 'status') !== '1') return [];
    const options: AmapTransitOption[] = [];
    for (const transit of transits as AmapJson[]) {
      const duration = Number(AmapPoiSearch.getString(transit, 'duration'));
      const segments = transit['segments'];
      if (!Number.isFinite(duration) || duration <= 0 || !Array.isArray(segments)) continue;
      let mode = '';
      const instructions: string[] = [];
      for (const segment of segments as AmapJson[]) {
        const bus = segment['bus'] as AmapJson | undefined;
        const lines = bus?.['buslines'];
        if (!Array.isArray(lines) || lines.length === 0) continue;
        const line = lines[0] as AmapJson;
        const type = AmapPoiSearch.getString(line, 'type') + AmapPoiSearch.getString(line, 'name');
        if (/地铁|轨道交通/.test(type)) mode = 'metro';
        else if (!mode.length) mode = 'bus';
        const name = AmapPoiSearch.getString(line, 'name');
        const departure = line['departure_stop'] as AmapJson | undefined;
        const arrival = line['arrival_stop'] as AmapJson | undefined;
        const from = departure ? AmapPoiSearch.getString(departure, 'name') : '';
        const to = arrival ? AmapPoiSearch.getString(arrival, 'name') : '';
        if (name.length > 0) instructions.push(name + (from && to ? ' · ' + from + ' → ' + to : ''));
      }
      if (!mode.length || (strategy === 5 && mode !== 'bus')) continue;
      const option: AmapTransitOption = { mode: mode, distanceMeters: AmapPoiSearch.transitDistance(transit),
        durationSeconds: duration, instructions: instructions };
      const fare = AmapPoiSearch.getString(transit, 'cost');
      const walking = AmapPoiSearch.getString(transit, 'walking_distance');
      if (walking.length > 0 && Number.isFinite(Number(walking)) && Number(walking) >= 0) option.walkingMeters = Number(walking);
      if (fare.length > 0 && Number.isFinite(Number(fare))) option.costCny = Number(fare);
      options.push(option);
    }
    return options;
  }

  /** 某个城市未来几天的天气预报；城市可以是名称或行政区划编码，超出预报窗口的日期不会返回。 */
  static async forecast(city: string, apiKey: string, cancellation?: ManagedCancellationToken,
    resources?: ManagedResourceRegistry): Promise<AmapForecast[]> {
    let key = apiKey.trim();
    let cityName = city.trim();
    if (key.length === 0 || cityName.length === 0) throw new Error('缺少高德配置或城市');
    let adcode = await AmapPoiSearch.adcodeOf(cityName, key, cancellation, resources);
    let result = await AmapPoiSearch.requestJson(AMAP_WEATHER_URL + '?city=' + encodeURIComponent(adcode) +
      '&extensions=' + AMAP_WEATHER_EXTENSION_ALL + '&key=' + encodeURIComponent(key), cancellation, resources);
    let forecasts = result['forecasts'];
    if (AmapPoiSearch.getString(result, 'status') !== '1' || !Array.isArray(forecasts) || forecasts.length === 0) return [];
    let casts = (forecasts[0] as AmapJson)['casts'];
    if (!Array.isArray(casts)) return [];
    let items: AmapForecast[] = [];
    (casts as AmapJson[]).forEach((cast: AmapJson): void => {
      items.push({ date: AmapPoiSearch.getString(cast, 'date'), dayWeather: AmapPoiSearch.getString(cast, 'dayweather'),
        nightWeather: AmapPoiSearch.getString(cast, 'nightweather'), dayTemp: AmapPoiSearch.getString(cast, 'daytemp'),
        nightTemp: AmapPoiSearch.getString(cast, 'nighttemp') });
    });
    return items;
  }

  /** 城市名称换成行政区划编码；已经是编码时原样返回。 */
  private static async adcodeOf(city: string, apiKey: string, cancellation?: ManagedCancellationToken,
    resources?: ManagedResourceRegistry): Promise<string> {
    if (city.length === AMAP_ADCODE_LENGTH && AMAP_ADCODE_PATTERN.test(city)) return city;
    let result = await AmapPoiSearch.requestJson(AMAP_DISTRICT_URL + '?keywords=' + encodeURIComponent(city) +
      '&subdistrict=' + AMAP_DISTRICT_SUBDISTRICT_NONE + '&key=' + encodeURIComponent(apiKey), cancellation, resources);
    let districts = result['districts'];
    if (!Array.isArray(districts) || districts.length === 0) return '';
    let matched = (districts as AmapJson[]).find((item: AmapJson): boolean => {
      let name = AmapPoiSearch.getString(item, 'name');
      return name === city || name === city + '市';
    });
    let adcode = matched === undefined ? '' : AmapPoiSearch.getString(matched, 'adcode');
    if (!AMAP_ADCODE_PATTERN.test(adcode)) throw new Error('没有找到城市「' + city + '」的行政区划');
    return adcode;
  }

  private static async routeEstimate(baseUrl: string, origin: string, destination: string, apiKey: string,
    cancellation?: ManagedCancellationToken, resources?: ManagedResourceRegistry): Promise<AmapRouteEstimate> {
    if (!apiKey.trim() || !origin || !destination) throw new Error('缺少高德配置或地点坐标');
    let result = await AmapPoiSearch.requestJson(baseUrl + '?origin=' + encodeURIComponent(origin) + '&destination=' +
      encodeURIComponent(destination) + '&key=' + encodeURIComponent(apiKey.trim()), cancellation, resources);
    let route = result['route'] as AmapJson | undefined;
    let paths = route?.['paths'];
    if (AmapPoiSearch.getString(result, 'status') !== '1' || !Array.isArray(paths) || paths.length === 0) {
      throw new Error('高德未返回路线');
    }
    let path = paths[0] as AmapJson;
    let distance = Number(AmapPoiSearch.getString(path, 'distance'));
    let duration = Number(AmapPoiSearch.getString(path, 'duration'));
    if (!Number.isFinite(distance) || !Number.isFinite(duration)) throw new Error('高德路线缺少距离或耗时');
    let estimate: AmapRouteEstimate = { distanceMeters: distance, durationSeconds: duration };
    let taxiCost = Number(AmapPoiSearch.getString(route as AmapJson, 'taxi_cost'));
    if (Number.isFinite(taxiCost) && taxiCost > 0) estimate.costCny = taxiCost;
    return estimate;
  }

  /** 公交换乘方案的全程距离：步行距离加上每一段乘车距离。 */
  private static transitDistance(transit: AmapJson): number {
    let total = Number(AmapPoiSearch.getString(transit, 'walking_distance'));
    let segments = transit['segments'];
    if (!Array.isArray(segments)) return Number.isFinite(total) ? total : 0;
    (segments as AmapJson[]).forEach((segment: AmapJson): void => {
      let bus = segment['bus'] as AmapJson | undefined;
      let buslines = bus?.['buslines'];
      if (!Array.isArray(buslines) || buslines.length === 0) return;
      let distance = Number(AmapPoiSearch.getString(buslines[0] as AmapJson, 'distance'));
      if (Number.isFinite(distance)) total += distance;
    });
    return total;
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
