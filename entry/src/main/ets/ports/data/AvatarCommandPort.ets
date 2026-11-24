import { AvatarGenerationMode, AvatarHomeViewModel } from '../../domain/avatar/AvatarTypes';
import { AvatarConfigPort } from './AvatarConfigPort';

export abstract class AvatarCommandPort {
  abstract cancel(): void;
  abstract settlePrevious(): Promise<boolean>;
  abstract saveReferencePhoto(sourceImage: string): Promise<AvatarHomeViewModel>;
  abstract generateFromPort(mode: AvatarGenerationMode, sourceImage: string, providerSourceImage: string,
    config: AvatarConfigPort): Promise<AvatarHomeViewModel>;
}
