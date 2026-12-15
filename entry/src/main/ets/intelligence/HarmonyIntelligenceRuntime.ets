import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { syncFailureMessage } from '../domain/data/SyncFailure';
import type { SyncFailureCause } from '../domain/data/SyncFailure';
import { relationalStore, preferences } from '@kit.ArkData';
import { SqlDatabase } from '@personal-intelligence/core';
import { HuaweiAccountSession } from '../utils/HuaweiAccountSession';
import type { HuaweiAccountSessionRecord } from '../utils/HuaweiAccountSession';
import { HUAWEI_ACCOUNT_SESSION_KEY } from '../utils/AiServiceAccess';
import { AppLogger } from '../utils/AppLogger';
import { IntelligenceMemory } from './IntelligenceMemory';
import { IntelligenceRecommendations } from './IntelligenceRecommendations';
import { IntelligenceEventPump } from './IntelligenceEventPump';
import { IntelligenceDataOwnership } from './IntelligenceDataOwnership';
import { GuardedIntelligenceDatabase, personalIntelligenceSession, INTELLIGENCE_IDENTITY_REQUIRED } from './IntelligenceSession';
import type { VerifiedIntelligenceIdentity } from './IntelligenceSession';
import { HarmonySqlDatabase } from './HarmonySqlDatabase';
import { HarmonyRdbTransactionFactory } from './HarmonyRdbTransactionFactory';
import { HarmonyIntelligenceKeys, intelligenceHash } from './HarmonyIntelligenceKeys';
import { withTimeout } from '../agent-core/orchestration/Timeout';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { recordOwnerKey } from '../domain/records/RecordOwnerKey';
import { PiDomainRegistry } from './domains/PiDomainAdapter';
import { piCreateDomainRegistry } from './domains/PiDomainCatalog';
import { PiDataCoreService, PiNoopDataHooks } from './datacore/PiDataCoreService';
import { DataCoreEventJournal } from './datacore/PiEventJournal';
import { PiFileJournalStore, piEventJournalPath } from './PiFileJournalStore';
import { PiMemoryFormation } from './memorycore/PiMemoryFormation';
import { PiMemoryService } from './memorycore/PiMemoryService';
import { PiDecisionLog } from './PiDecisionLog';
import type { PiMemoryServiceOptions } from './memorycore/PiMemoryService';
import { PiGoalTracker } from './memorycore/PiGoalTracker';

