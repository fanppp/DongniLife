import { PageResourcePort } from '../../ports/home/PageResourcePort';
import { MainPageLifecycleViewModel } from './MainPageLifecycleViewModel';
import { MainPageLifecycleSnapshot } from './MainPageLifecycleViewModel';
import { MainTabIndex } from '../../domain/home/MainTabIndex';

export interface MainPageTabActions {
  cancelAgent: () => void;
  refreshReadiness: () => void;
  refreshAgents: () => void;
  refreshRecommendations: () => void;
  clearSettingsOrigin: () => void;
  updateWindow: () => void;
}

export interface MainPageForegroundActions {
  visible: () => void;
  share: () => void;
  refreshData: () => void;
  refreshActivities: () => void;
  resumeProgress: () => void;
  openReminder: () => void;
  updateTab: () => void;
  refreshRecommendations: () => void;
  startServices: () => void;
  refreshDate: () => void;
  startDateTimer: () => void;
  offerConsent: () => void;
}

export interface MainPageInitializationActions {
  seed: () => void;
  attachments: () => void;
  context: () => void;
  settings: () => void;
  debug: () => void;
  data: () => void;
  agents: () => void;
  recommendations: () => void;
  sessions: () => void;
  profile: () => void;
  share: () => void;
  timer: () => void;
}

export interface MainPageSnapshot {
  tab: number;
  lifecycle: MainPageLifecycleSnapshot;
}

export class MainPageViewModel extends MainPageLifecycleViewModel {
  private readonly resources: () => PageResourcePort;
  private accountGenerationValue: number = 0;
  private tabGeneration: number = 0;
  private tabValue: number = MainTabIndex.Home;
  constructor(resources: () => PageResourcePort) { super(); this.resources = resources; }
  snapshot(): MainPageSnapshot { return { tab: this.tabValue, lifecycle: this.viewSnapshot() }; }
  setTab(tab: number): MainPageSnapshot { this.tabValue = tab; return this.snapshot(); }
  get accountGeneration(): number { return this.accountGenerationValue; }
  isCurrentInstance(instance: number): boolean { return !this.disposed && this.instance === instance; }
  tabChanged(tab: number, visible: boolean, actions: MainPageTabActions): void {
    let revision = ++this.tabGeneration;
    let instance = this.instance;
    let generation = this.generation;
    let account = this.accountGenerationValue;
    let steps: Array<() => void> = [];
    if (tab !== MainTabIndex.Agents) steps.push(actions.cancelAgent);
    if (tab === MainTabIndex.Summary || tab === MainTabIndex.Mine) steps.push(actions.refreshReadiness);
    if (tab === MainTabIndex.Agents) steps.push(actions.refreshAgents);
    if (tab === MainTabIndex.Home) steps.push(actions.refreshRecommendations);
    if (tab !== MainTabIndex.Mine) steps.push(actions.clearSettingsOrigin);
    if (visible) steps.push(actions.updateWindow);
    for (let i = 0; i < steps.length; i++) {
      if (this.disposed || revision !== this.tabGeneration || instance !== this.instance ||
        generation !== this.generation || account !== this.accountGenerationValue) return;
      steps[i]();
    }
  }
  foregroundGuard(): () => boolean {
    let instance = this.instance;
    let generation = this.generation;
    let account = this.accountGenerationValue;
    return (): boolean => this.visible && !this.disposed && this.instance === instance &&
      this.generation === generation && this.accountGenerationValue === account;
  }
  initialize(actions: MainPageInitializationActions): boolean {
    this.appear();
    let instance = this.instance;
    let steps: Array<() => void> = [actions.seed, actions.attachments, actions.context, actions.settings,
      actions.debug, actions.data, actions.agents, actions.recommendations, actions.sessions, actions.profile,
      actions.share, actions.timer];
    for (let i = 0; i < steps.length; i++) {
      if (!this.isCurrentInstance(instance)) return false;
      steps[i]();
    }
    return this.isCurrentInstance(instance);
  }
  foreground(actions: MainPageForegroundActions): boolean {
    if (!this.show()) return false;
    let instance = this.instance;
    let generation = this.generation;
    let account = this.accountGenerationValue;
    let steps: Array<() => void> = [actions.visible, actions.share, actions.refreshData, actions.refreshActivities,
      actions.resumeProgress, actions.openReminder, actions.updateTab, actions.refreshRecommendations,
      actions.startServices, actions.refreshDate, actions.startDateTimer, actions.offerConsent];
    for (let i = 0; i < steps.length; i++) {
      if (!this.visible || this.disposed || this.instance !== instance || this.generation !== generation ||
        this.accountGenerationValue !== account) return false;
      steps[i]();
    }
    return this.visible && !this.disposed && this.instance === instance && this.generation === generation &&
      this.accountGenerationValue === account;
  }
  async afterCleanup(action: () => void): Promise<boolean> {
    let current = this.foregroundGuard();
    if (!current()) return false;
    let resources = this.resources();
    let clean = await resources.waitForPendingCleanup();
    if (!current()) return false;
    if (!clean) clean = await resources.settleKnown();
    if (!clean || !current()) return false;
    action();
    return true;
  }
  background(beforeCleanup: () => void): void {
    this.hide();
    try { beforeCleanup(); } finally { this.resources().hide(); }
  }
  destroy(beforeCleanup: () => void): boolean {
    if (!this.dispose()) return false;
    try { beforeCleanup(); } finally { this.resources().dispose(); }
    return true;
  }
  accountChanged(allowed: boolean, beforeCleanup: () => void): void {
    this.accountGenerationValue++;
    try { beforeCleanup(); } finally { this.resources().accountChanged(allowed); }
  }
}
