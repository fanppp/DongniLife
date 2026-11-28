import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { syncFailureMessage, SyncFailureCause } from '../domain/data/SyncFailure';
import { relationalStore, preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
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
import { REQUIRE_LOGIN_FOR_AI } from '../config/AiAccessConfig';
import { HarmonyRdbTransactionFactory } from './HarmonyRdbTransactionFactory';
import { HarmonyIntelligenceKeys, intelligenceHash } from './HarmonyIntelligenceKeys';
import { withTimeout } from '../agent-core/orchestration/Timeout';

/** 身份初始化超时：账号 Kit 无回调时不能让调用方永久挂起。 */
const INTELLIGENCE_OPEN_TIMEOUT_MS: number = 15 * 1000;
const INTELLIGENCE_OPEN_TIMEOUT_MESSAGE: string = '账号身份校验超时，请检查网络或稍后重试。';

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
  /**
   * 本机是否存在其它身份分区（身份漂移修复用）。
   * 免登录设备身份/账号切换/重装都会产生新 subject 分区，旧记录仍在旧目录。
   * 只有「当前身份就是本机数据归属者」时才允许把旧分区并进当前分区。
   */
  static hasForeignPartitions(context: common.Context): boolean {
    const identity = personalIntelligenceSession.require();
    const scope = intelligenceHash(JSON.stringify([identity.subjectGroupId, identity.subjectId]));
    const store = preferences.getPreferencesSync(context, { name: 'personal-intelligence-data-owner' });
    const owner = store.getSync('owner', '') as string;
    if (owner.length > 0 && owner !== scope) return false;
    const root = context.filesDir + '/health-records';
    try {
      const names = fileIo.listFileSync(root);
      for (const name of names) {
        if (name === scope || !/^[a-f0-9]{64}$/.test(name)) continue;
        // 只认确有餐食数据的分区，避免空目录触发无谓合并。
        if (fileIo.accessSync(root + '/' + name + '/meals.json')) return true;
      }
    } catch (_) { return false; }
    return false;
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
    // 身份初始化不能无限等：账号 Kit 在无账号/无网环境下可能永不回调，单飞锁 opening 会被
    // 一个永不 settle 的 promise 永久占住，之后所有 open() 全部挂起且 UI 无任何提示。
    const bounded = withTimeout((): Promise<HarmonyIntelligenceRuntime> => pending, INTELLIGENCE_OPEN_TIMEOUT_MS,
      INTELLIGENCE_OPEN_TIMEOUT_MESSAGE);
    HarmonyIntelligenceRuntime.opening = bounded;
    try { return await bounded; }
    catch (error) {
      AppStorage.setOrCreate<string>(INTELLIGENCE_STATUS_KEY, '个人记忆服务暂不可用，请稍后重试');
      const message = syncFailureMessage('个人记忆初始化', error as SyncFailureCause);
      hilog.error(0xD003D00, 'DongniSync', '%{public}s', message);
      throw new Error(message);
    } finally { if (HarmonyIntelligenceRuntime.opening === bounded) HarmonyIntelligenceRuntime.opening = undefined; }
  }
  private static async openLocal(context: common.Context): Promise<HarmonyIntelligenceRuntime> {
    // 免登录模式（REQUIRE_LOGIN_FOR_AI=false）：没有华为账号时用设备本地身份打开记忆服务，
    // 否则所有落库工具（save_meal 等）都会报"尚未取得已验证的账号身份"。
    // 发布配置 true 时此分支不存在，仍走账号校验。
    if (!REQUIRE_LOGIN_FOR_AI) {
      return HarmonyIntelligenceRuntime.openDeviceLocal(context);
    }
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
  private static async openDeviceLocal(context: common.Context): Promise<HarmonyIntelligenceRuntime> {
    // 稳定的设备本地 subject：同一安装内不变；卸载重装/换设备则新身份（数据本就不跨设备）。
    const store = preferences.getPreferencesSync(context, { name: 'personal-intelligence-device-local' });
    let deviceKey = store.getSync('device-key', '') as string;
    if (deviceKey.length === 0) {
      deviceKey = util.generateRandomUUID(true);
      store.putSync('device-key', deviceKey);
      store.flushSync();
    }
    const identity: VerifiedIntelligenceIdentity = {
      subjectId: intelligenceHash('dongni-life-device-local-v1:' + deviceKey),
      subjectGroupId: 'dongni-life-device-local', keyVersion: 1,
      sessionRevision: 'device-local-' + deviceKey,
      expiresAt: new Date(Date.now() + 365 * 24 * 60 * 60 * 1000).toISOString()
    };
    personalIntelligenceSession.bind((): boolean => true);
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
