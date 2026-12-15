// 高德附加信息的解析（参考 FloatTrip 对评分、开放时间的取用）。
// 这里只提取能确定的数字；解析不出来时返回 undefined，由调用方按“暂无记录”处理。

const MONEY_PATTERN: RegExp = /(\d+(?:\.\d+)?)\s*元/;
const FREE_KEYWORD: string = '免费';

/** 从“人均:58元”“门票:50元”“免费”这类文字里取出金额（元）；没有金额时返回 undefined。 */
export function parseCostCny(text: string): number | undefined {
  const trimmed = text.trim();
  if (trimmed.length === 0) return undefined;
  if (trimmed.indexOf(FREE_KEYWORD) >= 0 && !MONEY_PATTERN.test(trimmed)) return 0;
  const match = MONEY_PATTERN.exec(trimmed);
  if (match === null) return undefined;
  const value = Number(match[1]);
  return Number.isFinite(value) && value >= 0 ? value : undefined;
}
