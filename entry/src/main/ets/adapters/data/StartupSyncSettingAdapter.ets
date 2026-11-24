import { SourceSyncPort } from '../../ports/data/SourceSyncPort';
import { STARTUP_SOURCE_SYNC_ENABLED_KEY } from '../../ports/data/StartupSyncPort';
import { StartupSyncSettingPort } from '../../ports/data/StartupSyncSettingPort';

export class StartupSyncSettingAdapter implements StartupSyncSettingPort {
  private readonly sources: SourceSyncPort;
  constructor(sources: SourceSyncPort) { this.sources = sources; }
  readEnabled(filesDir: string): boolean { return this.sources.startupScheduler(filesDir).isEnabled(); }
  writeEnabled(filesDir: string, enabled: boolean): void { this.sources.startupScheduler(filesDir).setEnabled(enabled); }
  publishEnabled(enabled: boolean): void { AppStorage.setOrCreate(STARTUP_SOURCE_SYNC_ENABLED_KEY, enabled); }
}
