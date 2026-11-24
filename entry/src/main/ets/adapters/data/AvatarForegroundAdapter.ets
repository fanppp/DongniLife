import { AvatarForegroundPort } from '../../ports/data/AvatarForegroundPort';
import { AvatarHomeViewModel, AvatarVersionViewModel } from '../../domain/avatar/AvatarTypes';
import { MainDataManagerService } from '../../services/data/MainDataManagerService';

export class AvatarForegroundAdapter extends AvatarForegroundPort {
  private readonly data: MainDataManagerService;
  constructor(data: MainDataManagerService) { super(); this.data = data; }
  isReady(): boolean { return this.data.isReady(); }
  ensureForeground(): Promise<AvatarHomeViewModel> { return this.data.ensureCurrentAvatarForeground(); }
  versions(): AvatarVersionViewModel[] { return this.data.listAvatarVersions(); }
}
