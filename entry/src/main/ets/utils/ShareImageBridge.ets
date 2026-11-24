import { Want, wantConstant } from '@kit.AbilityKit';
import { systemShare } from '@kit.ShareKit';
import { AppLogger } from './AppLogger';
import { parseJsonCompat, stringifyJsonCompat } from './JsonCompat';
import { PENDING_SHARE_IMAGE_REQUEST_KEY } from '../ports/share/ShareImageNavigationPort';

export { PENDING_SHARE_IMAGE_REQUEST_KEY, SHARE_MEMORY_SAVE_REQUEST_KEY } from '../ports/share/ShareImageNavigationPort';

const MAX_SHARE_IMAGE_COUNT: number = 9;
const IMAGE_URI_PATTERN: RegExp = /\.(jpe?g|png|webp|heic|heif|avif|bmp|gif|dng)(\?|#|$)/i;
const IMAGE_UTD_KEYWORDS: string[] = ['image', 'jpeg', 'jpg', 'png', 'webp', 'heic', 'heif', 'gif', 'bmp'];

export interface ShareImageRequest {
  uris: string[];
  token: string;
  receivedAt: number;
}

// 系统分享面板图片接收桥：EntryAbility 收到分享 Want 后解析图片 URI，
// 通过 AppStorage 通知 Index 打开截图分析页。真正的图片过滤在解析阶段完成，
// 非图片分享（如资料卡 JSON）不会产生任何请求。
export class ShareImageBridge {
  private static sequence: number = 0;
  private static publishedSequence: number = 0;
  static enqueueWant(want: Want): void {
    if (want.action !== 'ohos.want.action.sendData' && want.action !== 'ohos.want.action.sendMultipleData') {
      return;
    }
    let sequence = ++ShareImageBridge.sequence;
    ShareImageBridge.resolveUris(want).then((uris: string[]) => {
      if (uris.length === 0 || sequence < ShareImageBridge.publishedSequence) { return; }
      let request: ShareImageRequest = {
        uris: uris,
        token: String(Date.now()) + '-' + sequence.toString(),
        receivedAt: Date.now()
      };
      AppLogger.info('Share', 'IMAGE_SHARE_RECEIVED count=' + uris.length);
      ShareImageBridge.publishedSequence = sequence;
      AppStorage.setOrCreate(PENDING_SHARE_IMAGE_REQUEST_KEY, stringifyJsonCompat(request));
    }).catch((e: Error) => {
      AppLogger.warnCause('Share', 'Resolve shared image uris failed', e);
    });
  }

  static parseRequest(raw: string): ShareImageRequest | null {
    if (raw.length === 0) { return null; }
    try {
      let request = parseJsonCompat<ShareImageRequest>(raw);
      if (request === null || !Array.isArray(request.uris)) { return null; }
      let uris = request.uris.filter((uri: string): boolean => typeof uri === 'string' && uri.length > 0);
      if (uris.length === 0) { return null; }
      return {
        uris: uris,
        token: typeof request.token === 'string' ? request.token : '',
        receivedAt: typeof request.receivedAt === 'number' ? request.receivedAt : 0
      };
    } catch (e) {
      return null;
    }
  }

  static clearRequestIfMatches(expected: string): boolean {
    if (expected.length === 0 || (AppStorage.get<string>(PENDING_SHARE_IMAGE_REQUEST_KEY) || '') !== expected) return false;
    AppStorage.setOrCreate(PENDING_SHARE_IMAGE_REQUEST_KEY, '');
    return true;
  }

  private static async resolveUris(want: Want): Promise<string[]> {
    let uris: string[] = [];
    try {
      let data = await systemShare.getSharedData(want);
      let records = data.getRecords();
      for (let i = 0; i < records.length; i++) {
        let record = records[i];
        if (record.uri !== undefined && record.uri.length > 0 && ShareImageBridge.isImageRecord(record)) {
          uris.push(record.uri);
        }
      }
    } catch (e) {
      AppLogger.warnCause('Share', 'getSharedData failed, fallback to want parameters', e as Error);
    }
    if (uris.length === 0) {
      let wantTypeIsImage = want.type !== undefined && want.type.toLowerCase().indexOf('image/') === 0;
      if (want.parameters !== undefined) {
        ShareImageBridge.collectImageUris(want.parameters[wantConstant.Params.PARAMS_STREAM], wantTypeIsImage, uris);
        ShareImageBridge.collectImageUris(want.parameters['uri'], wantTypeIsImage, uris);
      }
      if (want.uri !== undefined && (wantTypeIsImage || ShareImageBridge.isImageUri(want.uri))) {
        uris.push(want.uri);
      }
    }
    let unique: string[] = [];
    for (let i = 0; i < uris.length && unique.length < MAX_SHARE_IMAGE_COUNT; i++) {
      if (unique.indexOf(uris[i]) < 0) { unique.push(uris[i]); }
    }
    return unique;
  }

  private static collectImageUris(value: Object | undefined, wantTypeIsImage: boolean, out: string[]): void {
    if (value === undefined || value === null) { return; }
    if (typeof value === 'string') {
      if (value.length > 0 && (wantTypeIsImage || ShareImageBridge.isImageUri(value))) { out.push(value); }
      return;
    }
    if (Array.isArray(value)) {
      let items = value as Object[];
      for (let i = 0; i < items.length; i++) {
        ShareImageBridge.collectImageUris(items[i], wantTypeIsImage, out);
      }
    }
  }

  private static isImageRecord(record: systemShare.SharedRecord): boolean {
    if (record.label === 'IMAGE') { return true; }
    let utd = record.utd.toLowerCase();
    for (let i = 0; i < IMAGE_UTD_KEYWORDS.length; i++) {
      if (utd.indexOf(IMAGE_UTD_KEYWORDS[i]) >= 0) { return true; }
    }
    return record.uri !== undefined && ShareImageBridge.isImageUri(record.uri);
  }

  private static isImageUri(uri: string): boolean {
    return IMAGE_URI_PATTERN.test(uri);
  }
}
