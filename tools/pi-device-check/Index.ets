import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HarmonySqlDatabase } from '../intelligence/HarmonySqlDatabase';
import { HarmonyRdbTransactionFactory } from '../intelligence/HarmonyRdbTransactionFactory';
import { IntelligenceSession, GuardedIntelligenceDatabase } from '../intelligence/IntelligenceSession';
import { HarmonyIntelligenceKeys } from '../intelligence/HarmonyIntelligenceKeys';
import { IntelligenceMemory } from '../intelligence/IntelligenceMemory';
import { IntelligenceRecommendations, IntelligenceProposal } from '../intelligence/IntelligenceRecommendations';
import { IntelligenceEventPump } from '../intelligence/IntelligenceEventPump';

// Test-only subjects. This file is copied into a separate com.dongni.pi.hostcheck application.
async function checkHost(context: common.Context): Promise<void> {
  const session = new IntelligenceSession();
  const now = new Date().toISOString();
  const runId = util.generateRandomUUID(true);
  const name = 'host-check-' + runId + '.db';
  const store = await relationalStore.getRdbStore(context, { name, securityLevel: relationalStore.SecurityLevel.S3 });
  const raw = new HarmonySqlDatabase(new HarmonyRdbTransactionFactory(store));
  try {
    session.establish({ subjectId: 'host-test-subject-a', subjectGroupId: 'host-test-only', keyVersion: 1,
      sessionRevision: runId, expiresAt: new Date(Date.now() + 3600000).toISOString() });
    const database = new GuardedIntelligenceDatabase(raw, session, session.capture());
    const keys = await HarmonyIntelligenceKeys.open(database, session.require(), session);
    const fingerprint = await keys.fingerprint.digest(session.require().subjectId, 'persistence-check');
    const reopenedKeys = await HarmonyIntelligenceKeys.open(database, session.require(), session);
    if (fingerprint !== await reopenedKeys.fingerprint.digest(session.require().subjectId, 'persistence-check')) throw new Error('HUKS persistence failed');
    const memory = await IntelligenceMemory.open(database, session, keys, (): string => now);
    await memory.reconcile('device-records', [{ key: 'record', domain: 'eat', content: '午餐吃了蔬菜', occurredAt: now, sensitive: false }]);
    if ((await memory.query([], 10)).items.length !== 1) throw new Error('Memory query failed');
    const source = (await memory.query([], 10)).items[0].evidenceIds[0];
    const recommendations = await IntelligenceRecommendations.open(database, session, keys, (): string => now);
    const proposal: IntelligenceProposal = { key: 'meal-check', scenarioId: 'meal', domain: 'eat', title: '晚餐搭配', desc: '', reason: '',
      evidenceIds: [source], expiresAt: new Date(Date.now() + 3600000).toISOString() };
    await recommendations.evaluate('meal', [proposal]);
    const cards = recommendations.items();
    if (cards.length !== 1) throw new Error('Recommendation delivery failed');
    await recommendations.feedback(cards[0].id, 'dismissed');
    await recommendations.feedback(cards[0].id, 'dismissed');
    await recommendations.evaluate('meal', [proposal]);
    if (recommendations.items().length !== 0) throw new Error('Feedback suppression failed');
    const pump = await IntelligenceEventPump.open(database, session, keys, await recommendations.coreService(), (): string => now);
    await pump.flush();
    await memory.reconcile('device-records', []);
    if ((await memory.query([], 10)).items.length !== 0) throw new Error('Evidence retraction failed');
    session.invalidate();
    let denied = false;
    try { await memory.query([], 10); } catch (_) { denied = true; }
    if (!denied || recommendations.items().length > 0) throw new Error('Logout failed');
    hilog.info(0xD003D00, 'PiHostCheck', 'PI_HOST_DEVICE_CHECK: PASS (RDB, HUKS, Memory, Recommendation, Feedback, Outbox, Logout)');
  } finally {
    session.invalidate(); await raw.settle(); await store.close();
    await relationalStore.deleteRdbStore(context, name);
  }
}

@Entry
@Component
struct PiHostCheckPage {
  @State result: string = 'Running PersonalIntelligence host checks';
  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) return;
    checkHost(context).then((): void => { this.result = 'PI_HOST_DEVICE_CHECK: PASS'; }).catch((error: Error): void => {
      this.result = 'FAIL: ' + error.message;
      hilog.error(0xD003D00, 'PiHostCheck', 'PI_HOST_DEVICE_CHECK: FAIL %{public}s', error.message);
    });
  }
  build() {
    Column() { Text(this.result).fontSize(18) }.width('100%').height('100%').justifyContent(FlexAlign.Center)
  }
}
