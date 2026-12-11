import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';

// 手机能力运行所需的宿主环境；由页面层提供，组合根在创建能力时注入。
// ArkTS 不支持结构类型，因此引擎与能力入口统一使用这一个接口类型。
export interface MobileCapabilityBindings {
  context: () => common.UIAbilityContext;
  uiContext: () => UIContext;
  filesDir: () => string;
  ensureLogin: () => boolean;
  log: (message: string) => void;
  approve: (response: string) => Promise<boolean>;
}