/** 身份初始化超时：账号 Kit 无回调时不能让调用方永久挂起。 */
const INTELLIGENCE_OPEN_TIMEOUT_MS: number = 15 * 1000;
const INTELLIGENCE_OPEN_TIMEOUT_MESSAGE: string = '账号身份校验超时，请检查网络或稍后重试。';
const INTELLIGENCE_LOG_DOMAIN: number = 0xD003D00;
const INTELLIGENCE_LOG_TAG: string = 'DongniSync';
const DATA_OWNER_PREFERENCES_NAME: string = 'personal-intelligence-data-owner';
const DATA_OWNER_KEY: string = 'owner';
const HEALTH_RECORDS_DIRECTORY: string = 'health-records';
const MEAL_LEDGER_FILE: string = 'meals.json';
const PARTITION_NAME_PATTERN: RegExp = /^[a-f0-9]{64}$/;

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
    const store = preferences.getPreferencesSync(context, { name: DATA_OWNER_PREFERENCES_NAME });
    new IntelligenceDataOwnership((): string => store.getSync(DATA_OWNER_KEY, '') as string,
      (owner: string): void => { store.putSync(DATA_OWNER_KEY, owner); store.flushSync(); }).claim(scope);
  }
  static mayImportLocalData(context: common.Context): boolean {
    const identity = personalIntelligenceSession.require();
    const scope = intelligenceHash(JSON.stringify([identity.subjectGroupId, identity.subjectId]));
    const store = preferences.getPreferencesSync(context, { name: DATA_OWNER_PREFERENCES_NAME });
    const previous = store.getSync(DATA_OWNER_KEY, '') as string;
    if (previous.length > 0 && previous !== scope) return false;
    HarmonyIntelligenceRuntime.assertLocalDataOwner(context);
    return true;
  }
  /**
   * 本机其它身份的用餐分区目录名（身份漂移修复用），供餐食服务按名单合并。
   * 只有「当前身份就是本机数据归属者」时才返回名单；归属检查不通过或目录名不是分区哈希时返回空。
   */
  static foreignMealPartitions(context: common.Context): string[] {
    const identity = personalIntelligenceSession.require();
    const scope = intelligenceHash(JSON.stringify([identity.subjectGroupId, identity.subjectId]));
    const store = preferences.getPreferencesSync(context, { name: DATA_OWNER_PREFERENCES_NAME });
    const owner = store.getSync(DATA_OWNER_KEY, '') as string;
    if (owner.length > 0 && owner !== scope) return [];
    const current = new DataManagerStorage().sha256Text(recordOwnerKey(identity));
    const root = context.filesDir + '/' + HEALTH_RECORDS_DIRECTORY;
    const names: string[] = [];
    try {
      for (const name of fileIo.listFileSync(root)) {
        if (name === current || !PARTITION_NAME_PATTERN.test(name)) continue;
        // 只认确有餐食数据的分区，避免空目录触发无谓合并。
        if (fileIo.accessSync(root + '/' + name + '/' + MEAL_LEDGER_FILE)) names.push(name);
      }
    } catch (_) { return []; }
    return names.sort();
  }
  private static verifier: IntelligenceIdentityVerifier | undefined;
  private static opening: Promise<HarmonyIntelligenceRuntime> | undefined;
  private static current: HarmonyIntelligenceRuntime | undefined;
  private readonly unsubscribe: () => void;
  readonly memory: IntelligenceMemory;
  readonly recommendations: IntelligenceRecommendations;
  readonly events: IntelligenceEventPump;
  readonly database: SqlDatabase;
  // 个人智能闭环的三个模块与领域注册表；它们都复用同一个受会话保护的数据库。
  readonly registry: PiDomainRegistry;
  readonly data: PiDataCoreService;
  // 以下两项是可降级的扩展能力：初始化失败时为 undefined，调用方按不可用处理。
  readonly memoryService: PiMemoryService | undefined;
  readonly goals: PiGoalTracker | undefined;
  // 主动决策审计：失败时为 undefined，决策照常进行，只是不留下记录。
  readonly decisions: PiDecisionLog | undefined;
  private readonly store: relationalStore.RdbStore;
  private readonly raw: HarmonySqlDatabase;
  private readonly generation: number;
  private readonly clock: () => string;
  private constructor(memory: IntelligenceMemory,
    recommendations: IntelligenceRecommendations,
    events: IntelligenceEventPump,
    database: SqlDatabase,
    store: relationalStore.RdbStore,
    raw: HarmonySqlDatabase,
    generation: number,
    registry: PiDomainRegistry,
    data: PiDataCoreService,
    memoryService: PiMemoryService | undefined,
    goals: PiGoalTracker | undefined,
    decisions: PiDecisionLog | undefined,
    clock: () => string) {
    this.memory = memory;
    this.recommendations = recommendations;
    this.events = events;
    this.database = database;
    this.store = store;
    this.raw = raw;
    this.generation = generation;
    this.registry = registry;
    this.data = data;
    this.memoryService = memoryService;
    this.goals = goals;
    this.decisions = decisions;
    this.clock = clock;
    this.unsubscribe = personalIntelligenceSession.onInvalidate((): void => {
      HarmonyIntelligenceRuntime.current = undefined;
      this.recommendations.dispose(); this.unsubscribe();
      this.raw.settle().then(async (): Promise<void> => { await this.store.close(); }).catch((error: Error): void => {
        AppLogger.warnCause('PersonalIntelligence', 'Storage close failed', error);
      });
      AppStorage.setOrCreate<string>(INTELLIGENCE_STATUS_KEY, INTELLIGENCE_IDENTITY_REQUIRED);
    });
  }
  /** 记忆与候选统一使用运行时时钟，便于评估与测试复现。 */
  now(): string { return this.clock(); }
  /** 已打开且会话仍然有效的运行时；未打开、已失效或身份切换后返回 undefined。 */
  static currentIfOpen(): HarmonyIntelligenceRuntime | undefined {
    const active = HarmonyIntelligenceRuntime.current;
    if (active === undefined) return undefined;
    try { personalIntelligenceSession.assert(active.generation); return active; } catch (_) { return undefined; }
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
      // 账号问题不是临时故障：保留"尚未登录"的明确原因，不提示用户稍后重试。
      const cause = error as Error;
      AppStorage.setOrCreate<string>(INTELLIGENCE_STATUS_KEY,
        cause.message === INTELLIGENCE_IDENTITY_REQUIRED ? INTELLIGENCE_IDENTITY_REQUIRED : '个人记忆服务暂不可用，请稍后重试');
      const message = syncFailureMessage('个人记忆初始化', error as SyncFailureCause);
      hilog.error(INTELLIGENCE_LOG_DOMAIN, INTELLIGENCE_LOG_TAG, '%{public}s', message);
      throw new Error(message);
    } finally { if (HarmonyIntelligenceRuntime.opening === bounded) HarmonyIntelligenceRuntime.opening = undefined; }
  }
  private static async openLocal(context: common.Context): Promise<HarmonyIntelligenceRuntime> {
    // 只认华为账号：未登录直接报错，不存在"免登录设备身份"分支（那是多份分区的根源）。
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
    return HarmonyIntelligenceRuntime.openWithIdentity(context, identity, '个人记忆服务已就绪（本地华为账号）');
  }
  private static async openWithIdentity(context: common.Context, identity: VerifiedIntelligenceIdentity,
    statusText: string): Promise<HarmonyIntelligenceRuntime> {
    hilog.info(INTELLIGENCE_LOG_DOMAIN, INTELLIGENCE_LOG_TAG, 'Memory init: opening RDB');
    personalIntelligenceSession.establish(identity);
    const generation = personalIntelligenceSession.capture();
    const scope = intelligenceHash(JSON.stringify([identity.subjectGroupId, identity.subjectId]));
    const store = await relationalStore.getRdbStore(context, { name: 'personal-intelligence-' + scope + '.db', securityLevel: relationalStore.SecurityLevel.S3 });
    const raw = new HarmonySqlDatabase(new HarmonyRdbTransactionFactory(store));
    const database = new GuardedIntelligenceDatabase(raw, personalIntelligenceSession, generation);
    let recommendations: IntelligenceRecommendations | undefined;
    try {
      hilog.info(INTELLIGENCE_LOG_DOMAIN, INTELLIGENCE_LOG_TAG, 'Memory init: persistent key');
      const crypto = await HarmonyIntelligenceKeys.open(database, identity, personalIntelligenceSession);
      hilog.info(INTELLIGENCE_LOG_DOMAIN, INTELLIGENCE_LOG_TAG, 'Memory init: core services');
      const clock = (): string => new Date().toISOString();
      const registry = piCreateDomainRegistry();
      const warn = (message: string): void => { hilog.warn(INTELLIGENCE_LOG_DOMAIN, INTELLIGENCE_LOG_TAG, '%{public}s', message); };
      // 抽取规则来自 Memory Core 与领域注册表；存储、授权、冲突与删除治理仍在 HAR 内完成。
      const memory = await IntelligenceMemory.open(database, personalIntelligenceSession, crypto, clock,
        new PiMemoryFormation(registry, warn));
      recommendations = await IntelligenceRecommendations.open(database, personalIntelligenceSession, crypto, clock);
      const events = await IntelligenceEventPump.open(database, personalIntelligenceSession, crypto, await recommendations.coreService(), clock);
      const authorize = (user: string): void => { personalIntelligenceSession.assert(generation, user); };
      const nextId = (): string => crypto.nextId();
      // Goal 状态机与 Memory Service 是闭环的扩展能力：初始化失败时记忆导入与推荐继续可用，相关入口按不可用降级。
      const goals = await HarmonyIntelligenceRuntime.openGoals(database, identity.subjectId, authorize, registry, clock, warn);
      const storage = new DataManagerStorage();
      const journal = new DataCoreEventJournal(new PiFileJournalStore(storage,
        piEventJournalPath(storage, context.filesDir, recordOwnerKey(identity))));
      const data = new PiDataCoreService(memory, journal, registry, database, identity.subjectId,
        goals === undefined ? new PiNoopDataHooks() : goals, clock);
      const memoryOptions: PiMemoryServiceOptions = { gateway: memory, db: database, userId: identity.subjectId,
        registry: registry, authorize: authorize, nextId: nextId, clock: clock, fingerprint: crypto.fingerprint };
      let memoryService: PiMemoryService | undefined = undefined;
      try { memoryService = await PiMemoryService.open(memoryOptions); }
      catch (error) { warn('PersonalIntelligence Memory Service is unavailable: ' + (error as Error).message); }
      let decisions: PiDecisionLog | undefined = undefined;
      try { decisions = await PiDecisionLog.open(database, identity.subjectId, nextId, clock); }
      catch (error) { warn('PersonalIntelligence decision audit is unavailable: ' + (error as Error).message); }
      personalIntelligenceSession.assert(generation);
      const runtime = new HarmonyIntelligenceRuntime(memory, recommendations, events, database, store, raw, generation,
        registry, data, memoryService, goals, decisions, clock);
      HarmonyIntelligenceRuntime.current = runtime;
      AppStorage.setOrCreate<string>(INTELLIGENCE_STATUS_KEY, statusText);
      return runtime;
    } catch (error) {
      if (recommendations !== undefined) recommendations.dispose();
      await raw.settle(); await store.close(); throw error as Error;
    }
  }
  private static async openGoals(database: SqlDatabase, userId: string, authorize: (userId: string) => void,
    registry: PiDomainRegistry, clock: () => string, warn: (message: string) => void): Promise<PiGoalTracker | undefined> {
    try {
      return new PiGoalTracker(database, await PiGoalTracker.openPlans(database, userId, authorize), userId, registry,
        clock, warn);
    } catch (error) {
      warn('PersonalIntelligence goal tracking is unavailable: ' + (error as Error).message);
      return undefined;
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
    return HarmonyIntelligenceRuntime.openWithIdentity(context, identity, '个人记忆服务已就绪');
  }
  static close(): void { personalIntelligenceSession.invalidate(); }
}
