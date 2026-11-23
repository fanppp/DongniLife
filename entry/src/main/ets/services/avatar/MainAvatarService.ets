import { MainDataManagerService } from '../data/MainDataManagerService';
import { AvatarGenerationMode, AvatarGenerateRequest, AvatarHomeViewModel, AvatarProviderConfig } from '../../datamanager/avatar/AvatarTypes';

export class AvatarConfigPort {
  readonly read: () => AvatarProviderConfig;
  readonly onOperationEvent: (operationId: string, status: string) => void;
  constructor(read: () => AvatarProviderConfig,
    onOperationEvent: (operationId: string, status: string) => void = () => {}) {
    this.read = read; this.onOperationEvent = onOperationEvent;
  }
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
    let operationId = 'avatar-' + String(new Date().getTime());
    config.onOperationEvent(operationId, 'started');
    try {
      let result = await this.generate(mode, sourceImage, providerSourceImage, config.read());
      config.onOperationEvent(operationId, 'completed');
      return result;
    } catch (e) {
      config.onOperationEvent(operationId, 'failed');
      throw e as Error;
    }
  }
}
