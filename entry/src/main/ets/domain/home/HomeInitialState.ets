import { HomeDomainViewModel, HomeProfileViewModel } from './HomeModels';
import { createEmptyAvatarHomeViewModel } from '../avatar/AvatarTypes';

export function defaultHomeDomains(): HomeDomainViewModel[] {
  let eat: HomeDomainViewModel = { domain: 'eat', icon: 'Eat', title: '吃', desc: '暂无数据', fullDesc: '暂无数据', claims: [], color: '#39C2A2', eventCount: 0 };
  let wear: HomeDomainViewModel = { domain: 'wear', icon: 'Wear', title: '穿', desc: '暂无数据', fullDesc: '暂无数据', claims: [], color: '#7669FF', eventCount: 0 };
  let live: HomeDomainViewModel = { domain: 'live', icon: 'Live', title: '住', desc: '暂无数据', fullDesc: '暂无数据', claims: [], color: '#FF963D', eventCount: 0 };
  let travel: HomeDomainViewModel = { domain: 'travel', icon: 'Go', title: '行', desc: '暂无数据', fullDesc: '暂无数据', claims: [], color: '#4B9BFF', eventCount: 0 };
  return [eat, wear, live, travel];
}

export function createEmptyHomeProfileViewModel(): HomeProfileViewModel {
  let avatar = createEmptyAvatarHomeViewModel();
  return {
    avatarUri: avatar.avatarUri,
    avatarForegroundUri: avatar.avatarForegroundUri,
    avatarMessageForegroundUri: avatar.avatarMessageForegroundUri,
    avatarReferencePhotoUri: avatar.avatarReferencePhotoUri,
    avatarStatus: avatar.avatarStatus,
    avatarUpdatedLabel: avatar.avatarUpdatedLabel,
    avatarActionLabel: avatar.avatarActionLabel,
    avatarVersionId: avatar.avatarVersionId,
    updatedLabel: '暂无画像', completeness: 0, totalEvents: 0,
    domains: defaultHomeDomains(), recommendations: [], empty: true
  };
}
