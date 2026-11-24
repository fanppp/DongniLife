import { AvatarForegroundPort } from '../../ports/data/AvatarForegroundPort';
import { AvatarHomeViewModel, AvatarVersionViewModel } from '../../domain/avatar/AvatarTypes';

interface AvatarForegroundRequest {
  versionId: string;
  fullUri: string;
  messageUri: string;
  isCurrent: () => boolean;
  onResult: (avatar: AvatarHomeViewModel, versions: AvatarVersionViewModel[]) => void;
  onError: (error: Error) => void;
}

export class AvatarForegroundViewModel {
  private readonly data: AvatarForegroundPort;
  private running: boolean = false;
  private activeVersion: string = '';
  private pending: AvatarForegroundRequest | null = null;
  private attemptedVersion: string = '';
  private generation: number = 0;
  private disposed: boolean = false;
  private work: Promise<void>[] = [];

  constructor(data: AvatarForegroundPort) { this.data = data; }

  ensure(versionId: string, fullUri: string, messageUri: string, isCurrent: () => boolean,
    onResult: (avatar: AvatarHomeViewModel, versions: AvatarVersionViewModel[]) => void,
    onError: (error: Error) => void): Promise<void> {
    let operation = this.ensureWork(versionId, fullUri, messageUri, isCurrent, onResult, onError);
    let tracked = operation.then((): void => {}, (_error: Error): void => {});
    this.work.push(tracked);
    tracked.then((): void => { this.work = this.work.filter((item: Promise<void>): boolean => item !== tracked); });
    return operation;
  }

  private async ensureWork(versionId: string, fullUri: string, messageUri: string, isCurrent: () => boolean,
    onResult: (avatar: AvatarHomeViewModel, versions: AvatarVersionViewModel[]) => void,
    onError: (error: Error) => void): Promise<void> {
    if (this.disposed) return;
    if (this.running) {
      this.pending = versionId !== this.activeVersion ? { versionId: versionId, fullUri: fullUri, messageUri: messageUri,
        isCurrent: isCurrent, onResult: onResult, onError: onError } : null;
      return;
    }
    if (!this.data.isReady() || versionId.length === 0 ||
      (fullUri.length > 0 && messageUri.length > 0) || this.attemptedVersion === versionId) return;
    this.running = true;
    this.activeVersion = versionId;
    let generation = this.generation;
    try {
      let avatar = await this.data.ensureForeground();
      if (this.disposed || generation !== this.generation || !this.data.isReady() ||
        !isCurrent() || avatar.avatarVersionId !== versionId) return;
      let versions = this.data.versions();
      if (avatar.avatarForegroundUri.length > 0 && avatar.avatarMessageForegroundUri.length > 0) {
        this.attemptedVersion = versionId;
      }
      onResult(avatar, versions);
    } catch (error) {
      if (!this.disposed && generation === this.generation && isCurrent()) onError(error as Error);
    } finally {
      if (generation === this.generation) {
        this.running = false;
        this.activeVersion = '';
        let pending = this.pending;
        this.pending = null;
        if (pending !== null && pending.isCurrent()) {
          await this.ensure(pending.versionId, pending.fullUri, pending.messageUri, pending.isCurrent,
            pending.onResult, pending.onError);
        }
      }
    }
  }

  async settleCleanup(): Promise<boolean> {
    await Promise.all(this.work.slice());
    return this.work.length === 0;
  }

  dispose(): void { this.disposed = true; this.generation++; this.pending = null; }
}
