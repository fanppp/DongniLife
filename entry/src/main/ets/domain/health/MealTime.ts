// 用餐时间的宽松解析：模型/用户给的时间表述五花八门（ISO、"2026-11-27 12:30"、
// "今天12:30"、"12:30"、EXIF "2026:11:27 12:30:00"），统一在这里归一化为 ISO。
// 真正必填的只有食物；时间给不全时按"今天/现在"合理兜底，不再一律抛「时间无效」。


function pad2(value: number): string {
  return value.toString().padStart(2, '0');
}

function daysInMonth(year: number, month: number): number {
  return new Date(year, month, 0).getDate();
}

function calendarPartsValid(year: number, month: number, day: number, hour: number, minute: number, second: number): boolean {
  return month >= 1 && month <= 12 && day >= 1 && day <= daysInMonth(year, month) &&
    hour <= 23 && minute <= 59 && second <= 59;
}

function localIso(year: number, month: number, day: number, hour: number, minute: number, second: number): string | null {
  const date = new Date(year, month - 1, day, hour, minute, second, 0);
  if (!calendarPartsValid(year, month, day, hour, minute, second) ||
    date.getFullYear() !== year || date.getMonth() !== month - 1 || date.getDate() !== day) {
    return null;
  }
  return date.toISOString();
}

/**
 * 把各种时间写法解析成本地时区 ISO 字符串；完全无法理解时返回 null（调用方决定兜底）。
 * now 参数用于「今天/昨天/现在」等相对表述与缺省日期/时刻。
 */
export function parseFlexibleMealTime(value: string, now: Date = new Date()): string | null {
  if (typeof value !== 'string') return null;
  let text = value.trim();
  if (text.length === 0) return null;
  // EXIF 风格日期 2026:11:27 / 2026/11/27 → 2026-11-27
  text = text.replace(/^(\d{4})[:/](\d{1,2})[:/](\d{1,2})/, '$1-$2-$3');
  // 中文日期 2026年11月27日 → 2026-11-27
  text = text.replace(/(\d{4})年(\d{1,2})月(\d{1,2})日?/, '$1-$2-$3');
  // 相对日期
  const dayMs = 24 * 60 * 60 * 1000;
  if (text.indexOf('前天') >= 0) {
    const d = new Date(now.getTime() - 2 * dayMs);
    text = text.replace('前天', d.getFullYear() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate()));
  } else if (text.indexOf('昨天') >= 0) {
    const d = new Date(now.getTime() - dayMs);
    text = text.replace('昨天', d.getFullYear() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate()));
  } else if (text.indexOf('今天') >= 0 || text.indexOf('今日') >= 0) {
    text = text.replace('今天', now.getFullYear() + '-' + pad2(now.getMonth() + 1) + '-' + pad2(now.getDate()))
      .replace('今日', now.getFullYear() + '-' + pad2(now.getMonth() + 1) + '-' + pad2(now.getDate()));
  }
  if (text === '现在' || text === '刚刚' || text === '刚才' || text.toLowerCase() === 'now') {
    return now.toISOString();
  }
  // 完整 ISO（含时区/秒）：交给 Date 严格校验
  if (/^\d{4}-\d{1,2}-\d{1,2}[T ]\d{1,2}:\d{2}/.test(text)) {
    const normalized = text.replace(' ', 'T');
    const match = /^(\d{4})-(\d{1,2})-(\d{1,2})T(\d{1,2}):(\d{2})(?::(\d{2}))?(\.\d+)?(Z|[+-]\d{2}:?\d{2})?$/.exec(normalized);
    if (match !== null) {
      const year = Number(match[1]), month = Number(match[2]), day = Number(match[3]);
      const hour = Number(match[4]), minute = Number(match[5]), second = match[6] === undefined ? 0 : Number(match[6]);
      if (!calendarPartsValid(year, month, day, hour, minute, second)) return null;
      if (match[8] !== undefined) {
        const date = new Date(normalized);
        return Number.isFinite(date.getTime()) ? date.toISOString() : null;
      }
      return localIso(year, month, day, hour, minute, second);
    }
    return null;
  }
  // 仅日期：默认正午（补记场景，具体时刻未知）
  const dateOnly = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(text);
  if (dateOnly !== null) {
    return localIso(Number(dateOnly[1]), Number(dateOnly[2]), Number(dateOnly[3]), 12, 0, 0);
  }
  // 仅时刻（可带 上午/下午/晚上/中午 前缀）：日期取今天
  const timeOnly = /^(凌晨|早上|上午|中午|下午|晚上|傍晚)?\s*(\d{1,2})[:：点](\d{1,2})?分?$/.exec(text);
  if (timeOnly !== null) {
    let hour = Number(timeOnly[2]);
    const minute = timeOnly[3] === undefined ? 0 : Number(timeOnly[3]);
    const period = timeOnly[1] ?? '';
    if ((period === '下午' || period === '晚上' || period === '傍晚') && hour < 12) hour += 12;
    if (period === '中午' && hour < 11) hour += 12;
    return localIso(now.getFullYear(), now.getMonth() + 1, now.getDate(), hour, minute, 0);
  }
  return null;
}

/** 按时刻推断餐别（工具层缺省用，可被显式 category 覆盖）。 */
export function inferMealCategory(iso: string): string {
  const hour = new Date(iso).getHours();
  if (hour >= 5 && hour < 10) return 'breakfast';
  if (hour >= 10 && hour < 14) return 'lunch';
  if (hour >= 14 && hour < 17) return 'snack';
  if (hour >= 17 && hour < 21) return 'dinner';
  return 'late';
}

