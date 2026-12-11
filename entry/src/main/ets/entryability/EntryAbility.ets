import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { AppTheme } from '../utils/AppTheme';
import { clearPageStatusBarContext, refreshPageStatusBarAppearance } from '../utils/PageStatusBar';
import { AppLogger } from '../utils/AppLogger';
import { DebugSettings } from '../utils/DebugSettings';
import { HuaweiAccountSession } from '../utils/HuaweiAccountSession';
import { personalIntelligenceSession } from '../intelligence/IntelligenceSession';
import { window } from '@kit.ArkUI';
import { ProfileShareLaunchBridge } from '../utils/ProfileKnockShareService';
import { ShareImageBridge } from '../utils/ShareImageBridge';
import { DesktopCardBridge } from '../adapters/card/DesktopCardBridge';
import { COLLECTION_REMINDER_READY_KEY, CollectionReminderService } from '../utils/CollectionReminderService';

// 应用主 Ability：加载 Index 页面，并维护采集提醒窗口的就绪状态。
// 懂你 Life 第一版不包含 GUI 自动化，因此没有后台浮窗/截图隐藏窗口逻辑。
export default class EntryAbility extends UIAbility {
  private reminderMainWindow: window.Window | null = null;
  private reminderAbilityForeground: boolean = false;
  private reminderWindowCallback: ((event: window.WindowEventType) => void) | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    try { DebugSettings.initialize(this.context); } catch (e) {
      // A settings failure keeps logging off; the settings page can retry.
      AppLogger.errorCause('Debug', 'Cannot initialize Debug settings', e as Error);
    }
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      AppLogger.error('Ability', 'Failed to set colorMode. Cause: ' + JSON.stringify(err));
    }
    AppTheme.syncSystemMode(this.context);
    AppStorage.setOrCreate(COLLECTION_REMINDER_READY_KEY, false);
    AppStorage.setOrCreate('collectionReminderActiveBatch', false);
    try {
      CollectionReminderService.initialize(this.context);
      CollectionReminderService.enqueueWant(want);
    } catch (e) { AppLogger.errorCause('CollectionReminder', 'Reminder launch initialization failed', e as Error); }
    AppLogger.info('Ability', 'Ability onCreate launchReason=' + String(launchParam.launchReason) +
      ', want=' + this.wantBrief(want));
    ProfileShareLaunchBridge.enqueueWant(want, this.isProfileShareRelatedWant(want, launchParam));
    ShareImageBridge.enqueueWant(want);
    DesktopCardBridge.enqueueWant(want);
  }

  onDestroy(): void {
    personalIntelligenceSession.invalidate();
    this.releaseReminderWindow();
    clearPageStatusBarContext();
    AppLogger.info('Ability', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    AppLogger.info('Ability', 'Ability onWindowStageCreate');
    // The ordinary main window is not displayed above the secure lock screen. Wait for it to be visible and focused.
    try {
      this.reminderMainWindow = windowStage.getMainWindowSync();
      this.reminderWindowCallback = (event: window.WindowEventType): void => {
        if (event === window.WindowEventType.WINDOW_INACTIVE || event === window.WindowEventType.WINDOW_HIDDEN) {
          AppStorage.setOrCreate(COLLECTION_REMINDER_READY_KEY, false);
        } else { this.syncReminderWindowReady(); }
      };
      this.reminderMainWindow.on('windowEvent', this.reminderWindowCallback);
    } catch (e) { AppLogger.errorCause('CollectionReminder', 'Window readiness subscription failed', e as Error); }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        AppLogger.error('Ability', 'Failed to load the content. Cause: ' + JSON.stringify(err));
        return;
      }
      AppLogger.info('Ability', 'Succeeded in loading the content.');
      this.syncReminderWindowReady();
    });
  }

  onWindowStageDestroy(): void {
    this.releaseReminderWindow();
    clearPageStatusBarContext();
    AppLogger.info('Ability', 'Ability onWindowStageDestroy');
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppLogger.info('Ability', 'Ability onNewWant launchReason=' + String(launchParam.launchReason) +
      ', want=' + this.wantBrief(want));
    ProfileShareLaunchBridge.enqueueWant(want, this.isProfileShareRelatedWant(want, launchParam));
    ShareImageBridge.enqueueWant(want);
    DesktopCardBridge.enqueueWant(want);
    try { CollectionReminderService.enqueueWant(want); }
    catch (e) { AppLogger.errorCause('CollectionReminder', 'Reminder Want rejected', e as Error); }
    this.syncReminderWindowReady();
  }

  private syncReminderWindowReady(): void {
    let ready = false;
    try {
      ready = this.reminderAbilityForeground && this.reminderMainWindow !== null && this.reminderMainWindow.isWindowShowing() &&
        this.reminderMainWindow.isFocused();
    } catch (e) { AppLogger.warnCause('CollectionReminder', 'Window readiness unavailable', e as Error); }
    AppStorage.setOrCreate(COLLECTION_REMINDER_READY_KEY, ready);
  }

  private releaseReminderWindow(): void {
    if (this.reminderMainWindow !== null && this.reminderWindowCallback !== null) {
      try { this.reminderMainWindow.off('windowEvent', this.reminderWindowCallback); }
      catch (e) { AppLogger.warnCause('CollectionReminder', 'Window listener cleanup failed', e as Error); }
    }
    this.reminderMainWindow = null;
    this.reminderWindowCallback = null;
    AppStorage.setOrCreate(COLLECTION_REMINDER_READY_KEY, false);
  }

  private isProfileShareRelatedWant(want: Want, launchParam: AbilityConstant.LaunchParam): boolean {
    return launchParam.launchReason === AbilityConstant.LaunchReason.SHARE ||
    ProfileShareLaunchBridge.isProfileShareLaunchWant(want) ||
    ProfileShareLaunchBridge.isProfileFileOpenWant(want);
  }

  private wantBrief(want: Want): string {
    let parameterKeys = '';
    if (want.parameters !== undefined) {
      parameterKeys = Object.keys(want.parameters).join(',');
    }
    return 'action=' + String(want.action) +
      ', type=' + String(want.type) +
      ', uri=' + String(want.uri) +
      ', parameters=' + parameterKeys;
  }

  onForeground(): void {
    this.reminderAbilityForeground = true;
    AppTheme.syncSystemMode(this.context);
    refreshPageStatusBarAppearance();
    AppLogger.info('Ability', 'Ability onForeground');
    this.syncReminderWindowReady();
    CollectionReminderService.refresh().catch((e: Error): void => {
      AppLogger.errorCause('CollectionReminder', 'Foreground reminder refresh failed', e);
    });
    AppStorage.setOrCreate('appForegroundEpoch', (AppStorage.get<number>('appForegroundEpoch') || 0) + 1);
    HuaweiAccountSession.refresh(this.context).catch((): void => {
      AppLogger.warn('HuaweiAccount', 'foreground session restore unavailable');
    });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    AppTheme.syncSystemMode(this.context, newConfig);
    refreshPageStatusBarAppearance();
  }

  onBackground(): void {
    this.reminderAbilityForeground = false;
    AppStorage.setOrCreate(COLLECTION_REMINDER_READY_KEY, false);
    AppLogger.info('Ability', 'Ability onBackground');
  }
}
