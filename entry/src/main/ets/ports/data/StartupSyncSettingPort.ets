export interface StartupSyncSettingPort {
  readEnabled(filesDir: string): boolean;
  writeEnabled(filesDir: string, enabled: boolean): void;
  publishEnabled(enabled: boolean): void;
}
