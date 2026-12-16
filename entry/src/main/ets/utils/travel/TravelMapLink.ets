import { common } from '@kit.AbilityKit';

// 在高德地图里查看攻略中的地点（设计 §7：用户可查看地图地点）。
// 使用高德的链接协议：装了高德 App 时直接打开，没有安装时由系统选择可以打开链接的应用。

const AMAP_SEARCH_URL: string = 'https://uri.amap.com/search';
/** 请求优先用原生 App 打开。 */
const AMAP_NATIVE_FLAG: string = 'callnative=1';
const OPEN_MAP_FAILED_MESSAGE: string = '暂时无法打开地图，请确认已安装高德地图或浏览器';

export class TravelMapLink {
  static async open(context: common.UIAbilityContext, keyword: string, city: string): Promise<void> {
    const url = AMAP_SEARCH_URL + '?keyword=' + encodeURIComponent(keyword) + '&city=' + encodeURIComponent(city) +
      '&' + AMAP_NATIVE_FLAG;
    try {
      await context.openLink(url);
    } catch (error) {
      throw new Error(OPEN_MAP_FAILED_MESSAGE);
    }
  }
}
