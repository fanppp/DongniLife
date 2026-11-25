import { MainHomeViewModel } from './MainHomeViewModel';
import { MainDataLifecyclePort } from '../../ports/data/MainDataLifecyclePort';
import { HomeDataProjection } from '../../ports/data/HomeDataQueryPort';
import { AvatarForegroundViewModel } from '../avatar/AvatarForegroundViewModel';
import { AvatarHomeViewModel, AvatarVersionViewModel } from '../../domain/avatar/AvatarTypes';

export interface HomeDataPageActionBindings {
  filesDir: () => string;
  publish: (projection: HomeDataProjection) => void;
  applyAvatar: (avatar: AvatarHomeViewModel, versions: AvatarVersionViewModel[]) => void;
  warn: (message: string) => void;
  info: (message: string) => void;
}
export interface HomeDataInitializerPort {
  initializeDataManager: (data: MainDataLifecyclePort, filesDir: string) => void;
}

export class HomeDataPageActions {
  private readonly data: MainDataLifecyclePort;
  private readonly dependencies: HomeDataInitializerPort;
  private readonly home: MainHomeViewModel;
  private readonly foreground: AvatarForegroundViewModel;
  private readonly bindings: HomeDataPageActionBindings;
  constructor(data: MainDataLifecyclePort, dependencies: HomeDataInitializerPort, home: MainHomeViewModel,
    foreground: AvatarForegroundViewModel, bindings: HomeDataPageActionBindings) {
    this.data = data; this.dependencies = dependencies; this.home = home; this.foreground = foreground; this.bindings = bindings;
  }
  initialize(): void {
    let filesDir = this.bindings.filesDir();
    if (filesDir.length === 0) { this.bindings.warn('initDataManager skipped: filesDir is empty'); return; }
    this.dependencies.initializeDataManager(this.data, filesDir);
    this.reload();
  }
  reload(): void {
    let projection = this.home.load();
    if (projection === null) { this.bindings.warn('reloadDataManagerViewModels skipped: facade is null'); return; }
    this.bindings.publish(projection);
    let profile = projection.home;
    this.foreground.ensure(profile.avatarVersionId, profile.avatarForegroundUri, profile.avatarMessageForegroundUri,
      (): boolean => this.bindings.filesDir().length > 0,
      (avatar: AvatarHomeViewModel, versions: AvatarVersionViewModel[]): void => this.bindings.applyAvatar(avatar, versions),
      (error: Error): void => this.bindings.warn('ensure avatar foreground failed: ' + error.message));
    this.bindings.info('reloadDataManagerViewModels done');
  }
}
