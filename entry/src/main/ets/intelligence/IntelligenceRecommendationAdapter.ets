import { common } from '@kit.AbilityKit';
import { RecommendationPort } from '../ports/recommend/RecommendationPort';
import { RecPoolItem, RecTrigger, RecScenario, RecScenarioDeps, RecContext, RecCandidate, RecEvidence, RecMealEntry, RecSignal, copyRecCandidate } from '../recommend/RecTypes';
import { IntelligenceObservation } from './IntelligenceMemory';
import { IntelligenceProposal, IntelligenceCard } from './IntelligenceRecommendations';
import { HarmonyIntelligenceRuntime } from './HarmonyIntelligenceRuntime';
import { personalIntelligenceSession } from './IntelligenceSession';
import { AppLogger } from '../utils/AppLogger';
import { HealthMealService } from '../services/health/HealthMealService';
import { RecSignals } from '../recommend/RecSignals';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { ExpressRecordService } from '../services/records/ExpressRecordService';
import { recordOwnerKey } from '../domain/records/RecordOwnerKey';

export class IntelligenceRecommendationAdapter implements RecommendationPort {
  private runtime: HarmonyIntelligenceRuntime | undefined;
  private readonly unsubscribe: () => void;
  private tail: Promise<void> = Promise.resolve();
  private readonly context: () => common.Context;
  private readonly scenarios: RecScenario[];
  private readonly dependencies: (id: string) => RecScenarioDeps;
  private readonly prepare: () => Promise<void>;
  constructor(context: () => common.Context, scenarios: RecScenario[],
    dependencies: (id: string) => RecScenarioDeps, onClear: () => void, prepare: () => Promise<void>) {
    this.context = context; this.scenarios = scenarios; this.dependencies = dependencies;
    this.prepare = prepare;
    this.unsubscribe = personalIntelligenceSession.onInvalidate((): void => { this.runtime = undefined; onClear(); });
  }
  private serial(work: () => Promise<void>): Promise<void> {
    const pending = this.tail.then(work); this.tail = pending.catch((): void => {}); return pending;
  }
  onTrigger(trigger: RecTrigger, canContinue: () => boolean = (): boolean => true): Promise<void> {
    return this.serial(async (): Promise<void> => {
      if (!canContinue()) return;
      const runtime = await HarmonyIntelligenceRuntime.open(this.context());
      const ownsLegacy = HarmonyIntelligenceRuntime.mayImportLocalData(this.context());
      if (ownsLegacy) {
        HealthMealService.authorizeLegacyMigration(this.context().filesDir);
        ExpressRecordService.importLegacy(this.context().filesDir, new DataManagerStorage(), recordOwnerKey(personalIntelligenceSession.require()));
      }
      const meals = HealthMealService.forDirectory(this.context().filesDir);
      await meals.list();
      // 身份漂移修复：旧身份分区的餐食并进当前分区（归属守卫通过才执行）。
      if (HarmonyIntelligenceRuntime.hasForeignPartitions(this.context())) await meals.mergeOtherPartitions();
      if (ownsLegacy) await this.prepare();
      this.runtime = runtime;
      const scenario = this.scenarios.find((item: RecScenario): boolean => item.match(trigger) !== null);
      if (scenario === undefined) { await runtime.recommendations.refresh(); return; }
      const snapshot = await scenario.assemble(this.dependencies(scenario.id), trigger);
      if (!canContinue()) return;
      const sources = await this.importEvidence(runtime, snapshot);
      const proposals: IntelligenceProposal[] = [];
      scenario.ruleCandidates(snapshot).forEach((candidate: RecCandidate): void => {
        const ids: string[] = [];
        for (const item of candidate.evidence) {
          const sourceId = sources.get(item.ref);
          if (sourceId === undefined) return;
          if (ids.indexOf(sourceId) < 0) ids.push(sourceId);
        }
        if (ids.length === 0) return;
        proposals.push({ key: candidate.id, scenarioId: scenario.id, domain: scenario.id === 'meal' ? 'eat' : scenario.id === 'trip' ? 'travel' : 'live',
          title: candidate.title, desc: candidate.desc, reason: candidate.reason, evidenceIds: ids, expiresAt: scenario.expiresAt(snapshot, candidate),
          actions: candidate.actions });
      });
      if (!canContinue()) return;
      await runtime.recommendations.evaluate(scenario.id, proposals);
      await runtime.events.flush();
    });
  }
  private async importEvidence(runtime: HarmonyIntelligenceRuntime, snapshot: RecContext): Promise<Map<string, string>> {
    const observations: IntelligenceObservation[] = [];
    snapshot.meals.forEach((meal: RecMealEntry): void => { observations.push({ key: 'meal-' + meal.id, content: meal.text,
      domain: 'eat', occurredAt: new Date(meal.createdAt).toISOString(), sensitive: false, evidenceOnly: true }); });
    snapshot.signals.forEach((signal: RecSignal): void => { observations.push({ key: 'signal-' + signal.id, content: JSON.stringify(signal),
      domain: signal.kind === 'trip' ? 'travel' : 'live', occurredAt: new Date(signal.detectedAt).toISOString(), sensitive: false, evidenceOnly: true }); });
    if (snapshot.profileLines.length > 0) observations.push({ key: 'profile-diet', content: snapshot.profileLines.join('\n'),
      domain: 'eat', occurredAt: snapshot.businessDate + 'T00:00:00.000Z', sensitive: false, evidenceOnly: true });
    const namespace = 'scenario-' + snapshot.scenarioId;
    const sources = new Map<string, string>();
    // These inputs are bounded, fallible candidate context. Absence is not evidence of source deletion.
    for (const observation of observations) sources.set(observation.key, await runtime.memory.upsertEvidence(namespace, observation));
    for (const event of snapshot.eatEvents) {
      const id = await runtime.memory.sourceFor('indexed-events', event.eventId);
      if (id !== undefined) sources.set('event-' + event.eventId, id);
    }
    return sources;
  }
  poolItems(): RecPoolItem[] {
    if (this.runtime === undefined) return [];
    return this.runtime.recommendations.items().map((card: IntelligenceCard): RecPoolItem => this.toPoolItem(card));
  }
  historyItems(): RecPoolItem[] {
    if (this.runtime === undefined) return [];
    return this.runtime.recommendations.historyItems().map((card: IntelligenceCard): RecPoolItem => this.toPoolItem(card));
  }
  private toPoolItem(card: IntelligenceCard): RecPoolItem {
    let candidate: RecCandidate = copyRecCandidate({ id: card.id, scenarioId: card.proposal.scenarioId, title: card.proposal.title, desc: card.proposal.desc,
      reason: card.proposal.reason, topic: card.proposal.key, category: card.proposal.domain, generatedBy: 'personal-intelligence',
      evidence: card.proposal.evidenceIds.map((id: string): RecEvidence => ({ ref: id, label: '相关个人记忆' })),
      actions: card.proposal.actions });
    return {
      candidate: candidate,
      score: 1, createdAt: card.feedbackAt ?? card.createdAt, expiresAt: card.proposal.expiresAt, state: card.state };
  }
  recordFeedback(poolItemId: string, kind: string): Promise<void> {
    return this.serial(async (): Promise<void> => {
      const runtime = await HarmonyIntelligenceRuntime.open(this.context());
      const before = runtime.recommendations.items().concat(runtime.recommendations.historyItems())
        .find((card: IntelligenceCard): boolean => card.id === poolItemId);
      await runtime.recommendations.feedback(poolItemId, kind);
      if (before !== undefined && before.proposal.scenarioId === 'express') {
        try {
          const signalId = before.proposal.key.startsWith('express-') ? before.proposal.key.substring('express-'.length) : before.proposal.key;
          const storage = new DataManagerStorage();
          new RecSignals(ExpressRecordService.dataDirectory(this.context().filesDir, storage, recordOwnerKey(personalIntelligenceSession.require())), storage).setExpressRecordStatus(signalId,
            kind === 'completed' ? '已完成' : kind === 'dismissed' ? '不感兴趣' : '待取件');
        } catch (error) { AppLogger.warnCause('PersonalIntelligence', 'Pickup history status update will retry', error as Error); }
      }
      try { await runtime.events.flush(); } catch (error) {
        // Feedback is already committed. Durable events will retry on refresh;
        // a downstream retry must not make a successful click appear to fail.
        AppLogger.warnCause('PersonalIntelligence', 'Feedback saved; event processing will retry', error as Error);
      }
      // Core feedback controls visibility. Do not destructively consume source
      // signals: users must be able to undo a mistaken completion.
    });
  }
  dispose(): void { this.unsubscribe(); this.runtime = undefined; }
}
