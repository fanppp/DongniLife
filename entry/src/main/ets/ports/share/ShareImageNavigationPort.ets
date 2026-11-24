export abstract class ShareImageNavigationPort {
  abstract show(): void;
  abstract hide(): void;
  abstract dispose(): void;
  abstract requestChanged(raw: string): void;
  abstract consumeSaveRequest(token: string): boolean;
}
export const PENDING_SHARE_IMAGE_REQUEST_KEY: string = 'pendingShareImageRequest';
export const SHARE_MEMORY_SAVE_REQUEST_KEY: string = 'pendingShareMemorySave';

export interface ShareImageRoutePort {
  readPending(): string;
  consumeSaveRequest(token: string): boolean;
  open(raw: string): Promise<void>;
}

