import { AvatarHomeViewModel, AvatarVersionViewModel } from '../../domain/avatar/AvatarTypes';

export abstract class AvatarForegroundPort {
  abstract isReady(): boolean;
  abstract ensureForeground(): Promise<AvatarHomeViewModel>;
  abstract versions(): AvatarVersionViewModel[];
}
