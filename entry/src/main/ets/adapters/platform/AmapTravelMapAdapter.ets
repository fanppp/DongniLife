import { AmapForecast, AmapPoiItem, AmapPoiSearch, AmapRouteEstimate } from '../../utils/AmapPoiSearch';
import type { TravelCancellationScope } from '../agent/TravelCancellationScope';
import type { ManagedCancellationToken } from '../../agent-core/runtime/OperationLifecycle';
import type { TravelMapPort, TravelWeatherDay } from '../../domain/travel/TravelPlanningPipeline';
import type { TravelPlace, TravelRouteEstimate } from '../../domain/travel/TripScheduler';
import type { TripRouteOption } from '../../domain/travel/TripPlan';
import type { AmapTransitOption } from '../../utils/AmapPoiSearch';
import { matchesTravelDistrict, parseCostCny } from '../../domain/travel/TravelPlaceFacts';

// 高德地图与路线适配器（设计 §5）：地点、天气与路线都来自地图服务，攻略推荐和用户兴趣只作为查询线索。
// 请求跟随当前规划任务的取消信号；单条路线查询失败时由规划管线按保守时间粗估。

/** 每次地点查询最多保留的候选数，供规划管线按用途筛选。 */
const MAX_SEARCH_RESULTS: number = 10;
/** 周边餐厅搜索使用的类别：高德的“餐饮服务”。 */
const AMAP_RESTAURANT_TYPES: string = '餐饮服务';
/** 每次周边搜索最多取回的餐厅数，评分高的在前面。 */
const NEARBY_RESULT_COUNT: number = 20;
/** 坐标序列化时保留的小数位。 */
const COORDINATE_DIGITS: number = 6;
/** 没有地点编号时用城市和名称拼出稳定标识。 */
const PLACE_KEY_PREFIX: string = 'poi:';
const PLACE_KEY_FALLBACK_PREFIX: string = 'name:';
/** 高德路线接口名称。 */
const SECONDS_PER_MINUTE: number = 60;
/** 路线至少按 1 分钟计，避免两个相邻地点之间显示 0 分钟。 */
const MINIMUM_ROUTE_MINUTES: number = 1;

export class AmapTravelMapAdapter implements TravelMapPort {
  private readonly amapKey: () => string;
  private readonly cancellation: TravelCancellationScope;

  constructor(amapKey: () => string, cancellation: TravelCancellationScope) {
    this.amapKey = amapKey;
    this.cancellation = cancellation;
  }

  /**
   * 返回地图给出的相关度顺序和地点类别。名称是否贴合查询词、地点是否适合游客前往，
   * 由规划管线按用途判断：核实具体地点时要求名称吻合，按主题找地点时按类别筛选。
   */
  async searchPlaces(city: string, keyword: string): Promise<TravelPlace[]> {
    const token = this.cancellation.current() ?? undefined;
    const items = await AmapPoiSearch.search(keyword, this.amapKey(), city, token);
    const places: TravelPlace[] = [];
    for (let i = 0; i < items.length && places.length < MAX_SEARCH_RESULTS; i++) {
      const item = items[i];
      if (!matchesTravelDistrict(city, item.district)) continue;
      if (!Number.isFinite(item.latitude) || !Number.isFinite(item.longitude)) continue;
      const poiId = item.id.trim().length > 0 ? item.id : PLACE_KEY_FALLBACK_PREFIX + city + ':' + item.name;
      const place: TravelPlace = { key: PLACE_KEY_PREFIX + poiId, name: item.name, city: city, poiId: poiId,
        address: AmapTravelMapAdapter.addressOf(item), latitude: item.latitude, longitude: item.longitude,
        priority: 'optional', topic: '', dwellMinutes: 0, basis: '' };
      if (item.type.length > 0) place.category = item.type;
      if (item.rating > 0) place.rating = item.rating;
      const costCny = parseCostCny(item.cost);
      if (costCny !== undefined) place.costCny = costCny;
      if (item.openTime.length > 0) place.openTimeText = item.openTime;
      if (/需(?:提前)?预约|预约入园|预约入馆/.test(item.openTime)) place.bookingState = 'required';
      places.push(place);
    }
    return places;
  }

