import { AvatarGenerationMode, AvatarHomeViewModel, AvatarProviderConfig } from '../../domain/avatar/AvatarTypes';
import { AvatarCommandPort } from '../../ports/data/AvatarCommandPort';
import { AvatarConfigPort } from '../../ports/data/AvatarConfigPort';
import { AvatarImagePreparationPort } from '../../ports/data/AvatarImagePreparationPort';

export interface AvatarGenerationPreflight {
  status: string;
  generation: number;
  config: AvatarProviderConfig | null;
}

export interface AvatarGenerationResult {
  status: string;
  error: Error | null;
}

export class MainAvatarViewModel {
  private generationValue: number = 0;
  private service: AvatarCommandPort | null = null;
  private pending: Promise<void>[] = [];
  private readonly serviceFactory: () => AvatarCommandPort | null;
  private readonly ready: () => boolean;
  private readonly imagePreparation: AvatarImagePreparationPort;

  constructor(serviceFactory: () => AvatarCommandPort | null, ready: () => boolean,
    imagePreparation: AvatarImagePreparationPort) {
    this.serviceFactory = serviceFactory;
    this.ready = ready;
    this.imagePreparation = imagePreparation;
  }
  get generation(): number { return this.generationValue; }
  runGeneration(mode: AvatarGenerationMode, sourceImage: string, unchanged: () => boolean,
    confirm: () => Promise<boolean>, readConfig: () => AvatarProviderConfig,
    onOperationEvent: (operationId: string, status: string) => void,
    onGenerated: (avatar: AvatarHomeViewModel) => void): Promise<AvatarGenerationResult> {
    return this.track<AvatarGenerationResult>((): Promise<AvatarGenerationResult> =>
      this.runGenerationWork(mode, sourceImage, unchanged, confirm, readConfig, onOperationEvent, onGenerated));
  }
  private async runGenerationWork(mode: AvatarGenerationMode, sourceImage: string, unchanged: () => boolean,
    confirm: () => Promise<boolean>, readConfig: () => AvatarProviderConfig,
    onOperationEvent: (operationId: string, status: string) => void,
    onGenerated: (avatar: AvatarHomeViewModel) => void): Promise<AvatarGenerationResult> {
    let preflight = await this.prepareGeneration(unchanged, confirm, readConfig);
    let config = preflight.config;
    if (preflight.status !== 'ready' || config === null) return { status: preflight.status, error: null };
    let generation = preflight.generation;
    let validatedConfig: AvatarProviderConfig = config;
    let avatarConfig: AvatarConfigPort = { read: (): AvatarProviderConfig => validatedConfig,
      onOperationEvent: onOperationEvent };
    let avatar: AvatarHomeViewModel | null;
    try {
      avatar = await this.generateWork(mode, sourceImage, avatarConfig, generation);
    } catch (error) {
      if (generation !== this.generationValue) return { status: 'stale', error: null };
      return { status: 'failed', error: error as Error };
    }
    if (avatar === null || generation !== this.generationValue) return { status: 'stale', error: null };
    onGenerated(avatar);
    return { status: 'generated', error: null };
  }
  async prepareGeneration(unchanged: () => boolean, confirm: () => Promise<boolean>,
    readConfig: () => AvatarProviderConfig): Promise<AvatarGenerationPreflight> {
    let generation = this.generationValue;
    if (!this.ready()) return { status: 'not_ready', generation: generation, config: null };
    if (generation !== this.generationValue) return { status: 'cancelled', generation: generation, config: null };
    let isUnchanged = unchanged();
    if (generation !== this.generationValue) return { status: 'cancelled', generation: generation, config: null };
    if (isUnchanged) {
      let confirmed = await confirm();
      if (!confirmed || generation !== this.generationValue) {
        return { status: 'cancelled', generation: generation, config: null };
      }
    }
    let config = readConfig();
    if (generation !== this.generationValue) return { status: 'cancelled', generation: generation, config: null };
    if (config.apiKey.trim().length === 0) return { status: 'missing_key', generation: generation, config: null };
    return { status: 'ready', generation: generation, config: config };
  }
  invalidate(): void { this.generationValue++; }
  cancel(): void {
    this.invalidate();
    if (this.service !== null) this.service.cancel();
  }
  async settleCleanup(): Promise<boolean> {
    await Promise.all(this.pending.slice());
    let clean = this.service === null ? true : await this.service.settlePrevious();
    return clean && this.pending.length === 0;
  }
  private track<T>(start: () => Promise<T>): Promise<T> {
    let finish: () => void = (): void => {};
    let tracked = new Promise<void>((resolve: () => void): void => { finish = resolve; });
    this.pending.push(tracked);
    tracked.then((): void => {
      this.pending = this.pending.filter((item: Promise<void>): boolean => item !== tracked);
    });
    try {
      let work = start();
      work.then((): void => finish(), (_error: Error): void => finish());
      return work;
    } catch (error) {
      finish();
      throw error as Error;
    }
  }
  private command(): AvatarCommandPort {
    if (!this.ready()) throw new Error('数据管理服务未就绪');
    if (this.service === null) this.service = this.serviceFactory();
    if (this.service === null) throw new Error('数据管理服务未就绪');
    return this.service;
  }
  saveReferencePhoto(sourceImage: string, onSaved?: (avatar: AvatarHomeViewModel) => void): Promise<AvatarHomeViewModel> {
    return this.track<AvatarHomeViewModel>((): Promise<AvatarHomeViewModel> => this.saveReferencePhotoWork(sourceImage, onSaved));
  }
  private async saveReferencePhotoWork(sourceImage: string,
    onSaved?: (avatar: AvatarHomeViewModel) => void): Promise<AvatarHomeViewModel> {
    let generation = this.generationValue;
    let service = this.command();
    if (generation !== this.generationValue) throw new Error('已取消保存参考照片');
    let avatar = await service.saveReferencePhoto(sourceImage);
    if (generation !== this.generationValue) throw new Error('已取消保存参考照片');
    if (onSaved !== undefined) onSaved(avatar);
    return avatar;
  }
  generate(mode: AvatarGenerationMode, sourceImage: string, config: AvatarConfigPort,
    generation: number, onGenerated?: (avatar: AvatarHomeViewModel) => void): Promise<AvatarHomeViewModel | null> {
    return this.track<AvatarHomeViewModel | null>((): Promise<AvatarHomeViewModel | null> =>
      this.generateWork(mode, sourceImage, config, generation, onGenerated));
  }
  private async generateWork(mode: AvatarGenerationMode, sourceImage: string, config: AvatarConfigPort,
    generation: number, onGenerated?: (avatar: AvatarHomeViewModel) => void): Promise<AvatarHomeViewModel | null> {
    if (generation !== this.generationValue) return null;
    let prepared = await this.imagePreparation.prepare(mode, sourceImage);
    if (generation !== this.generationValue) return null;
    let service = this.command();
    if (generation !== this.generationValue) return null;
    let avatar = await service.generateFromPort(mode, sourceImage, prepared, config);
    if (generation !== this.generationValue) return null;
    if (onGenerated !== undefined) onGenerated(avatar);
    return avatar;
  }
}
