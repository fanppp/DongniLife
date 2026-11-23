import { MainDataManagerService } from '../data/MainDataManagerService';
import { AvatarGenerationMode, AvatarGenerateRequest, AvatarHomeViewModel, AvatarProviderConfig } from '../../datamanager/avatar/AvatarTypes';

export class AvatarConfigPort {
  readonly read: () => AvatarProviderConfig;
  constructor(read: () => AvatarProviderConfig) { this.read = read; }
}

export class MainAvatarService {
  private readonly dataManager: MainDataManagerService;
  constructor(dataManager: MainDataManagerService) { this.dataManager = dataManager; }
  saveReferencePhoto(sourceImage: string): Promise<AvatarHomeViewModel> {
    return this.dataManager.saveAvatarReferencePhoto(sourceImage);
  }
  async generate(mode: AvatarGenerationMode, sourceImage: string, providerSourceImage: string,
    config: AvatarProviderConfig): Promise<AvatarHomeViewModel> {
    let request: AvatarGenerateRequest = this.dataManager.buildAvatarGenerateRequest(
      mode, providerSourceImage, new Date().toISOString(), sourceImage);
    return await this.dataManager.generateAvatar(config, request);
  }

  async generateFromPort(mode: AvatarGenerationMode, sourceImage: string, providerSourceImage: string,
    config: AvatarConfigPort): Promise<AvatarHomeViewModel> {
    return await this.generate(mode, sourceImage, providerSourceImage, config.read());
  }
}
