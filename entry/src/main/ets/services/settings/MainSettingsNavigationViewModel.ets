export interface SettingsNavigationSnapshot {
  tab: number;
  section: number;
  scrollTarget: number;
  handled: boolean;
}
export interface SettingsSelectionSnapshot { section: number; scrollTarget: number; }

export class MainSettingsNavigationViewModel {
  private originTab: number = -1;
  private entrySection: number = -1;
  private scrollTarget: number = 0;
  private section: number = -1;
  private readonly isSelected: (section: number) => boolean;
  private readonly parentSection: (section: number) => number;
  private readonly mineTab: number;

  constructor(isSelected: (section: number) => boolean, parentSection: (section: number) => number,
    mineTab: number) {
    this.isSelected = isSelected;
    this.parentSection = parentSection;
    this.mineTab = mineTab;
  }

  open(section: number, origin: number, scrollTarget: number): SettingsNavigationSnapshot {
    this.originTab = origin;
    this.entrySection = section;
    this.section = section;
    this.scrollTarget = scrollTarget;
    return { tab: this.mineTab, section: section, scrollTarget: scrollTarget, handled: true };
  }

  clearOrigin(): void { this.originTab = -1; this.entrySection = -1; this.scrollTarget = 0; }
  selectSection(section: number): SettingsSelectionSnapshot { this.section = section; return this.viewSnapshot(); }
  setScrollTarget(target: number): SettingsSelectionSnapshot { this.scrollTarget = target; return this.viewSnapshot(); }
  viewSnapshot(): SettingsSelectionSnapshot { return { section: this.section, scrollTarget: this.scrollTarget }; }

  back(tab: number): SettingsNavigationSnapshot {
    let section = this.section;
    if (tab !== this.mineTab || !this.isSelected(section)) {
      return { tab: tab, section: section, scrollTarget: this.scrollTarget, handled: false };
    }
    if (this.originTab >= 0 && section === this.entrySection) {
      let origin = this.originTab;
      this.clearOrigin();
      this.section = -1;
      return { tab: origin, section: -1, scrollTarget: this.scrollTarget, handled: true };
    }
    let parent = this.parentSection(section);
    if (parent === -1) this.clearOrigin();
    this.section = parent;
    return { tab: tab, section: parent, scrollTarget: this.scrollTarget, handled: true };
  }
}
