import { router } from '@kit.ArkUI';
import { ShareImageRoutePort, PENDING_SHARE_IMAGE_REQUEST_KEY,
  SHARE_MEMORY_SAVE_REQUEST_KEY } from '../../ports/share/ShareImageNavigationPort';
import { ShareImageBridge } from '../../utils/ShareImageBridge';
import { AppLogger } from '../../utils/AppLogger';

export class ShareImageRouteAdapter implements ShareImageRoutePort {
  readPending(): string { return AppStorage.get<string>(PENDING_SHARE_IMAGE_REQUEST_KEY) || ''; }
  consumeSaveRequest(token: string): boolean {
    if (token.length === 0 || AppStorage.get<string>(SHARE_MEMORY_SAVE_REQUEST_KEY) !== token) return false;
    AppStorage.setOrCreate(SHARE_MEMORY_SAVE_REQUEST_KEY, '');
    return true;
  }
  async open(raw: string): Promise<void> {
    let request = ShareImageBridge.parseRequest(raw);
    if (request === null) { ShareImageBridge.clearRequestIfMatches(raw); return; }
    try {
      await router.pushUrl({ url: 'pages/share/ShareResultPage',
        params: { uris: request.uris, token: request.token, requestRaw: raw } });
    } catch (error) {
      AppLogger.errorCause('Share', 'Open ShareResultPage failed', error as Error);
      ShareImageBridge.clearRequestIfMatches(raw);
      throw error as Error;
    }
  }
}
