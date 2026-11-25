import { MainHomeViewModel, HomeAiSnapshot, HomeComfortRefreshResult, HomeSuggestionCommandCallbacks, HomeComfortCommandCallbacks, HomeDateRefreshResult } from './MainHomeViewModel';
import { HomeComfortConcern, HomeComfortChatMessage, HomeComfortReadError } from '../../usecases/home/HomeEmotionalSupport';
import { HomeComfortChatResult } from '../../usecases/home/HomeComfortChatUseCase';
import { HomeTaskSuggestion } from '../../domain/home/HomeTaskSuggestion';
import { HomeDataProjection } from '../../ports/data/HomeDataQueryPort';
import { HomeDomainViewModel } from '../../domain/home/HomeModels';
import { AvatarHomeViewModel } from '../../domain/avatar/AvatarTypes';

export interface HomePageActionBindings {
  filesDir: () => string;
  domains: () => HomeDomainViewModel[];
  showFailureToast: (message: string, duration: number) => void;
  logError: (scope: string, error: Error) => void;
  publishAi: (snapshot: HomeAiSnapshot) => void;
  log: (message: string) => void;
  publishProfile: () => void;
  applyAvatar: (avatar: AvatarHomeViewModel) => void;
}

export class HomePageActions {
  private readonly home: MainHomeViewModel;
  private readonly bindings: HomePageActionBindings;
  constructor(home: MainHomeViewModel, bindings: HomePageActionBindings) { this.home = home; this.bindings = bindings; }
  seed(projection: HomeDataProjection): void { this.home.seedHomeProjection(projection); }
  projection(): HomeDataProjection | null { return this.home.homeProjection(); }
  refreshDate(calendarEnabled: () => boolean): HomeDateRefreshResult { return this.home.refreshProfileForDate(calendarEnabled); }
  startDateRefresh(callback: () => void): void { this.home.startDateRefresh(callback); }
  applyAvatar(avatar: AvatarHomeViewModel): void { this.bindings.applyAvatar(avatar); }
  async refreshSuggestions(showFailureToast: boolean): Promise<void> {
    let callbacks: HomeSuggestionCommandCallbacks = { snapshot: this.bindings.publishAi,
      completed: (items: HomeTaskSuggestion[]): void => this.bindings.log('generated suggestions count=' + items.length.toString()),
      failed: (error: Error): void => { this.bindings.logError('HomeSuggestion', error); if (showFailureToast) this.bindings.showFailureToast('建议生成失败', 2000); } };
    await this.home.executeSuggestionRefresh(this.bindings.domains(), callbacks, showFailureToast);
  }
  async refreshComfort(showFailureToast: boolean): Promise<void> {
    let callbacks: HomeComfortCommandCallbacks = { snapshot: this.bindings.publishAi,
      completed: (result: HomeComfortRefreshResult): void => this.bindings.log('concerns source=' + result.source),
      failed: (error: Error): void => { this.bindings.logError('HomeComfort', error); this.bindings.showFailureToast(error.message, 2500); } };
    await this.home.executeComfortRefresh(this.bindings.filesDir(), showFailureToast, callbacks, showFailureToast);
  }
  async sendComfort(concern: HomeComfortConcern, history: HomeComfortChatMessage[]): Promise<string> {
    let result: HomeComfortChatResult;
    try { result = await this.home.replyToCurrentConcern(concern, history); }
    catch (error) { if (error instanceof HomeComfortReadError) this.bindings.showFailureToast(error.message, 2500); throw error as Error; }
    return result.reply;
  }
  completeRecommendation(id: string, completed: boolean): void {
    if (this.home.setRecommendationCompleted(id, completed) !== null) this.bindings.publishProfile();
  }
}
