import { AvatarGenerateRequest, AvatarGenerationMode, AvatarHomeViewModel,
  AvatarProviderConfig } from '../../domain/avatar/AvatarTypes';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';

export abstract class AvatarDataPort {
  abstract recoverCancelledGeneration(): boolean;
  abstract saveReferencePhoto(sourceImage: string, canCommit?: () => boolean): Promise<AvatarHomeViewModel>;
  abstract buildRequest(mode: AvatarGenerationMode, providerSourceImage: string, generatedAt: string,
    sourceImage: string): AvatarGenerateRequest;
  abstract generate(config: AvatarProviderConfig, request: AvatarGenerateRequest,
    cancellation?: ManagedCancellationToken, resources?: ManagedResourceRegistry): Promise<AvatarHomeViewModel>;
}
