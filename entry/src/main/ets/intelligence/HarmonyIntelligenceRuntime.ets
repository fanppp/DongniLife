import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { syncFailureMessage, SyncFailureCause } from '../domain/data/SyncFailure';
import { relationalStore, preferences } from '@kit.ArkData';
import { SqlDatabase } from '@personal-intelligence/core';
import { HuaweiAccountSession, HuaweiAccountSessionRecord } from '../utils/HuaweiAccountSession';
import { HUAWEI_ACCOUNT_SESSION_KEY } from '../utils/AiServiceAccess';
import { AppLogger } from '../utils/AppLogger';
import { IntelligenceMemory } from './IntelligenceMemory';
import { IntelligenceRecommendations } from './IntelligenceRecommendations';
import { IntelligenceEventPump } from './IntelligenceEventPump';
import { IntelligenceDataOwnership } from './IntelligenceDataOwnership';
import { GuardedIntelligenceDatabase, personalIntelligenceSession, VerifiedIntelligenceIdentity,
  INTELLIGENCE_IDENTITY_REQUIRED } from './IntelligenceSession';
import { HarmonySqlDatabase } from './HarmonySqlDatabase';
import { HarmonyRdbTransactionFactory } from './HarmonyRdbTransactionFactory';
import { HarmonyIntelligenceKeys, intelligenceHash } from './HarmonyIntelligenceKeys';

export const INTELLIGENCE_STATUS_KEY: string = 'personalIntelligenceStatus';

// Implement this with an authenticated backend. Returning an OpenID as a subject is not a valid implementation.
export interface IntelligenceIdentityVerifier {
  verify(context: common.Context, session: HuaweiAccountSessionRecord): Promise<VerifiedIntelligenceIdentity>;
}

