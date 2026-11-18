import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { parseJsonCompat, stringifyJsonCompat } from './JsonCompat';

const PROFILE_PREFERENCES_NAME: string = 'user_profile_settings';
const PROFILE_STORAGE_KEY: string = 'userProfileJson';

// 资料字段值：text 为显示文本；place 类字段带高德坐标经纬度（用于精准推荐）。
export interface UserProfileValue {
  text: string;
  latitude: number;
  longitude: number;
}

// 字段元数据：新增资料字段只需要在这里加一条定义，
// 存储、补齐资料页表单、system prompt 可变区全部按此列表驱动。
export interface UserProfileFieldDef {
  key: string;
  label: string;
  placeholder: string;
  group: string;
  multiline: boolean;
  place: boolean;
}

export const USER_PROFILE_GROUPS: string[] = ['基本信息', '工作与学习', '更多关于我'];

export const USER_PROFILE_FIELDS: UserProfileFieldDef[] = [
  { key: 'name', label: '姓名', placeholder: '怎么称呼你？', group: '基本信息', multiline: false, place: false },
  { key: 'age', label: '年龄', placeholder: '例如：28 或 25-30', group: '基本信息', multiline: false, place: false },
  { key: 'hometown', label: '籍贯', placeholder: '例如：江苏南京', group: '基本信息', multiline: false, place: false },
  { key: 'homePlace', label: '家的地址', placeholder: '搜索地点，如：华为坂田基地', group: '基本信息', multiline: false, place: true },
  { key: 'occupation', label: '职业', placeholder: '例如：软件工程师', group: '工作与学习', multiline: false, place: false },
  { key: 'workPlace', label: '工作/学习地址', placeholder: '搜索地点，如：深圳湾科技生态园', group: '工作与学习', multiline: false, place: true },
  { key: 'hobbies', label: '爱好', placeholder: '例如：跑步、摄影、做饭', group: '更多关于我', multiline: true, place: false },
  { key: 'personality', label: '人格', placeholder: '例如：INTJ，或“外向、喜欢尝试新事物”', group: '更多关于我', multiline: true, place: false },
  { key: 'oneLineIntro', label: '一句话介绍自己', placeholder: '例如：想把生活过得更有节奏的打工人', group: '更多关于我', multiline: true, place: false }
];

export type UserProfileValues = Record<string, UserProfileValue>;

export function createEmptyUserProfileValue(): UserProfileValue {
  return { text: '', latitude: 0, longitude: 0 };
}

export function createEmptyUserProfileValues(): UserProfileValues {
  let values: UserProfileValues = {};
  USER_PROFILE_FIELDS.forEach((field: UserProfileFieldDef) => {
    values[field.key] = createEmptyUserProfileValue();
  });
  return values;
}

export function userProfileValueHasCoordinate(value: UserProfileValue): boolean {
  return value.latitude !== 0 || value.longitude !== 0;
}

export function userProfileFilledCount(values: UserProfileValues): number {
  let count = 0;
  USER_PROFILE_FIELDS.forEach((field: UserProfileFieldDef) => {
    let value = values[field.key];
    if (value !== undefined && value.text.trim().length > 0) { count += 1; }
  });
  return count;
}

// 旧版本字段名 → 新字段名（纯文本地址无坐标）。
const LEGACY_FIELD_KEYS: Record<string, string> = {
  'currentAddress': 'homePlace',
  'workAddress': 'workPlace'
};

export class UserProfileStore {
  static load(context: common.Context): UserProfileValues {
    let values = createEmptyUserProfileValues();
    try {
      let store = preferences.getPreferencesSync(context, { name: PROFILE_PREFERENCES_NAME });
      let raw = store.getSync(PROFILE_STORAGE_KEY, '') as string;
      if (raw.length > 0) {
        let parsed = parseJsonCompat(raw) as Record<string, Object>;
        USER_PROFILE_FIELDS.forEach((field: UserProfileFieldDef) => {
          values[field.key] = UserProfileStore.readValue(parsed, field);
        });
      }
    } catch (e) {
      // 读取失败时返回空资料，避免页面崩溃。
    }
    return values;
  }

  static save(context: common.Context, values: UserProfileValues): void {
    let store = preferences.getPreferencesSync(context, { name: PROFILE_PREFERENCES_NAME });
    store.putSync(PROFILE_STORAGE_KEY, stringifyJsonCompat(values));
    store.flushSync();
  }

  private static readValue(parsed: Record<string, Object>, field: UserProfileFieldDef): UserProfileValue {
    let raw = parsed[field.key];
    if (raw !== undefined && raw !== null && typeof raw === 'object') {
      let record = raw as Record<string, Object>;
      let latitude = Number(record['latitude']);
      let longitude = Number(record['longitude']);
      return {
        text: typeof record['text'] === 'string' ? record['text'] as string : '',
        latitude: isNaN(latitude) ? 0 : latitude,
        longitude: isNaN(longitude) ? 0 : longitude
      };
    }
    // 兼容两个历史版本：旧对象字段名迁移 + 最旧的纯字符串字段。
    if (typeof raw === 'string' && (raw as string).length > 0) {
      return { text: raw as string, latitude: 0, longitude: 0 };
    }
    let legacyKeys = Object.keys(LEGACY_FIELD_KEYS);
    for (let i = 0; i < legacyKeys.length; i++) {
      if (LEGACY_FIELD_KEYS[legacyKeys[i]] !== field.key) { continue; }
      let legacy = parsed[legacyKeys[i]];
      if (typeof legacy === 'string' && (legacy as string).length > 0) {
        return { text: legacy as string, latitude: 0, longitude: 0 };
      }
    }
    return createEmptyUserProfileValue();
  }
}
