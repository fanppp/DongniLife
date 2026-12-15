import { localDateTimeLabel } from '../health/HealthFormat';

const NOTE_PREFIX: string = '[系统读取的照片拍摄时间：';
const NOTE_SEPARATOR: string = '；';
const NOTE_SUFFIX: string = '。]';
const IMAGE_UNIT: string = '张';

/**
 * 把随图片读到的拍摄时间写成给模型看的说明，追加在用户消息前面。
 * 只列出读得到时间的图片；一张都读不到时返回空字符串。
 */
export function chatPhotoTimeNote(times: (string | null)[]): string {
  const parts: string[] = [];
  for (let i = 0; i < times.length; i++) {
    const taken = times[i];
    if (taken === null) continue;
    parts.push('第' + (i + 1).toString() + IMAGE_UNIT + ' ' + localDateTimeLabel(taken));
  }
  if (parts.length === 0) return '';
  return NOTE_PREFIX + parts.join(NOTE_SEPARATOR) + NOTE_SUFFIX;
}
