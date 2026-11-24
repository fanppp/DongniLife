import { AvatarHomeViewModel } from '../avatar/AvatarTypes';
import { CollectionImageViewModel } from '../collection/CollectionModels';

export interface HomeDomainViewModel {
  domain: string; icon: string; title: string; desc: string; fullDesc: string; claims: string[];
  color: string; eventCount: number;
}
export interface HomeRecommendationViewModel {
  calendarStart?: number; calendarEnd?: number; calendarAllDay?: boolean; calendarLocation?: string;
  id: string; domain: string; tag: string; title: string; desc: string; meta: string; color: string;
  imageRefs: CollectionImageViewModel[]; thumbnailUri: string; sourceEventIds: string[];
  detail: string; agentTask: string; completed: boolean;
}
export interface HomeProfileViewModel extends AvatarHomeViewModel {
  calendarEnabled?: boolean; calendarError?: string; mailReminder?: HomeRecommendationViewModel; mailPreview?: string[];
  updatedLabel: string; completeness: number; totalEvents: number; domains: HomeDomainViewModel[];
  recommendations: HomeRecommendationViewModel[]; empty: boolean;
}
