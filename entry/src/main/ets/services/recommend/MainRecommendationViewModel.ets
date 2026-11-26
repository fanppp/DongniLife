import { RecommendationCoordinatorPort } from '../../ports/recommend/RecommendationCoordinatorPort';
import { RecEvidence, RecPoolItem, RecTrigger, REC_TRIGGER_EXPRESS_DETECTED } from '../../recommend/RecTypes';
import { EXPRESS_SCENARIO_ID } from '../../recommend/express/ExpressScenario';
import { WallClockPort } from '../../ports/platform/WallClockPort';

function copyItem(item: RecPoolItem): RecPoolItem {
  let candidate = item.candidate;
  return { candidate: { id: candidate.id, scenarioId: candidate.scenarioId, title: candidate.title,
    desc: candidate.desc, reason: candidate.reason, topic: candidate.topic,
    evidence: candidate.evidence.map((value: RecEvidence): RecEvidence => ({ ref: value.ref, label: value.label })),
    category: candidate.category, generatedBy: candidate.generatedBy }, score: item.score,
    createdAt: item.createdAt, expiresAt: item.expiresAt, state: item.state };
}

export class MainRecommendationViewModel {
  private coordinator: RecommendationCoordinatorPort | null = null;
  private retired: RecommendationCoordinatorPort[] = [];
  private items: RecPoolItem[] = [];
  private nextGeneration: number = 0;
  private activeGeneration: number = 0;
  private disposed: boolean = false;
  private readonly createCoordinator: (filesDir: string, publish: (items: RecPoolItem[]) => void) => RecommendationCoordinatorPort;
  private readonly onSnapshot: (items: RecPoolItem[]) => void;
  private readonly clock: WallClockPort;

  constructor(createCoordinator: (filesDir: string, publish: (items: RecPoolItem[]) => void) => RecommendationCoordinatorPort,
    onSnapshot: (items: RecPoolItem[]) => void, clock: WallClockPort) {
    this.createCoordinator = createCoordinator;
    this.onSnapshot = onSnapshot;
    this.clock = clock;
  }
  initialize(filesDir: string): void {
    if (this.disposed) return;
    let generation = ++this.nextGeneration;
    let coordinator = this.createCoordinator(filesDir, (items: RecPoolItem[]): void => {
      if (generation !== this.activeGeneration) return;
      this.items = items.map(copyItem);
      this.onSnapshot(this.snapshot());
    });
    if (this.disposed || generation !== this.nextGeneration) {
      this.retired.push(coordinator);
      coordinator.dispose();
      return;
    }
    this.activeGeneration = generation;
    let previous = this.coordinator;
    this.coordinator = coordinator;
    if (previous !== null) {
      this.retired.push(previous);
      previous.dispose();
    }
  }
  snapshot(): RecPoolItem[] { return this.items.map(copyItem); }
  refresh(): Promise<void> {
    return this.disposed || this.coordinator === null ? Promise.resolve() : this.coordinator.refresh();
  }
  historySnapshot(): RecPoolItem[] {
    return this.coordinator === null || this.coordinator.historyItems === undefined ? [] : this.coordinator.historyItems().map(copyItem);
  }
  async feedback(poolItemId: string, kind: string): Promise<void> {
    if (!this.disposed && this.coordinator !== null) await this.coordinator.recordFeedback(poolItemId, kind);
  }
  expressDetected(): void {
    if (this.disposed || this.coordinator === null) return;
    let trigger: RecTrigger = {
      kind: REC_TRIGGER_EXPRESS_DETECTED, scenarioId: EXPRESS_SCENARIO_ID,
      firedAt: new Date(this.clock.nowMs()).toISOString(), payload: ''
    };
    this.coordinator.trigger(trigger);
  }
  invalidate(): void { if (this.coordinator !== null) this.coordinator.invalidate(); }
  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.activeGeneration = 0;
    if (this.coordinator !== null) this.coordinator.dispose();
  }
  private async settleOne(item: RecommendationCoordinatorPort): Promise<boolean> {
    try { return await item.settleCleanup(); } catch (_error) { return false; }
  }
  async settleCleanup(): Promise<boolean> {
    let retired = this.retired.slice();
    let all = retired.slice();
    if (this.coordinator !== null) all.push(this.coordinator);
    let results = await Promise.all(all.map((item: RecommendationCoordinatorPort): Promise<boolean> => this.settleOne(item)));
    for (let i = 0; i < retired.length; i++) {
      if (results[i]) {
        let completed = retired[i];
        this.retired = this.retired.filter((item: RecommendationCoordinatorPort): boolean => item !== completed);
      }
    }
    return this.retired.length === 0 && results.every((result: boolean): boolean => result);
  }
}
