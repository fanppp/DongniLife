import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { parseJsonCompat, stringifyJsonCompat } from './JsonCompat';

const PROFILE_PREFERENCES_NAME: string = 'user_profile_settings';
const PROFILE_STORAGE_KEY: string = 'userProfileJson';

// 地图选点结果：文本地址 + 高德坐标系经纬度，用于后续精准推荐。
export interface UserProfilePlace {
  text: string;
  latitude: number;
  longitude: number;
}

// 用户主动填写的补齐资料卡。所有字段均为选填，
// 编辑框失焦（收起键盘）即自动保存。
export interface UserProfile {
  name: string;
  age: string;
  hometown: string;
  homePlace: UserProfilePlace;
  occupation: string;
  workPlace: UserProfilePlace;
  hobbies: string;
  personality: string;
  oneLineIntro: string;
}

export function createEmptyUserProfilePlace(): UserProfilePlace {
  return { text: '', latitude: 0, longitude: 0 };
}

export function createEmptyUserProfile(): UserProfile {
  return {
    name: '',
    age: '',
    hometown: '',
    homePlace: createEmptyUserProfilePlace(),
    occupation: '',
    workPlace: createEmptyUserProfilePlace(),
    hobbies: '',
    personality: '',
    oneLineIntro: ''
  };
}

export function userProfilePlaceHasCoordinate(place: UserProfilePlace): boolean {
  return place.latitude !== 0 || place.longitude !== 0;
}

export function userProfileFilledCount(profile: UserProfile): number {
  let count = 0;
  if (profile.name.trim().length > 0) { count += 1; }
  if (profile.age.trim().length > 0) { count += 1; }
  if (profile.hometown.trim().length > 0) { count += 1; }
  if (profile.homePlace.text.trim().length > 0) { count += 1; }
  if (profile.occupation.trim().length > 0) { count += 1; }
  if (profile.workPlace.text.trim().length > 0) { count += 1; }
  if (profile.hobbies.trim().length > 0) { count += 1; }
  if (profile.personality.trim().length > 0) { count += 1; }
  if (profile.oneLineIntro.trim().length > 0) { count += 1; }
  return count;
}

export class UserProfileStore {
  static load(context: common.Context): UserProfile {
    let profile = createEmptyUserProfile();
    try {
      let store = preferences.getPreferencesSync(context, { name: PROFILE_PREFERENCES_NAME });
      let raw = store.getSync(PROFILE_STORAGE_KEY, '') as string;
      if (raw.length > 0) {
        let parsed = parseJsonCompat(raw) as Record<string, Object>;
        profile.name = userProfileStringField(parsed, 'name');
        profile.age = userProfileStringField(parsed, 'age');
        profile.hometown = userProfileStringField(parsed, 'hometown');
        profile.occupation = userProfileStringField(parsed, 'occupation');
        profile.hobbies = userProfileStringField(parsed, 'hobbies');
        profile.personality = userProfileStringField(parsed, 'personality');
        profile.oneLineIntro = userProfileStringField(parsed, 'oneLineIntro');
        profile.homePlace = userProfilePlaceField(parsed, 'homePlace', 'currentAddress');
        profile.workPlace = userProfilePlaceField(parsed, 'workPlace', 'workAddress');
      }
    } catch (e) {
      // 读取失败时返回空资料，避免页面崩溃。
    }
    return profile;
  }

  static save(context: common.Context, profile: UserProfile): void {
    let store = preferences.getPreferencesSync(context, { name: PROFILE_PREFERENCES_NAME });
    store.putSync(PROFILE_STORAGE_KEY, stringifyJsonCompat(profile));
    store.flushSync();
  }
}

function userProfileStringField(parsed: Record<string, Object>, key: string): string {
  let value = parsed[key];
  return typeof value === 'string' ? value : '';
}

// legacyKey 兼容旧版本纯文本地址字段（无经纬度）。
function userProfilePlaceField(parsed: Record<string, Object>, key: string, legacyKey: string): UserProfilePlace {
  let value = parsed[key];
  if (value !== undefined && value !== null && typeof value === 'object') {
    let place = value as Record<string, Object>;
    let latitude = Number(place['latitude']);
    let longitude = Number(place['longitude']);
    return {
      text: typeof place['text'] === 'string' ? place['text'] as string : '',
      latitude: isNaN(latitude) ? 0 : latitude,
      longitude: isNaN(longitude) ? 0 : longitude
    };
  }
  return { text: userProfileStringField(parsed, legacyKey), latitude: 0, longitude: 0 };
}
