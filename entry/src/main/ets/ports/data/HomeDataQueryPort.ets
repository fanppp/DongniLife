import { IndexedEvent } from '../../domain/data/IndexedEvent';
import { CollectionViewModel, QueryOptions } from '../../domain/collection/CollectionModels';
import { HomeProfileViewModel } from '../../domain/home/HomeModels';
import { AvatarVersionViewModel } from '../../domain/avatar/AvatarTypes';

export interface HomeDataProjection {
  home: HomeProfileViewModel;
  collections: CollectionViewModel[];
  avatarVersions: AvatarVersionViewModel[];
}

export interface HomeDataQueryPort {
  loadHomeProjection(): HomeDataProjection | null;
  loadHomeProfile(): HomeProfileViewModel | null;
  setRecommendationCompleted(id: string, completed: boolean): HomeProfileViewModel | null;
  queryEvents(options: QueryOptions): IndexedEvent[] | null;
}
