import { AvatarDataPort } from '../../ports/data/AvatarDataPort';
import { AvatarGenerateRequest, AvatarGenerationMode, AvatarHomeViewModel,
  AvatarProviderConfig } from '../../datamanager/avatar/AvatarTypes';
import { MainDataManagerService } from '../../services/data/MainDataManagerService';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';

export class AvatarDataAdapter extends AvatarDataPort {
  private readonly dataManager: MainDataManagerService;
  constructor(dataManager: MainDataManagerService) { super(); this.dataManager = dataManager; }
  recoverCancelledGeneration(): boolean { return this.dataManager.recoverCancelledAvatarGeneration(); }

  saveReferencePhoto(sourceImage: string, canCommit?: () => boolean): Promise<AvatarHomeViewModel> {
    return this.dataManager.saveAvatarReferencePhoto(sourceImage, canCommit);
  }

  buildRequest(mode: AvatarGenerationMode, providerSourceImage: string, generatedAt: string,
    sourceImage: string): AvatarGenerateRequest {
    return this.dataManager.buildAvatarGenerateRequest(mode, providerSourceImage, generatedAt, sourceImage);
  }

  generate(config: AvatarProviderConfig, request: AvatarGenerateRequest,
    cancellation?: ManagedCancellationToken, resources?: ManagedResourceRegistry): Promise<AvatarHomeViewModel> {
    return this.dataManager.generateAvatar(config, request, cancellation, resources);
  }
}
