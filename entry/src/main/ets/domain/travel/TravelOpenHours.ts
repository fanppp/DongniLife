// 开放时间的解析与使用（参考 FloatTrip：取高德开放时间文字里的起止时刻，并识别闭馆日）。
// 高德给出的开放时间是一段文字，格式并不统一；这里只提取能确定的部分，
// 解析不出来时按全天开放处理，由攻略提示用户出发前核实。

export interface TravelOpenHours {
  /** 开门时刻，HH:mm。 */
  open: string;
  /** 最后可以停留到的时刻，HH:mm；跨零点记为 24:00。 */
  close: string;
  /** 闭馆日，0 表示周日，6 表示周六。 */
  closedWeekdays: number[];
  lastEntry?: string;
}

/** 一周七天里“周一”到“周日”的写法，下标就是星期几（0 为周日）。 */
const WEEKDAY_WORDS: string[][] = [['周日', '星期日', '周天', '星期天'], ['周一', '星期一'], ['周二', '星期二'],
  ['周三', '星期三'], ['周四', '星期四'], ['周五', '星期五'], ['周六', '星期六']];
const WEEKDAY_RANGE_PATTERN: RegExp = /(周|星期)([一二三四五六日天])\s*(?:至|到|—|-|~|～)\s*(?:周|星期)?([一二三四五六日天])/g;
const SINGLE_WEEKDAY_PATTERN: RegExp = /(周|星期)([一二三四五六日天])/g;
const EVERYDAY_PATTERN: RegExp = /每天|每日|全天开放|全年|每天开放/;
const CLOCK_PATTERN: RegExp = /\b(\d{1,2}):(\d{2})\b/g;
const CLOSED_KEYWORDS: string[] = ['闭馆', '闭园', '不开放', '不营业', '休息', '停止入园', '暂停开放', '停止营业'];
const SEGMENT_SEPARATOR: RegExp = /[;；。]/;
const MINUTES_PER_HOUR: number = 60;
const END_OF_DAY_MINUTES: number = 24 * 60;
const WEEKDAY_COUNT: number = 7;

/** “日天一二三四五六”各个字对应的星期，0 为周日。 */
const WEEKDAY_CHARS: string = '日天一二三四五六';

function weekdayIndexOf(word: string): number {
  const index = WEEKDAY_CHARS.indexOf(word);
  if (index >= 0) return Math.max(0, index - 1);
  for (let day = 0; day < WEEKDAY_WORDS.length; day++) {
    if (WEEKDAY_WORDS[day].indexOf(word) >= 0) return day;
  }
  return -1;
}

function clockText(minutes: number): string {
  const hour = Math.floor(minutes / MINUTES_PER_HOUR);
  const minute = minutes % MINUTES_PER_HOUR;
  return (hour < 10 ? '0' : '') + hour.toString() + ':' + (minute < 10 ? '0' : '') + minute.toString();
}

/** 把“周一至周五”“周六”“每天”这类说法换成具体的星期；无法识别时返回 null。 */
function weekdaysOf(segment: string): number[] | null {
  const days: number[] = [];
  const ranges = new RegExp(WEEKDAY_RANGE_PATTERN.source, 'g');
  let match: RegExpExecArray | null = ranges.exec(segment);
  while (match !== null) {
    const from = weekdayIndexOf(match[2]);
    const to = weekdayIndexOf(match[3]);
    if (from >= 0 && to >= 0) {
      for (let day = from; ; day = (day + 1) % WEEKDAY_COUNT) {
        if (days.indexOf(day) < 0) days.push(day);
        if (day === to) break;
      }
    }
    match = ranges.exec(segment);
  }
  const rangesRemoved = segment.replace(WEEKDAY_RANGE_PATTERN, '');
  const singles = new RegExp(SINGLE_WEEKDAY_PATTERN.source, 'g');
  match = singles.exec(rangesRemoved);
  while (match !== null) {
    const day = weekdayIndexOf(match[2]);
    if (day >= 0 && days.indexOf(day) < 0) days.push(day);
    match = singles.exec(rangesRemoved);
  }
  if (days.length > 0) return days;
  return EVERYDAY_PATTERN.test(segment) ? [0, 1, 2, 3, 4, 5, 6] : null;
}

function isClosedSegment(segment: string): boolean {
  return CLOSED_KEYWORDS.some((keyword: string): boolean => segment.indexOf(keyword) >= 0) &&
    !/\d{1,2}:\d{2}/.test(segment);
}

/**
 * 解析开放时间文字：开门时刻取所有时段里最早的，结束时刻取最晚的；
 * 写明“某日闭馆”的星期记入闭馆日。没有任何时刻信息时返回 null，表示按全天开放处理。
 */
