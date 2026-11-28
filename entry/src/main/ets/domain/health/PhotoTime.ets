import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { fileIoOpenTarget } from '../../adapters/agent/AgentSessionStore';
import { GalleryExifUtils } from '../../utils/gallery/GalleryExifUtils';
import { parseFlexibleMealTime } from './MealTime';

// 照片拍摄时间（EXIF DateTimeOriginal）→ 用餐时间。
// 复用相册已验证的 getImageProperty 读法；datashare URI 走 fileIoOpenTarget 铁律。
// 读不到（截图/无 EXIF/无权限）返回 null，由调用方走"当前时间/候选确认"兜底。
export async function photoTakenAtIso(uri: string): Promise<string | null> {
  let file: fileIo.File | null = null;
  let source: image.ImageSource | null = null;
  try {
    file = await fileIo.open(fileIoOpenTarget(uri), fileIo.OpenMode.READ_ONLY);
    source = image.createImageSource(file.fd);
    const raw = await source.getImageProperty('DateTimeOriginal', { index: 0, defaultValue: '' });
    const cleaned = GalleryExifUtils.cleanProperty(raw);
    if (cleaned.length === 0) return null;
    return parseFlexibleMealTime(cleaned);
  } catch (_) {
    return null;
  } finally {
    if (source !== null) {
      try { await source.release(); } catch (_) {}
    }
    if (file !== null) {
      try { await fileIo.close(file); } catch (_) {}
    }
  }
}