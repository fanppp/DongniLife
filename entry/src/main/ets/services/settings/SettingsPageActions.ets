import { MainSettingsNavigationViewModel, SettingsNavigationSnapshot, SettingsSelectionSnapshot } from './MainSettingsNavigationViewModel';

export class SettingsPageActions {
  private readonly navigation: MainSettingsNavigationViewModel;
  constructor(navigation: MainSettingsNavigationViewModel) { this.navigation = navigation; }
  open(section: number, origin: number, scrollTarget: number): SettingsNavigationSnapshot {
    return this.navigation.open(section, origin, scrollTarget);
  }
  clearOrigin(): SettingsSelectionSnapshot { this.navigation.clearOrigin(); return this.navigation.viewSnapshot(); }
  back(tab: number): SettingsNavigationSnapshot { return this.navigation.back(tab); }
  select(section: number): SettingsSelectionSnapshot { return this.navigation.selectSection(section); }
  scrollTarget(target: number): SettingsSelectionSnapshot { return this.navigation.setScrollTarget(target); }
}
