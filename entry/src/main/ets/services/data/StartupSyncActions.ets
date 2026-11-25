import { StartupSyncSettingViewModel } from './StartupSyncSettingViewModel';

export interface StartupSyncActionBindings {
  filesDir: () => string;
  updateMessage: (message: string) => void;
  failure: () => void;
}

export class StartupSyncActions {
  private readonly setting: StartupSyncSettingViewModel;
  private readonly bindings: StartupSyncActionBindings;
  constructor(setting: StartupSyncSettingViewModel, bindings: StartupSyncActionBindings) {
    this.setting = setting; this.bindings = bindings;
  }
  disable(): void {
    try {
      this.setting.disable(this.bindings.filesDir());
      this.bindings.updateMessage('已关闭每日自动更新，当前项完成后停止。可到“我的 → 数据采集 → 每日自动更新”重新开启。');
    } catch (_error) { this.bindings.failure(); }
  }
}
