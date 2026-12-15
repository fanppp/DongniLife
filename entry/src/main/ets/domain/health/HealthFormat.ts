const DATE_TIME_PATTERN: RegExp = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{1,2}):(\d{2})$/;
const DATE_TIME_GROUP_COUNT: number = 5;
const DEFAULT_DIGITS: number = 1;
const PAD_WIDTH: number = 2;
const WEIGHT_DIGITS: number = 1;

export function pad2(value: number): string {
  return value.toString().padStart(PAD_WIDTH, '0');
}

export function localDateKey(date: Date): string {
  return date.getFullYear().toString() + '-' + pad2(date.getMonth() + 1) + '-' + pad2(date.getDate());
}

export function localDateTimeLabel(timestamp: string): string {
  const date = new Date(timestamp);
  if (!Number.isFinite(date.getTime())) return timestamp;
  return localDateKey(date) + ' ' + pad2(date.getHours()) + ':' + pad2(date.getMinutes());
}

/** Parses "YYYY-MM-DD HH:mm" in device local time into an ISO timestamp; returns undefined when invalid. */
export function parseLocalDateTime(text: string): string | undefined {
  const match = DATE_TIME_PATTERN.exec(text.trim());
  if (match === null || match.length < DATE_TIME_GROUP_COUNT + 1) return undefined;
  const date = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]), Number(match[4]), Number(match[5]), 0, 0);
  return Number.isFinite(date.getTime()) && localDateTimeLabel(date.toISOString()) === text.trim() ? date.toISOString() : undefined;
}

export function shiftDateKey(key: string, days: number): string {
  const date = new Date(key + 'T00:00:00');
  if (!Number.isFinite(date.getTime())) return key;
  date.setDate(date.getDate() + days);
  return localDateKey(date);
}

export function formatAmount(value: number | undefined, digits: number = DEFAULT_DIGITS): string {
  if (value === undefined || !Number.isFinite(value)) return '未知';
  return value.toFixed(digits).replace(/\.0$/, '');
}

export function formatWeight(value: number | undefined): string {
  return formatAmount(value, WEIGHT_DIGITS);
}

export function formatSigned(value: number | undefined, digits: number = DEFAULT_DIGITS): string {
  if (value === undefined || !Number.isFinite(value)) return '未知';
  const text = formatAmount(Math.abs(value), digits);
  if (text === '未知' || text === '0') return text;
  return value > 0 ? '+' + text : '−' + text;
}
