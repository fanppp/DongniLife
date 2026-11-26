import { DataManagerFacade, DataManagerPresentation } from '../../datamanager/DataManagerFacade';
import { DataManagerModelConfig, DataManagerProgress, HomeProfileViewModel,
  QueryOptions, QueryResult, RefreshSummary } from '../../datamanager/DataManagerTypes';
import { AvatarGenerateRequest, AvatarGenerationMode, AvatarHomeViewModel, AvatarProviderConfig,
  AvatarVersionViewModel } from '../../datamanager/avatar/AvatarTypes';
import { ModelStreamActivity } from '../../datamanager/ModelStreamActivity';
import { createQueryEventsTool } from '../../datamanager/DataManagerQueryEventsTool';
import { ChatTool, ChatToolRegistry } from '../../utils/ChatToolRegistry';
import { ManagedCancellationToken, ManagedResourceRegistry } from '../../agent-core/runtime/OperationLifecycle';
import { MainDataLifecyclePort } from '../../ports/data/MainDataLifecyclePort';

export class MainDataManagerService extends MainDataLifecyclePort {
  private facade: DataManagerFacade | null = null;
  private readonly createFacade: (filesDir: string) => DataManagerFacade;
  private readonly afterRefresh: (facade: DataManagerFacade) => Promise<void>;
  private readonly memoryTool?: ChatTool;
  constructor(createFacade: (filesDir: string) => DataManagerFacade,
    afterRefresh: (facade: DataManagerFacade) => Promise<void> = async (): Promise<void> => {},
    memoryTool?: ChatTool) { super(); this.createFacade = createFacade; this.afterRefresh = afterRefresh; this.memoryTool = memoryTool; }
  recoverCancelledAvatarGeneration(): boolean {
    return this.facade !== null && this.facade.recoverCancelledAvatarGeneration();
  }

  initialize(filesDir: string, registry: ChatToolRegistry): void {
    if (filesDir.length === 0) return;
    this.facade = this.createFacade(filesDir);
    this.facade.ensureReady();
    if (this.memoryTool !== undefined) registry.registerTool(this.memoryTool);
    registry.registerTool(createQueryEventsTool(
      (): boolean => this.facade !== null && this.facade.hasBuiltIndexes(),
      (options: QueryOptions): QueryResult => {
        if (this.facade === null) throw new Error('DataManager is not initialized.');
        return this.facade.queryIndexedEvents(options);
      }
    ));
  }

  isReady(): boolean { return this.facade !== null; }
  cancelSync(): void { if (this.facade !== null) this.facade.cancelSync(); }

  async refresh(config: DataManagerModelConfig, onProgress: (progress: DataManagerProgress) => void,
    fullCheck: boolean = false, canContinue?: () => boolean): Promise<RefreshSummary> {
    if (this.facade === null) throw new Error('DataManager is not initialized.');
    const summary = await this.facade.refresh(config, onProgress, undefined, fullCheck, canContinue);
    if (canContinue === undefined || canContinue()) await this.afterRefresh(this.facade);
    return summary;
  }

  async refreshSourceMemory(config: DataManagerModelConfig, includeChat: boolean, includeCalendar: boolean,
    onProgress: (progress: DataManagerProgress) => void, canContinue?: () => boolean): Promise<void> {
    if (this.facade === null) throw new Error('DataManager is not initialized.');
    await this.facade.refreshSourceMemory(config, includeChat, includeCalendar, onProgress, canContinue);
    if (canContinue === undefined || canContinue()) await this.afterRefresh(this.facade);
  }

  modelActivities(startedAt: number): ModelStreamActivity[] {
    return this.facade === null ? [] : this.facade.modelActivities(startedAt);
  }

  queryIndexedEvents(options: QueryOptions): QueryResult {
    if (this.facade === null) throw new Error('DataManager is not initialized.');
    return this.facade.queryIndexedEvents(options);
  }

  hasDataToSync(): boolean { return this.facade !== null && this.facade.hasDataToSync(); }
  recordSuccessfulMemoryCheck(): void { if (this.facade !== null) this.facade.recordSuccessfulMemoryCheck(); }
  shouldRemindToSync(now: number, firstOpenedAt: string): boolean {
    return this.facade !== null && this.facade.shouldRemindToSync(now, firstOpenedAt);
  }
  loadHomeViewModel(): HomeProfileViewModel {
    if (this.facade === null) throw new Error('DataManager is not initialized.');
    return this.facade.loadHomeViewModel();
  }
  loadPresentationSnapshot(): DataManagerPresentation {
    if (this.facade === null) throw new Error('DataManager is not initialized.');
    return this.facade.loadPresentationSnapshot();
  }
  listAvatarVersions(): AvatarVersionViewModel[] {
    return this.facade === null ? [] : this.facade.listAvatarVersions();
  }
  loadProfileMarkdown(): string { return this.facade === null ? '' : this.facade.loadProfileMarkdown(); }
  isAvatarProfileSnapshotUnchanged(): boolean {
    return this.facade !== null && this.facade.isAvatarProfileSnapshotUnchanged();
  }
  setHomeRecommendationCompleted(id: string, completed: boolean): boolean {
    if (this.facade === null) return false;
    return this.facade.setHomeRecommendationCompleted(id, completed);
  }
  async ensureCurrentAvatarForeground(): Promise<AvatarHomeViewModel> {
    if (this.facade === null) throw new Error('DataManager is not initialized.');
    return await this.facade.ensureCurrentAvatarForeground();
  }

  saveAvatarReferencePhoto(sourceImage: string, canCommit?: () => boolean): Promise<AvatarHomeViewModel> {
    if (this.facade === null) throw new Error('DataManager is not initialized.');
    return this.facade.saveAvatarReferencePhoto(sourceImage, canCommit);
  }
  buildAvatarGenerateRequest(mode: AvatarGenerationMode, providerSourceImage: string,
    generatedAt: string, sourceImage: string): AvatarGenerateRequest {
    if (this.facade === null) throw new Error('DataManager is not initialized.');
    return this.facade.buildAvatarGenerateRequest(mode, providerSourceImage, generatedAt, sourceImage);
  }
  generateAvatar(config: AvatarProviderConfig, request: AvatarGenerateRequest,
    cancellation?: ManagedCancellationToken, resources?: ManagedResourceRegistry): Promise<AvatarHomeViewModel> {
    if (this.facade === null) throw new Error('DataManager is not initialized.');
    return this.facade.generateAvatar(config, request, cancellation, resources);
  }
}
