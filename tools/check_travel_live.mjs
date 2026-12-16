// Opt-in smoke test. Only public destinations, no account or user itinerary.
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
import {setTimeout as wait} from 'node:timers/promises';
import {travelMinutes} from '../entry/src/main/ets/domain/travel/TripScheduler.ts';

const read = path => readFile(new URL('../entry/src/main/ets/utils/' + path, import.meta.url), 'utf8');
const defaults = await read('gallery/GallerySettingsDefaults.ets');
const key = defaults.match(/^export const DEFAULT_GALLERY_AMAP_WEB_KEY: string = '([^']+)'/m)?.[1];
if (!key) throw Error('Map service unavailable');
const source = (await read('AmapPoiSearch.ets')).replace(/import\s*\{[^}]*\}\s*from\s*['"][^'"]+['"];\s*/g, '');
const mock = 'const AppRequests=globalThis.travelRequests,http={RequestMethod:{GET:"GET"},HttpDataType:{STRING:1}},ArkJSON=JSON;\n';
globalThis.travelRequests = {
  createHttp: () => ({}), destroyHttp: () => true,
  async requestCancellable(_, url) {
    if (new URL(url).origin !== 'https://restapi.amap.com') throw Error('Unexpected service');
    await wait(350);
    const response = await fetch(url, {signal: AbortSignal.timeout(8000), redirect:'error'});
    const result = await response.text();
    const data = JSON.parse(result);
    if (data.status === '0') console.log('AMap', data.infocode);
    return {responseCode: response.status, result};
  }
};
const {AmapPoiSearch: map} = await import('data:text/javascript;base64,' +
  Buffer.from(stripTypeScriptTypes(mock + source)).toString('base64'));
const location = item => [item.longitude, item.latitude].join(',');
if (process.argv.includes('--chengdu')) {
  for (const name of ['武侯祠','锦里']) {
    console.log((await map.search(name,key,'成都')).slice(0,6).map(x=>[x.name,x.type]));
  }
  process.exit(0);
}
for (const [city, start, end, other = city] of [
  ['北京','故宫博物院','景山公园'], ['重庆','重庆北站','解放碑步行街'],
  ['黄山市','黄山北站','黄山风景区'], ['成都','成都东站','重庆北站','重庆'],
  ['松阳县','松阳站','松阳老街'], ['三亚','三亚站','亚龙湾热带天堂森林公园']
]) {
  try {
    const from = (await map.search(start, key, city))[0];
    const to = (await map.search(end, key, other))[0];
    console.log(city, from?.name, to?.name, to?.district, to?.openTime || '时间待核实');
    const route = city === '重庆' ? await map.transitEstimate(location(from), location(to), city, key)
      : await map.drivingEstimate(location(from), location(to), key);
    const mode = city === '重庆' ? 'metro' : 'drive';
    const scheduled = travelMinutes(() => ({minutes:Math.ceil(route.durationSeconds/60),
      meters:route.distanceMeters, exact:true, mode}), from, to, mode);
    console.log(route.durationSeconds, 's', route.distanceMeters, 'm', '排程含缓冲', scheduled.minutes, '分钟');
    if (city === '三亚') console.log((await map.forecast(city,key)).map(x => [x.date,x.dayWeather]));
  } catch (e) {
    console.log(city,'未验证',e.cause?.code ?? e.name);
    process.exitCode = 1;
    if (e.cause?.code) break;
  }
}
