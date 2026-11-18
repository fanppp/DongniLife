import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { parseJsonCompat, stringifyJsonCompat } from './JsonCompat';

const PROFILE_PREFERENCES_NAME: string = 'user_profile_settings';
const PROFILE_STORAGE_KEY: string = 'userProfileJson';

// 用户主动填写的补齐资料卡。所有字段均为选填，
// 第一版只做存储与回看编辑，暂不注入聊天/推荐上下文。
export interface UserProfile {
  name: string;
  age: string;
  hometown: string;
  currentAddress: string;
  occupation: string;
  workAddress: string;
  hobbies: string;
  personality: string;
  oneLineIntro: string;
}

export function createEmptyUserProfile(): UserProfile {
  return {
    name: '',
    age: '',
    hometown: '',
    currentAddress: '',
    occupation: '',
    workAddress: '',
    hobbies: '',
    personality: '',
    oneLineIntro: ''
  };
}

export function userProfileFilledCount(profile: UserProfile): number {
  let count = 0;
  if (profile.name.trim().length > 0) { count += 1; }
  if (profile.age.trim().length > 0) { count += 1; }
  if (profile.hometown.trim().length > 0) { count += 1; }
  if (profile.currentAddress.trim().length > 0) { count += 1; }
  if (profile.occupation.trim().length > 0) { count += 1; }
  if (profile.workAddress.trim().length > 0) { count += 1; }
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
        profile.currentAddress = userProfileStringField(parsed, 'currentAddress');
        profile.occupation = userProfileStringField(parsed, 'occupation');
        profile.workAddress = userProfileStringField(parsed, 'workAddress');
        profile.hobbies = userProfileStringField(parsed, 'hobbies');
        profile.personality = userProfileStringField(parsed, 'personality');
        profile.oneLineIntro = userProfileStringField(parsed, 'oneLineIntro');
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
