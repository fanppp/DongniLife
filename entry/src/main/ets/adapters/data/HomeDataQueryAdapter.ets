import { HomeDataProjection, HomeDataQueryPort } from '../../ports/data/HomeDataQueryPort';
import { MainDataManagerService } from '../../services/data/MainDataManagerService';
import { HomeProfileViewModel, IndexedEvent, QueryOptions } from '../../datamanager/DataManagerTypes';

export class HomeDataQueryAdapter implements HomeDataQueryPort {
  private readonly dataManager: MainDataManagerService;

  constructor(dataManager: MainDataManagerService) { this.dataManager = dataManager; }

  loadHomeProjection(): HomeDataProjection | null {
    if (!this.dataManager.isReady()) return null;
    let presentation = this.dataManager.loadPresentationSnapshot();
    return { home: presentation.home, collections: presentation.collections,
      avatarVersions: this.dataManager.listAvatarVersions() };
  }

  loadHomeProfile(): HomeProfileViewModel | null {
    return this.dataManager.isReady() ? this.dataManager.loadHomeViewModel() : null;
  }

  setRecommendationCompleted(id: string, completed: boolean): HomeProfileViewModel | null {
    if (!this.dataManager.isReady() || !this.dataManager.setHomeRecommendationCompleted(id, completed)) return null;
    return this.dataManager.loadHomeViewModel();
  }

  queryEvents(options: QueryOptions): IndexedEvent[] | null {
    return this.dataManager.isReady() ? this.dataManager.queryIndexedEvents(options).events : null;
  }
}