export function parseOpenHours(text: string, date?: string): TravelOpenHours | null {
  if (text.trim().length === 0) return null;
  const segments = text.split(SEGMENT_SEPARATOR);
  let openMinutes = END_OF_DAY_MINUTES;
  let closeMinutes = 0;
  let hasTime = false;
  const closed: number[] = [];
  let season = true;
  let lastEntry: string | undefined;
  const day = date ? Number(date.slice(5,7)) * 100 + Number(date.slice(8,10)) : 0;
  for (let i = 0; i < segments.length; i++) {
    const segment = segments[i].trim();
    if (segment.length === 0) continue;
    if (day && date) {
      const ranges = /(\d{1,2})月(?:(\d{1,2})日)?(?:至|到|-|~|～)(\d{1,2})月(?:(\d{1,2})日)?/g;
      let range = ranges.exec(segment);
      if (range) season = false;
      while (range) {
        const from = Number(range[1])*100 + Number(range[2] ?? 1);
        const to = Number(range[3])*100 + Number(range[4] ?? 31);
        if (from <= to ? day >= from && day <= to : day >= from || day <= to) season = true;
        range = ranges.exec(segment);
      }
      if (segment.includes('全年')) season = true;
      if (!season) continue;
      const special = /^(\d{1,2})月(\d{1,2})日(?!至|到|-|~|～)/.exec(segment);
      if (special && day !== Number(special[1])*100 + Number(special[2])) continue;
      const days = weekdaysOf(segment.replace(/[（(]含[^)）]+[)）]/g, ''));
      if (!isClosedSegment(segment) && days && !days.includes(weekdayOfDate(date)) && /月/.test(text)) continue;
    }
    if (isClosedSegment(segment)) {
      const days = weekdaysOf(segment);
      if (days !== null) {
        for (let d = 0; d < days.length; d++) {
          if (closed.indexOf(days[d]) < 0) closed.push(days[d]);
        }
      }
      continue;
    }
    const entry = /(?:最晚进入|最晚入园|停止入园|停止入馆)\s*[:：]?\s*(\d{1,2}):(\d{2})|(\d{1,2}):(\d{2})\s*(?:停止入园|停止入馆|停止检票)/.exec(segment);
    if (entry) lastEntry = clockText(Number(entry[1] ?? entry[3]) * 60 + Number(entry[2] ?? entry[4]));
    const clocks: number[] = [];
    const pattern = new RegExp(CLOCK_PATTERN.source, 'g');
    let match: RegExpExecArray | null = pattern.exec(segment);
    while (match !== null) {
      const minutes = Number(match[1]) * MINUTES_PER_HOUR + Number(match[2]);
      if (Number.isFinite(minutes)) clocks.push(minutes);
      match = pattern.exec(segment);
    }
    if (clocks.length === 0) continue;
    hasTime = true;
    for (let c = 0; c < clocks.length; c++) {
      if (clocks[c] < openMinutes) openMinutes = clocks[c];
      if (clocks[c] > closeMinutes) closeMinutes = clocks[c];
    }
  }
  if (!hasTime || closeMinutes <= openMinutes) return null;
  const hours: TravelOpenHours = { open: clockText(openMinutes), close: clockText(closeMinutes), closedWeekdays: closed.sort() };
  if (lastEntry) hours.lastEntry = lastEntry;
  return hours;
}

/** 某个日期是星期几，0 表示周日；日期格式为 YYYY-MM-DD。 */
export function weekdayOfDate(date: string): number {
  const parsed = new Date(date + 'T00:00:00Z');
  return Number.isFinite(parsed.getTime()) ? parsed.getUTCDay() : -1;
}

/** 这个地点在这一天是否闭馆。 */
export function isClosedOn(hours: TravelOpenHours | undefined, date: string): boolean {
  if (hours === undefined) return false;
  return hours.closedWeekdays.indexOf(weekdayOfDate(date)) >= 0;
}

/** 开放时段换算成从零点起的分钟数，用于排程。 */
export function openMinutesOf(hours: TravelOpenHours): number {
  return Number(hours.open.slice(0, 2)) * MINUTES_PER_HOUR + Number(hours.open.slice(3, 5));
}

export function closeMinutesOf(hours: TravelOpenHours): number {
  return Number(hours.close.slice(0, 2)) * MINUTES_PER_HOUR + Number(hours.close.slice(3, 5));
}

/** 写给用户看的开放时间；没有信息时提示出发前核实。 */
export function openHoursText(hours: TravelOpenHours | undefined, rawText: string): string {
  if (hours === undefined) {
    return rawText.trim().length > 0 ? '开放时间：' + rawText.trim() : '开放时间暂无记录，出发前请确认';
  }
  const closedNames: string[] = [];
  for (let i = 0; i < hours.closedWeekdays.length; i++) {
    const word = WEEKDAY_WORDS[hours.closedWeekdays[i]][0];
    closedNames.push(word + '闭馆');
  }
  let text = '开放时间 ' + hours.open + '-' + hours.close;
  if (hours.lastEntry) text += '，最晚入园 ' + hours.lastEntry;
  if (closedNames.length > 0) text += '，' + closedNames.join('、');
  return text;
}
