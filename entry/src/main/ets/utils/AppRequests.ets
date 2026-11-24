import { http } from '@kit.NetworkKit';

// Lifecycle for requests made by the foreground app. Agreement presentation is
// owned by Huawei's app-entry flow. External memory sharing keeps its separate
// authorization in PersonalMemoryAccess and does not inherit access from here.
export class AppRequests {
  private static requests: http.HttpRequest[] = [];
  private static cancellers: Map<http.HttpRequest, () => void> = new Map();
  private static destroyListeners: Map<http.HttpRequest, () => void> = new Map();
  private static externalRequests: Map<number, () => void> = new Map();
  private static externalSequence: number = 0;

  static createHttp(): http.HttpRequest {
    const request = http.createHttp();
    AppRequests.requests.push(request);
    return request;
  }

  static destroyHttp(request: http.HttpRequest): boolean {
    AppRequests.cancellers.delete(request);
    if (AppRequests.requests.indexOf(request) < 0) { return true; }
    try { request.destroy(); } catch (e) { return false; }
    AppRequests.requests = AppRequests.requests.filter((item: http.HttpRequest): boolean => item !== request);
    let listener = AppRequests.destroyListeners.get(request);
    AppRequests.destroyListeners.delete(request);
    if (listener !== undefined) { try { listener(); } catch (e) { } }
    return true;
  }

  static onHttpDestroyed(request: http.HttpRequest, listener: () => void): void {
    AppRequests.destroyListeners.set(request, listener);
  }

  static onHttpCancel(request: http.HttpRequest, cancel: () => void): void {
    AppRequests.cancellers.set(request, cancel);
  }

  static cancelHttp(request: http.HttpRequest): void {
    if (AppRequests.requests.indexOf(request) < 0) return;
    let cancel = AppRequests.cancellers.get(request);
    AppRequests.cancellers.delete(request);
    try { if (cancel !== undefined) cancel(); }
    catch (e) { }
    finally { AppRequests.destroyHttp(request); }
  }

  static requestCancellable(request: http.HttpRequest, url: string,
    options: http.HttpRequestOptions): Promise<http.HttpResponse> {
    return new Promise<http.HttpResponse>((resolve, reject): void => {
      AppRequests.onHttpCancel(request, (): void => { reject(new Error('请求已取消')); });
      try {
        request.request(url, options).then((response: http.HttpResponse): void => { resolve(response); })
          .catch((error: Error): void => { reject(error); });
      } catch (error) {
        reject(error as Error);
      }
    });
  }

  static registerExternalRequest(cancel: () => void): () => void {
    const id = ++AppRequests.externalSequence;
    AppRequests.externalRequests.set(id, cancel);
    return (): void => { AppRequests.externalRequests.delete(id); };
  }

  static cancelAll(): void {
    const external = Array.from(AppRequests.externalRequests.values());
    AppRequests.externalRequests.clear();
    external.forEach((cancel: () => void): void => { try { cancel(); } catch (e) { } });
    const pending = AppRequests.requests.slice();
    pending.forEach((request: http.HttpRequest): void => { AppRequests.cancelHttp(request); });
  }
}
