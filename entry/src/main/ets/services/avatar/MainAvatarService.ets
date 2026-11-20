import { DataManagerFacade } from '../../datamanager/DataManagerFacade';
import { AvatarGenerationMode, AvatarGenerateRequest, AvatarHomeViewModel, AvatarProviderConfig } from '../../datamanager/avatar/AvatarTypes';

export class MainAvatarService {
  private readonly facade: DataManagerFacade;
  constructor(facade: DataManagerFacade) { this.facade = facade; }
  saveReferencePhoto(sourceImage: string): Promise<AvatarHomeViewModel> {
    return this.facade.saveAvatarReferencePhoto(sourceImage);
  }
  async generate(mode: AvatarGenerationMode, sourceImage: string, providerSourceImage: string,
    config: AvatarProviderConfig): Promise<AvatarHomeViewModel> {
    let request: AvatarGenerateRequest = this.facade.buildAvatarGenerateRequest(
      mode, providerSourceImage, new Date().toISOString(), sourceImage);
    return await this.facade.generateAvatar(config, request);
  }
}