export class HarmonyIntelligenceRuntime {
  // Local Huawei-account mode is available without a backend. A configured verifier
  // upgrades the same runtime to server-verified identity when one is provided.
  static isConfigured(): boolean { return true; }
  static markUnavailable(): void { AppStorage.setOrCreate<string>(INTELLIGENCE_STATUS_KEY, INTELLIGENCE_IDENTITY_REQUIRED); }
  static assertLocalDataOwner(context: common.Context): void {
    const identity = personalIntelligenceSession.require();
    const scope = intelligenceHash(JSON.stringify([identity.subjectGroupId, identity.subjectId]));
    const store = preferences.getPreferencesSync(context, { name: 'personal-intelligence-data-owner' });
    new IntelligenceDataOwnership((): string => store.getSync('owner', '') as string,
      (owner: string): void => { store.putSync('owner', owner); store.flushSync(); }).claim(scope);
  }
  static mayImportLocalData(context: common.Context): boolean {
    const identity = personalIntelligenceSession.require();
    const scope = intelligenceHash(JSON.stringify([identity.subjectGroupId, identity.subjectId]));
    const store = preferences.getPreferencesSync(context, { name: 'personal-intelligence-data-owner' });
    const previous = store.getSync('owner', '') as string;
    if (previous.length > 0 && previous !== scope) return false;
    HarmonyIntelligenceRuntime.assertLocalDataOwner(context);
    return true;
  }
  private static verifier: IntelligenceIdentityVerifier | undefined;
  private static opening: Promise<HarmonyIntelligenceRuntime> | undefined;
  private static current: HarmonyIntelligenceRuntime | undefined;
  private readonly unsubscribe: () => void;
  readonly memory: IntelligenceMemory;
  readonly recommendations: IntelligenceRecommendations;
  readonly events: IntelligenceEventPump;
  readonly database: SqlDatabase;
  private readonly store: relationalStore.RdbStore;
  private readonly raw: HarmonySqlDatabase;
  private readonly generation: number;
  private constructor(memory: IntelligenceMemory,
    recommendations: IntelligenceRecommendations,
    events: IntelligenceEventPump,
    database: SqlDatabase,
    store: relationalStore.RdbStore,
    raw: HarmonySqlDatabase,
    generation: number) {
    this.memory = memory;
    this.recommendations = recommendations;
    this.events = events;
    this.database = database;
    this.store = store;
    this.raw = raw;
    this.generation = generation;
    this.unsubscribe = personalIntelligenceSession.onInvalidate((): void => {
      HarmonyIntelligenceRuntime.current = undefined;
      this.recommendations.dispose(); this.unsubscribe();
      this.raw.settle().then(async (): Promise<void> => { await this.store.close(); }).catch((error: Error): void => {
        AppLogger.warnCause('PersonalIntelligence', 'Storage close failed', error);
      });
      AppStorage.setOrCreate<string>(INTELLIGENCE_STATUS_KEY, INTELLIGENCE_IDENTITY_REQUIRED);
    });
  }
  static configureIdentityVerifier(verifier: IntelligenceIdentityVerifier): void {
    personalIntelligenceSession.invalidate();
    HarmonyIntelligenceRuntime.verifier = verifier;
  }
  static isAvailable(): boolean {
    try { personalIntelligenceSession.require(); return HarmonyIntelligenceRuntime.current !== undefined; } catch (_) { return false; }
  }
  static async open(context: common.Context): Promise<HarmonyIntelligenceRuntime> {
    const active = HarmonyIntelligenceRuntime.current;
    if (active !== undefined) {
      personalIntelligenceSession.assert(active.generation);
      return active;
    }
    if (HarmonyIntelligenceRuntime.opening !== undefined) return HarmonyIntelligenceRuntime.opening;
    const verifier = HarmonyIntelligenceRuntime.verifier;
    const pending = verifier === undefined ? HarmonyIntelligenceRuntime.openLocal(context) :
      HarmonyIntelligenceRuntime.openVerified(context, verifier);
    HarmonyIntelligenceRuntime.opening = pending;
    try { return await pending; }
    catch (error) {
      AppStorage.setOrCreate<string>(INTELLIGENCE_STATUS_KEY, '个人记忆服务暂不可用，请稍后重试');
      const message = syncFailureMessage('个人记忆初始化', error as SyncFailureCause);
      hilog.error(0xD003D00, 'DongniSync', '%{public}s', message);
      throw new Error(message);
    } finally { if (HarmonyIntelligenceRuntime.opening === pending) HarmonyIntelligenceRuntime.opening = undefined; }
  }
  private static async openLocal(context: common.Context): Promise<HarmonyIntelligenceRuntime> {
    const revision = personalIntelligenceSession.revision();
    if (!await HuaweiAccountSession.refresh(context)) throw new Error(INTELLIGENCE_IDENTITY_REQUIRED);
    const before = HuaweiAccountSession.snapshot(context);
    if (!before.openId || !before.revision) throw new Error(INTELLIGENCE_IDENTITY_REQUIRED);
    const subjectId = intelligenceHash('dongni-life-local-openid-v1:' + before.openId);
    const identity: VerifiedIntelligenceIdentity = {
      subjectId, subjectGroupId: 'dongni-life-local', keyVersion: 1, sessionRevision: before.revision,
      expiresAt: new Date(Date.now() + 365 * 24 * 60 * 60 * 1000).toISOString()
    };
    const after = HuaweiAccountSession.snapshot(context);
    if (before.openId !== after.openId || before.revision !== after.revision || revision !== personalIntelligenceSession.revision()) {
      throw new Error(INTELLIGENCE_IDENTITY_REQUIRED);
    }
    personalIntelligenceSession.bind((trusted: VerifiedIntelligenceIdentity): boolean => {
      const current = HuaweiAccountSession.snapshot(context);
      return current.openId === before.openId && current.revision === trusted.sessionRevision &&
        AppStorage.get<boolean>(HUAWEI_ACCOUNT_SESSION_KEY) === true;
    });
    return HarmonyIntelligenceRuntime.openWithIdentity(context, identity);
  }
  private static async openWithIdentity(context: common.Context, identity: VerifiedIntelligenceIdentity): Promise<HarmonyIntelligenceRuntime> {
    hilog.info(0xD003D00, 'DongniSync', 'Memory init: opening RDB');
    personalIntelligenceSession.establish(identity);
    const generation = personalIntelligenceSession.capture();
    const scope = intelligenceHash(JSON.stringify([identity.subjectGroupId, identity.subjectId]));
    const store = await relationalStore.getRdbStore(context, { name: 'personal-intelligence-' + scope + '.db', securityLevel: relationalStore.SecurityLevel.S3 });
    const raw = new HarmonySqlDatabase(new HarmonyRdbTransactionFactory(store));
    const database = new GuardedIntelligenceDatabase(raw, personalIntelligenceSession, generation);
    let recommendations: IntelligenceRecommendations | undefined;
    try {
      hilog.info(0xD003D00, 'DongniSync', 'Memory init: persistent key');
      const crypto = await HarmonyIntelligenceKeys.open(database, identity, personalIntelligenceSession);
      hilog.info(0xD003D00, 'DongniSync', 'Memory init: core services');
      const clock = (): string => new Date().toISOString();
      const memory = await IntelligenceMemory.open(database, personalIntelligenceSession, crypto, clock);
      recommendations = await IntelligenceRecommendations.open(database, personalIntelligenceSession, crypto, clock);
      const events = await IntelligenceEventPump.open(database, personalIntelligenceSession, crypto, await recommendations.coreService(), clock);
      personalIntelligenceSession.assert(generation);
      const runtime = new HarmonyIntelligenceRuntime(memory, recommendations, events, database, store, raw, generation);
      HarmonyIntelligenceRuntime.current = runtime;
      AppStorage.setOrCreate<string>(INTELLIGENCE_STATUS_KEY, '个人记忆服务已就绪（本地华为账号）');
      return runtime;
    } catch (error) {
      if (recommendations !== undefined) recommendations.dispose();
      await raw.settle(); await store.close(); throw error as Error;
    }
  }
  private static async openVerified(context: common.Context, verifier: IntelligenceIdentityVerifier): Promise<HarmonyIntelligenceRuntime> {
    const revision = personalIntelligenceSession.revision();
    if (!await HuaweiAccountSession.refresh(context)) throw new Error(INTELLIGENCE_IDENTITY_REQUIRED);
    const before = HuaweiAccountSession.snapshot(context);
    const identity = await verifier.verify(context, before);
    const after = HuaweiAccountSession.snapshot(context);
    if (!before.openId || before.openId !== after.openId || before.revision !== after.revision ||
      identity.sessionRevision !== before.revision || revision !== personalIntelligenceSession.revision() ||
      verifier !== HarmonyIntelligenceRuntime.verifier) throw new Error(INTELLIGENCE_IDENTITY_REQUIRED);
    personalIntelligenceSession.bind((trusted: VerifiedIntelligenceIdentity): boolean => {
      const current = HuaweiAccountSession.snapshot(context);
      return current.openId === before.openId && current.revision === trusted.sessionRevision &&
        AppStorage.get<boolean>(HUAWEI_ACCOUNT_SESSION_KEY) === true;
    });
    personalIntelligenceSession.establish(identity);
    const generation = personalIntelligenceSession.capture();
    const scope = intelligenceHash(JSON.stringify([identity.subjectGroupId, identity.subjectId]));
    const store = await relationalStore.getRdbStore(context, { name: 'personal-intelligence-' + scope + '.db', securityLevel: relationalStore.SecurityLevel.S3 });
    const raw = new HarmonySqlDatabase(new HarmonyRdbTransactionFactory(store));
    const database = new GuardedIntelligenceDatabase(raw, personalIntelligenceSession, generation);
    let recommendations: IntelligenceRecommendations | undefined;
    try {
      const crypto = await HarmonyIntelligenceKeys.open(database, identity, personalIntelligenceSession);
      const clock = (): string => new Date().toISOString();
      const memory = await IntelligenceMemory.open(database, personalIntelligenceSession, crypto, clock);
      recommendations = await IntelligenceRecommendations.open(database, personalIntelligenceSession, crypto, clock);
      const events = await IntelligenceEventPump.open(database, personalIntelligenceSession, crypto, await recommendations.coreService(), clock);
      personalIntelligenceSession.assert(generation);
      const runtime = new HarmonyIntelligenceRuntime(memory, recommendations, events, database, store, raw, generation);
      HarmonyIntelligenceRuntime.current = runtime;
      AppStorage.setOrCreate<string>(INTELLIGENCE_STATUS_KEY, '个人记忆服务已就绪');
      return runtime;
    } catch (error) {
      if (recommendations !== undefined) recommendations.dispose();
      await raw.settle(); await store.close(); throw error as Error;
    }
  }
  static close(): void { personalIntelligenceSession.invalidate(); }
}