  /** 以用餐前所在的地点为中心找附近的餐厅（参考 FloatTrip：按餐饮类别做周边搜索）。 */
  async searchRestaurants(latitude: number, longitude: number, radiusMeters: number): Promise<TravelPlace[]> {
    const items = await AmapPoiSearch.searchNearby(latitude, longitude, AMAP_RESTAURANT_TYPES, radiusMeters, NEARBY_RESULT_COUNT,
      this.amapKey(), this.cancellation.current() ?? undefined);
    const places: TravelPlace[] = [];
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      if (item.name.trim().length === 0) continue;
      const poiId = item.id.trim().length > 0 ? item.id : PLACE_KEY_FALLBACK_PREFIX + item.name + ':' + i.toString();
      const place: TravelPlace = { key: PLACE_KEY_PREFIX + poiId, name: item.name, city: item.district, poiId: poiId,
        address: AmapTravelMapAdapter.addressOf(item), latitude: item.latitude, longitude: item.longitude,
        priority: 'optional', topic: '', dwellMinutes: 0, basis: '' };
      if (item.type.length > 0) place.category = item.type;
      if (item.rating > 0) place.rating = item.rating;
      const costCny = parseCostCny(item.cost);
      if (costCny !== undefined) place.costCny = costCny;
      if (item.openTime.length > 0) place.openTimeText = item.openTime;
      places.push(place);
    }
    return places;
  }

  async forecast(city: string): Promise<TravelWeatherDay[]> {
    const forecast = await AmapPoiSearch.forecast(city, this.amapKey(), this.cancellation.current() ?? undefined);
    const days: TravelWeatherDay[] = [];
    forecast.forEach((cast: AmapForecast): void => {
      const day: TravelWeatherDay = { date: cast.date, city: city, text: AmapTravelMapAdapter.forecastText(cast),
        dayWeather: cast.dayWeather, nightWeather: cast.nightWeather };
      const dayTemp = Number(cast.dayTemp);
      const nightTemp = Number(cast.nightTemp);
      if (cast.dayTemp.trim().length > 0 && Number.isFinite(dayTemp)) day.dayTemp = dayTemp;
      if (cast.nightTemp.trim().length > 0 && Number.isFinite(nightTemp)) day.nightTemp = nightTemp;
      days.push(day);
    });
    return days;
  }

  async route(from: TravelPlace, to: TravelPlace, mode: string): Promise<TravelRouteEstimate | null> {
    const token = this.cancellation.current() ?? undefined;
    const origin = AmapTravelMapAdapter.coordinate(from);
    const destination = AmapTravelMapAdapter.coordinate(to);
    if (mode === 'mixed' || mode === 'public') return this.compareRoutes(origin, destination, from.city, mode, token);
    try {
      const estimate = mode === 'taxi' || mode === 'drive' ?
        await AmapPoiSearch.drivingEstimate(origin, destination, this.amapKey(), token) :
        await AmapPoiSearch.walkingEstimate(origin, destination, this.amapKey(), token);
      const route = AmapTravelMapAdapter.toRoute(estimate);
      route.mode = mode;
      if (mode === 'walk') route.costCny = 0;
      if (mode === 'drive') route.costCny = undefined;
      return route;
    } catch (error) {
      // 查不到路线不是规划失败：返回 null，由规划管线按直线距离保守粗估并在攻略里标记。
      return null;
    }
  }

  private async compareRoutes(origin: string, destination: string, city: string, mode: string,
    token: ManagedCancellationToken | undefined): Promise<TravelRouteEstimate | null> {
    const key = this.amapKey();
    const walking = AmapPoiSearch.walkingEstimate(origin, destination, key, token ?? undefined).catch((): null => null);
    const driving = AmapPoiSearch.drivingEstimate(origin, destination, key, token ?? undefined).catch((): null => null);
    const first = await AmapPoiSearch.transitOptions(origin, destination, city, key, token ?? undefined)
      .catch((): AmapTransitOption[] => []);
    const missingStrategies: number[] = [];
    if (!first.some((option: AmapTransitOption): boolean => option.mode === 'bus')) missingStrategies.push(5);
    if (!first.some((option: AmapTransitOption): boolean => option.mode === 'metro')) missingStrategies.push(8);
    const additional = await Promise.all(missingStrategies.map((strategy: number): Promise<AmapTransitOption[]> =>
      AmapPoiSearch.transitOptions(origin, destination, city, key, token ?? undefined, strategy)
        .catch((): AmapTransitOption[] => [])));
    const candidates = first.slice();
    for (const options of additional) candidates.push(...options);
    const walk = await walking;
    const drive = await driving;
    if (walk !== null) candidates.push({ durationSeconds: walk.durationSeconds, distanceMeters: walk.distanceMeters,
      mode: 'walk', costCny: 0 });
    if (drive !== null) candidates.push({ durationSeconds: drive.durationSeconds, distanceMeters: drive.distanceMeters,
      mode: 'taxi', costCny: drive.costCny });
    candidates.sort((a: AmapTransitOption, b: AmapTransitOption): number =>
      AmapTravelMapAdapter.routeScore(a) - AmapTravelMapAdapter.routeScore(b));
    const used = new Set<string>();
    const ranked = candidates.filter((option: AmapTransitOption): boolean => {
      if (used.has(option.mode)) return false;
      used.add(option.mode);
      return true;
    });
    const best = mode === 'public' ? ranked.find((option: AmapTransitOption): boolean =>
      option.mode === 'bus' || option.mode === 'metro') : ranked[0];
    if (best === undefined) return null;
    const route = AmapTravelMapAdapter.toRoute(best);
    route.mode = best.mode;
    route.walkingMeters = best.walkingMeters;
    route.options = [best].concat(ranked.filter((option: AmapTransitOption): boolean => option !== best))
      .map((option: AmapTransitOption): TripRouteOption => ({ mode: option.mode,
        minutes: Math.ceil(option.durationSeconds / SECONDS_PER_MINUTE), costCny: option.costCny,
        instructions: option.instructions }));
    return route;
  }

  private static routeScore(option: AmapTransitOption): number {
    // 每元按半分钟折算，缺失的车费按未知处理。
    const waitingMinutes = option.mode === 'walk' ? 0 : 5;
    const transfers = Math.max(0, (option.instructions?.length ?? 0) - 1);
    const unknownFarePenalty = option.mode === 'taxi' ? 30 : 5;
    return option.durationSeconds + (waitingMinutes + 5 * transfers) * SECONDS_PER_MINUTE +
      (option.costCny ?? unknownFarePenalty) * 30;
  }

  /** 地图结果换成规划使用的路线估算：耗时折算成分钟，票价或打车费用作为已知费用。 */
  private static toRoute(estimate: AmapRouteEstimate): TravelRouteEstimate {
    const route: TravelRouteEstimate = { minutes: Math.max(MINIMUM_ROUTE_MINUTES,
      Math.ceil(estimate.durationSeconds / SECONDS_PER_MINUTE)), meters: estimate.distanceMeters, exact: true };
    if (estimate.costCny !== undefined) route.costCny = estimate.costCny;
    return route;
  }

  private static coordinate(place: TravelPlace): string {
    return place.longitude.toFixed(COORDINATE_DIGITS) + ',' + place.latitude.toFixed(COORDINATE_DIGITS);
  }

  private static addressOf(item: AmapPoiItem): string {
    return item.address.length > 0 ? item.address : item.district;
  }

  private static forecastText(cast: AmapForecast): string {
    const weather = cast.dayWeather && cast.nightWeather && cast.dayWeather !== cast.nightWeather ?
      cast.dayWeather + '转' + cast.nightWeather : cast.dayWeather || cast.nightWeather;
    const high = cast.dayTemp.trim();
    const low = cast.nightTemp.trim();
    const temperature = high && low ? low + '~' + high + '℃' : high ? '白天 ' + high + '℃' : low ? '夜间 ' + low + '℃' : '';
    return (weather + ' ' + temperature).trim() || '暂无当日预报';
  }
}
