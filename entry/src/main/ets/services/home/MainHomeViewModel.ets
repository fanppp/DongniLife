import { MainDataManagerService } from '../data/MainDataManagerService';
import { CollectionViewModel, HomeProfileViewModel } from '../../datamanager/DataManagerTypes';
import { AvatarVersionViewModel } from '../../datamanager/avatar/AvatarTypes';

export interface MainHomeProjection {
  home: HomeProfileViewModel;
  collections: CollectionViewModel[];
  avatarVersions: AvatarVersionViewModel[];
}

export class MainHomeViewModel {
  private readonly dataManager: MainDataManagerService;
  constructor(dataManager: MainDataManagerService) { this.dataManager = dataManager; }
  load(): MainHomeProjection | null {
    if (!this.dataManager.isReady()) return null;
    let presentation = this.dataManager.loadPresentationSnapshot();
    return { home: presentation.home, collections: presentation.collections,
      avatarVersions: this.dataManager.listAvatarVersions() };
  }
}
