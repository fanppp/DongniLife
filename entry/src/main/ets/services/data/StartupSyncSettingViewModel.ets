import { StartupSyncSettingPort } from '../../ports/data/StartupSyncSettingPort';

export class StartupSyncSettingViewModel {
  private readonly settings: StartupSyncSettingPort;
  constructor(settings: StartupSyncSettingPort) { this.settings = settings; }
  refresh(filesDir: string): void { this.settings.publishEnabled(this.settings.readEnabled(filesDir)); }
  disable(filesDir: string): void {
    this.settings.writeEnabled(filesDir, false);
    this.settings.publishEnabled(false);
  }
}
