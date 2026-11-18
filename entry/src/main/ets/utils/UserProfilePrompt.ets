import { common } from '@kit.AbilityKit';
import {
  USER_PROFILE_FIELDS,
  UserProfileFieldDef,
  UserProfileStore,
  UserProfileValue,
  UserProfileValues,
  userProfileValueHasCoordinate
} from './UserProfileStore';

// 用户主动填写资料的 system prompt 可变区，供所有模型调用入口复用。
// 内容完全由 USER_PROFILE_FIELDS 定义驱动，新增字段无需改这里。
const USER_PROFILE_PROMPT_CACHE_KEY: string = 'userBasicProfilePromptBlock';

// 实时构建：适用于持有 Context 的入口（聊天页、Agent Ability）。
export function buildUserProfilePromptBlock(context: common.Context): string {
  return userProfileValuesToPromptBlock(UserProfileStore.load(context));
}

// 发布到 AppStorage：供无 Context 的后台管线（如首页推荐）读取缓存。
export function publishUserProfilePromptBlock(context: common.Context): void {
  AppStorage.setOrCreate(USER_PROFILE_PROMPT_CACHE_KEY, buildUserProfilePromptBlock(context));
}

export function cachedUserProfilePromptBlock(): string {
  let block = AppStorage.get<string>(USER_PROFILE_PROMPT_CACHE_KEY);
  return block === undefined ? '' : block;
}

export function userProfileValuesToPromptBlock(values: UserProfileValues): string {
  let lines: string[] = [];
  USER_PROFILE_FIELDS.forEach((field: UserProfileFieldDef) => {
    let value: UserProfileValue | undefined = values[field.key];
    if (value === undefined || value.text.trim().length === 0) { return; }
    let text = value.text.trim();
    if (field.place && userProfileValueHasCoordinate(value)) {
      text += '（经纬度 ' + value.latitude.toFixed(6) + ', ' + value.longitude.toFixed(6) + '）';
    }
    lines.push(field.label + '：' + text);
  });
  if (lines.length === 0) { return ''; }
  return '以下是用户主动填写的个人资料，均为用户明确提供，可信度最高；推荐、规划和回答时优先参考，缺失字段不要臆测。\n\n' +
    '<user_basic_profile>\n' + lines.join('\n') + '\n</user_basic_profile>';
}
