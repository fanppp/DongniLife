import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { NutritionSummary } from '../../domain/health/NutritionSummary';
import {
  RecSignals,
  REC_SIGNALS_FILE_TRIP,
  parseSignalDateRange
} from '../RecSignals';
import { RecServiceFactory } from '../RecService';
import {
  TripScenario,
  TRIP_SCENARIO_ID,
  TripFencePayload,
  emptyTripFencePayload,
  normalizeCityName,
  parseTripFencePayload,
  parseTripSignals,
  buildTripSignalId,
  computeTripTtlDays,
  stringifyTripFencePayload
} from './TripScenario';
import {
  recApplyFenceObservation,
  recLocationStateUsable,
  RecLocationCache,
  RecLocationState,
  REC_LOCATION_STATE_VERSION
} from '../LocationLabel';
import { recToSafeContext, recSafeContextLeaks } from '../RecSafe';
import {
  RecCandidate,
  RecContext,
  RecEvalFailure,
  RecScenarioDeps,
  RecSignal,
  RecTrigger,
  REC_TRIGGER_LOCATION_FENCE,
  REC_TRIGGER_TRIP_PLANNED
} from '../RecTypes';

// P3 评测（TripScenarioDesign §10）：围栏基线/迁移/归一化/信号 TTL 与合并/
// payload 解析/三规则/优先序/反馈消费/幂等/脱敏/过期/崩溃恢复/覆盖去 stale/代际保护。
// 分两类：纯函数检查（无 fs）+ 集成检查（需 filesDir）。

// —— 夹具 ——

function tripDeps(signals: RecSignal[], now: Date, locationLabel: string): RecScenarioDeps {
  return {
    filesDir: '',
    readNutritionSummary: (): NutritionSummary | null => null, readHealthMemory: () => [],
    queryEatEvents: (_days: number, _limit: number) => [],
    readSignals: (): RecSignal[] => signals,
    profileLines: (): string[] => [],
    locationLabel: (): string => locationLabel,
    now: (): Date => now
  };
}

function makeTripSignal(id: string, place: string, start: string, end: string,
  now: Date, arrived: boolean = false, arrivedCity: string = '',
  arrivedPois: string[] = []): RecSignal {
  let signal: RecSignal = {
    id: id, kind: 'trip', place: place, order: '',
    time: start + '~' + end,
    detectedAt: now.toISOString(),
    ttlDays: computeTripTtlDays(end, now.getTime())
  };
  if (arrived) {
    signal.arrived = true;
    if (arrivedCity.length > 0) { signal.arrivedCity = arrivedCity; }
    if (arrivedPois.length > 0) { signal.arrivedPois = arrivedPois; }
  }
  return signal;
}

function payloadJson(fenceLabel: string, fenceChanged: boolean, arrivedCity: string,
  pois: string[]): string {
  let p: TripFencePayload = emptyTripFencePayload();
  p.fenceLabel = fenceLabel;
  p.fenceChanged = fenceChanged;
  p.arrivedCity = arrivedCity;
  p.pois = pois;
  return stringifyTripFencePayload(p);
}

// 固定「今天=2026-11-18 周三」时钟
const TODAY = new Date(2026, 10, 18, 9, 0, 0, 0);
const TODAY_KEY = '2026-11-18';
const TOMORROW_KEY = '2026-11-19';

// —— A. 纯函数检查 ——

export function tripPureChecks(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  f = f.concat(checkNormalizeCity());
  f = f.concat(checkFenceBaseline());
  f = f.concat(checkFenceTransition());
  f = f.concat(checkFenceStaleBaseline());
  f = f.concat(checkFenceSchemaUnknown());
  f = f.concat(checkPayloadParse());
  f = f.concat(checkParseTripTime());
  f = f.concat(checkGenerationGuard());
  f = f.concat(checkTripTtlCompute());
  return f;
}

function checkNormalizeCity(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  if (normalizeCityName('杭州市') !== normalizeCityName('杭州')) {
    f.push({ caseName: 'normalize-city-suffix', reason: '杭州市 应等于 杭州' });
  }
  if (normalizeCityName('香港特别行政区') !== normalizeCityName('香港')) {
    f.push({ caseName: 'normalize-city-sar', reason: '香港特别行政区 应等于 香港' });
  }
  if (normalizeCityName(' 杭州 ') !== '杭州') {
    f.push({ caseName: 'normalize-city-trim', reason: 'trim 失败' });
  }
  if (normalizeCityName('ＨＡＮＧＺＨＯＵ') !== normalizeCityName('hangzhou')) {
    f.push({ caseName: 'normalize-city-fullwidth', reason: '全角转半角+小写失败' });
  }
  if (normalizeCityName('杭州市') === normalizeCityName('绍兴')) {
    f.push({ caseName: 'normalize-city-distinct', reason: '杭州 不应等于 绍兴' });
  }
  if (normalizeCityName('市') !== '市') {
    f.push({ caseName: 'normalize-city-single', reason: '单字尾缀不应被剥成空' });
  }
  return f;
}

function checkFenceBaseline(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  let now = TODAY.getTime();
  // 无基线首次观测 → 只建基线不产迁移
  let step = recApplyFenceObservation(null, '在家', now);
  if (step.transition !== null) {
    f.push({ caseName: 'fence-baseline-init', reason: '首次观测不应产迁移' });
  }
  if (step.state.lastLabel !== '在家' || step.state.schemaVersion !== REC_LOCATION_STATE_VERSION) {
    f.push({ caseName: 'fence-baseline-write', reason: '基线应写入 label+version' });
  }
  return f;
}

function checkFenceTransition(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  let t0 = TODAY.getTime();
  // 基线在家（新鲜）
  let s0 = recApplyFenceObservation(null, '在家', t0).state;
  // +1h 离家2km → 迁移
  let s1 = recApplyFenceObservation(s0, '离家2km', t0 + 3600000);
  if (s1.transition === null || s1.transition.fromLabel !== '在家' || s1.transition.toLabel !== '离家2km') {
    f.push({ caseName: 'fence-transition-out', reason: '在家→离家2km 应产迁移' });
  }
  // +2h 回家 → 迁移
  let s2 = recApplyFenceObservation(s1.state, '在家', t0 + 7200000);
  if (s2.transition === null || s2.transition.toLabel !== '在家') {
    f.push({ caseName: 'fence-transition-home', reason: '离家→在家 应产迁移' });
  }
  // 同标签 → 不迁移
  let s3 = recApplyFenceObservation(s2.state, '在家', t0 + 10800000);
  if (s3.transition !== null) {
    f.push({ caseName: 'fence-transition-same', reason: '同标签不应产迁移' });
  }
  return f;
}

function checkFenceStaleBaseline(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  let t0 = TODAY.getTime();
  let s0 = recApplyFenceObservation(null, '离家5km', t0).state;
  // 25h 后（>24h）→ 基线过旧，只重建不迁移
  let stale = recApplyFenceObservation(s0, '在家', t0 + 25 * 3600000);
  if (stale.transition !== null) {
    f.push({ caseName: 'fence-stale-baseline', reason: '基线过旧(25h)不应产迁移' });
  }
  if (recLocationStateUsable(s0, t0 + 25 * 3600000)) {
    f.push({ caseName: 'fence-stale-usable', reason: '25h 基线应判为不可用' });
  }
  return f;
}

function checkFenceSchemaUnknown(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  let bad: RecLocationState = { schemaVersion: 99, lastLabel: '在家', updatedAt: TODAY.toISOString() };
  if (recLocationStateUsable(bad, TODAY.getTime())) {
    f.push({ caseName: 'fence-schema-unknown', reason: 'schemaVersion=99 应视为不可用' });
  }
  let step = recApplyFenceObservation(bad, '离家1km', TODAY.getTime());
  if (step.transition !== null) {
    f.push({ caseName: 'fence-schema-no-transition', reason: '未知版本基线不应产迁移' });
  }
  return f;
}

function checkPayloadParse(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  let good = payloadJson('在家', true, '杭州', ['西湖', '灵隐寺']);
  let p = parseTripFencePayload(good);
  if (p.fenceLabel !== '在家' || !p.fenceChanged || p.arrivedCity !== '杭州' || p.pois.length !== 2) {
    f.push({ caseName: 'payload-parse-good', reason: '合法 payload 解析字段不齐' });
  }
  // 坏 JSON → 空 payload 不 throw
  let bad = parseTripFencePayload('{ not json ');
  if (bad.fenceChanged || bad.arrivedCity.length > 0 || bad.pois.length > 0) {
    f.push({ caseName: 'payload-parse-bad', reason: '坏 JSON 应回落空 payload' });
  }
  // 空串 → 空 payload
  let empty = parseTripFencePayload('');
  if (empty.fenceChanged) {
    f.push({ caseName: 'payload-parse-empty', reason: '空串应回落空 payload' });
  }
  // 类型错字段被忽略
  let wrongType = parseTripFencePayload('{"fenceLabel":123,"pois":"notarray","arrivedCity":"北京"}');
  if (wrongType.fenceLabel !== '' || wrongType.pois.length !== 0 || wrongType.arrivedCity !== '北京') {
    f.push({ caseName: 'payload-parse-typecheck', reason: '类型错字段应逐字段忽略' });
  }
  return f;
}

function checkParseTripTime(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  if (parseSignalDateRange('2026-11-20~2026-11-22') === null) {
    f.push({ caseName: 'parse-range-good', reason: '合法区间应解析成功' });
  }
  if (parseSignalDateRange('bad') !== null) {
    f.push({ caseName: 'parse-range-bad', reason: '坏格式应返回 null' });
  }
  if (parseSignalDateRange('2026-11-22~2026-11-20') !== null) {
    f.push({ caseName: 'parse-range-reversed', reason: 'end<start 应返回 null' });
  }
  if (parseSignalDateRange('2026-02-31~2026-03-01') === null) {
    f.push({ caseName: 'parse-range-note', reason: '注：溢出日期由 Date 归一化，格式合法即通过（记录）' });
  }
  // parseTripSignals 丢弃坏信号
  let signals: RecSignal[] = [
    makeTripSignal('t1', '杭州', '2026-11-20', '2026-11-22', TODAY),
    { id: 't2', kind: 'trip', place: '坏', order: '', time: 'nope', detectedAt: TODAY.toISOString() }
  ];
  let parsed = parseTripSignals(signals);
  if (parsed.length !== 1 || parsed[0].signal.id !== 't1') {
    f.push({ caseName: 'parse-trip-signals-drop', reason: '坏区间信号应被丢弃只留 t1' });
  }
  return f;
}

function checkGenerationGuard(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  RecLocationCache.clear();
  let gen0 = RecLocationCache.generation();
  let committed = RecLocationCache.commitIfCurrent(gen0, '在家', Date.now());
  if (!committed || RecLocationCache.cachedLabel() !== '在家') {
    f.push({ caseName: 'gen-commit', reason: '同代际写回应成功' });
  }
  // clear → bump 代际；旧代际写回应被丢弃
  RecLocationCache.clear();
  if (RecLocationCache.cachedLabel() !== '') {
    f.push({ caseName: 'gen-clear-label', reason: 'clear 后 cachedLabel 应空' });
  }
  let staleCommit = RecLocationCache.commitIfCurrent(gen0, '在公司', Date.now());
  if (staleCommit || RecLocationCache.cachedLabel() !== '') {
    f.push({ caseName: 'gen-stale-commit', reason: '旧代际写回应被丢弃' });
  }
  if (RecLocationCache.isCurrent(gen0)) {
    f.push({ caseName: 'gen-iscurrent', reason: '旧代际 isCurrent 应 false' });
  }
  return f;
}

function checkTripTtlCompute(): RecEvalFailure[] {
  let f: RecEvalFailure[] = [];
  // endDate 明天 → ttl 约 2 天（end+1天 - now）
  let ttl = computeTripTtlDays(TOMORROW_KEY, TODAY.getTime());
  if (ttl < 1 || ttl > 3) {
    f.push({ caseName: 'ttl-compute', reason: 'ttl 折算异常: ' + ttl });
  }
  // 超长 clamp 60
  if (computeTripTtlDays('2099-01-01', TODAY.getTime()) !== 60) {
    f.push({ caseName: 'ttl-clamp-max', reason: '超长应 clamp 60' });
  }
  return f;
}

// —— B. 集成检查（需 filesDir） ——

export async function tripIntegrationChecks(storage: DataManagerStorage,
  filesDir: string, createService: RecServiceFactory): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  f = f.concat(await checkSignalFileGuard(storage, filesDir));
  f = f.concat(await checkTripSignalTtl(storage, filesDir));
  f = f.concat(await checkArrivalMerge(storage, filesDir));
  f = f.concat(await checkConsumeOverlapping(storage, filesDir));
  f = f.concat(await checkRuleCandidates());
  f = f.concat(await checkFeedbackConsume(storage, filesDir));
  f = f.concat(await checkIdempotency(storage, filesDir, createService));
  f = f.concat(await checkDesensitize());
  f = f.concat(await checkExpire());
  return f;
}

async function checkSignalFileGuard(storage: DataManagerStorage, filesDir: string): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let threw = false;
  try {
    new RecSignals(filesDir + '/rec-trip-guard', storage, 'recommend/signals/evil.json');
  } catch (e) {
    threw = true;
  }
  if (!threw) {
    f.push({ caseName: 'signal-file-guard', reason: '非受控文件名应 throw' });
  }
  return f;
}

async function checkTripSignalTtl(storage: DataManagerStorage, filesDir: string): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let dir = filesDir + '/rec-trip-ttl';
  let signals = new RecSignals(dir, storage, REC_SIGNALS_FILE_TRIP);
  let now = TODAY.getTime();
  // ttlDays=5 的信号：4 天后在、6 天后清
  let s5: RecSignal = makeTripSignal('ttl5', '杭州', TODAY_KEY, TOMORROW_KEY, TODAY);
  s5.detectedAt = new Date(now).toISOString();
  s5.ttlDays = 5;
  signals.add(s5);
  if (signals.load(now + 4 * 24 * 3600000).filter((s: RecSignal): boolean => s.id === 'ttl5').length !== 1) {
    f.push({ caseName: 'trip-ttl-within', reason: 'ttlDays=5 第4天应仍在' });
  }
  if (signals.load(now + 6 * 24 * 3600000).filter((s: RecSignal): boolean => s.id === 'ttl5').length !== 0) {
    f.push({ caseName: 'trip-ttl-expired', reason: 'ttlDays=5 第6天应被清' });
  }
  // 非法 ttlDays 回落 3
  let bad: RecSignal = makeTripSignal('ttlbad', 'X', TODAY_KEY, TODAY_KEY, TODAY);
  bad.ttlDays = 99;
  signals.add(bad);
  if (signals.load(now + 4 * 24 * 3600000).filter((s: RecSignal): boolean => s.id === 'ttlbad').length !== 0) {
    f.push({ caseName: 'trip-ttl-invalid-fallback', reason: 'ttlDays=99 应回落 3 天（第4天已清）' });
  }
  return f;
}

async function checkArrivalMerge(storage: DataManagerStorage, filesDir: string): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let dir = filesDir + '/rec-trip-merge';
  let signals = new RecSignals(dir, storage, REC_SIGNALS_FILE_TRIP);
  // 先落一条已到达信号
  signals.add(makeTripSignal('m1', '杭州', TODAY_KEY, TOMORROW_KEY, TODAY, true, '杭州', ['西湖']));
  // 重存同 id（save_trip 语义：不带到达字段）→ 到达状态应保留
  signals.add(makeTripSignal('m1', '杭州', TODAY_KEY, TOMORROW_KEY, TODAY, false));
  let loaded = signals.load(TODAY.getTime());
  let m1 = loaded.filter((s: RecSignal): boolean => s.id === 'm1')[0];
  if (m1 === undefined) {
    f.push({ caseName: 'merge-missing', reason: 'm1 丢失' });
    return f;
  }
  if (m1.arrived !== true) {
    f.push({ caseName: 'merge-arrived-keep', reason: '重存应保留 arrived=true' });
  }
  if (m1.arrivedCity !== '杭州' || m1.arrivedPois === undefined || m1.arrivedPois.length !== 1) {
    f.push({ caseName: 'merge-arrival-fields-keep', reason: '重存应保留 arrivedCity/arrivedPois' });
  }
  return f;
}

async function checkConsumeOverlapping(storage: DataManagerStorage, filesDir: string): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let dir = filesDir + '/rec-trip-overlap';
  let signals = new RecSignals(dir, storage, REC_SIGNALS_FILE_TRIP);
  // 旧行程：杭州 11-18~11-20（已到达）
  signals.add(makeTripSignal('old', '杭州', '2026-11-18', '2026-11-20', TODAY, true, '杭州', ['西湖']));
  // 不重叠行程：北京 12-01~12-03
  signals.add(makeTripSignal('far', '北京', '2026-12-01', '2026-12-03', TODAY));
  // save_trip 覆盖：新目的地上海，区间 11-19~11-21（与 old 重叠）
  signals.consumeOverlapping('2026-11-19', '2026-11-21', 'new');
  signals.add(makeTripSignal('new', '上海', '2026-11-19', '2026-11-21', TODAY));
  let loaded = signals.load(TODAY.getTime());
  let ids = loaded.map((s: RecSignal): string => s.id);
  if (ids.indexOf('old') >= 0) {
    f.push({ caseName: 'overlap-old-removed', reason: '重叠旧行程 old 应被删除' });
  }
  if (ids.indexOf('far') < 0) {
    f.push({ caseName: 'overlap-far-kept', reason: '不重叠行程 far 应保留' });
  }
  if (ids.indexOf('new') < 0) {
    f.push({ caseName: 'overlap-new-added', reason: '新行程 new 应存在' });
  }
  return f;
}

async function checkRuleCandidates(): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let scenario = new TripScenario(new DataManagerStorage(), (): string => '');

  // R1 明天出发（未到达）→ trip_planned
  let sTomorrow = makeTripSignal('r1', '杭州', TOMORROW_KEY, '2026-11-21', TODAY);
  let ctx1 = await scenario.assemble(tripDeps([sTomorrow], TODAY, ''), {
    kind: REC_TRIGGER_TRIP_PLANNED, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(), payload: ''
  });
  let c1 = scenario.ruleCandidates(ctx1);
  if (c1.length !== 1 || c1[0].id !== 'trip-pre-r1' || c1[0].evidence[0].ref !== 'signal-r1') {
    f.push({ caseName: 'r1-pre-trip', reason: '明天出发应出 R1 trip-pre，got ' + c1.length });
  }
  // arrived=true → 不出 R1（无到达 payload 时也无 R2）
  let sArrivedNoPayload = makeTripSignal('r1b', '杭州', TOMORROW_KEY, '2026-11-21', TODAY, true, '杭州', ['西湖']);
  let ctx1b = await scenario.assemble(tripDeps([sArrivedNoPayload], TODAY, ''), {
    kind: REC_TRIGGER_TRIP_PLANNED, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(), payload: ''
  });
  if (scenario.ruleCandidates(ctx1b).length !== 0) {
    f.push({ caseName: 'r1-arrived-suppress', reason: 'arrived=true 不应出 R1' });
  }

  // R2 到达（arrivedCity 匹配 + pois 非空）
  let sTrip = makeTripSignal('r2', '杭州', TODAY_KEY, '2026-11-21', TODAY, true, '杭州', ['西湖', '灵隐寺']);
  let ctx2 = await scenario.assemble(tripDeps([sTrip], TODAY, ''), {
    kind: REC_TRIGGER_LOCATION_FENCE, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(),
    payload: payloadJson('', false, '杭州市', ['西湖', '灵隐寺'])
  });
  let c2 = scenario.ruleCandidates(ctx2);
  if (c2.length !== 1 || c2[0].id !== 'trip-in-r2') {
    f.push({ caseName: 'r2-arrived', reason: '到达应出 R2 trip-in，got ' + c2.length });
  }
  if (c2.length === 1 && c2[0].desc.indexOf('西湖') < 0) {
    f.push({ caseName: 'r2-desc-poi', reason: 'R2 desc 应含 POI 名' });
  }
  // pois 空 → 无候选
  let ctx2b = await scenario.assemble(tripDeps([sTrip], TODAY, ''), {
    kind: REC_TRIGGER_LOCATION_FENCE, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(),
    payload: payloadJson('', false, '杭州市', [])
  });
  if (scenario.ruleCandidates(ctx2b).length !== 0) {
    f.push({ caseName: 'r2-empty-pois', reason: 'pois 空不应出 R2' });
  }
  // 城市不匹配 → 无候选
  let ctx2c = await scenario.assemble(tripDeps([sTrip], TODAY, ''), {
    kind: REC_TRIGGER_LOCATION_FENCE, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(),
    payload: payloadJson('', false, '绍兴', ['鲁迅故里'])
  });
  let c2c = scenario.ruleCandidates(ctx2c).filter((c: RecCandidate): boolean => c.id === 'trip-in-r2');
  if (c2c.length !== 0) {
    f.push({ caseName: 'r2-city-mismatch', reason: '城市不匹配不应出 R2' });
  }

  // R3 到家联动（fenceChanged + 在家 + 明天有行程）
  let sR3 = makeTripSignal('r3', '上海', TOMORROW_KEY, '2026-11-21', TODAY);
  let ctx3 = await scenario.assemble(tripDeps([sR3], TODAY, '在家'), {
    kind: REC_TRIGGER_LOCATION_FENCE, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(),
    payload: payloadJson('在家', true, '', [])
  });
  let c3 = scenario.ruleCandidates(ctx3);
  let home = c3.filter((c: RecCandidate): boolean => c.id === 'trip-home-r3');
  if (home.length !== 1) {
    f.push({ caseName: 'r3-home', reason: '到家+明天行程应出 R3 trip-home' });
  }
  // fenceChanged=false → 不出 R3
  let ctx3b = await scenario.assemble(tripDeps([sR3], TODAY, '在家'), {
    kind: REC_TRIGGER_LOCATION_FENCE, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(),
    payload: payloadJson('在家', false, '', [])
  });
  if (scenario.ruleCandidates(ctx3b).filter((c: RecCandidate): boolean => c.id === 'trip-home-r3').length !== 0) {
    f.push({ caseName: 'r3-no-change', reason: 'fenceChanged=false 不应出 R3' });
  }

  // 优先序：同信号满足 R1(今天出发) 与 R2(已到达) → 只出 R2
  let sPri = makeTripSignal('pri', '杭州', TODAY_KEY, '2026-11-21', TODAY, true, '杭州', ['西湖']);
  let ctxPri = await scenario.assemble(tripDeps([sPri], TODAY, ''), {
    kind: REC_TRIGGER_LOCATION_FENCE, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(),
    payload: payloadJson('', false, '杭州', ['西湖'])
  });
  let cPri = scenario.ruleCandidates(ctxPri);
  if (cPri.length !== 1 || cPri[0].id !== 'trip-in-pri') {
    f.push({ caseName: 'rule-priority', reason: '已到达应只出 R2 不出 R1，got ' + cPri.map((c: RecCandidate): string => c.id).join(',') });
  }
  return f;
}

async function checkFeedbackConsume(storage: DataManagerStorage, filesDir: string): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let dir = filesDir + '/rec-trip-fb';
  let signals = new RecSignals(dir, storage, REC_SIGNALS_FILE_TRIP);
  signals.add(makeTripSignal('fb', '杭州', TODAY_KEY, '2026-11-21', TODAY, true, '杭州', ['西湖']));
  let scenario = new TripScenario(storage, (): string => dir);
  // R1 completed → 不消费
  let r1: RecCandidate = {
    id: 'trip-pre-fb', scenarioId: TRIP_SCENARIO_ID, title: 't', desc: 'd', reason: 'r',
    topic: 'trip-pre-fb', evidence: [], category: 'trip', generatedBy: 'rule-template'
  };
  scenario.onFeedback('completed', r1);
  if (signals.load(TODAY.getTime()).length !== 1) {
    f.push({ caseName: 'fb-r1-keep', reason: 'R1 completed 不应消费信号' });
  }
  // R2 completed → 消费
  let r2: RecCandidate = {
    id: 'trip-in-fb', scenarioId: TRIP_SCENARIO_ID, title: 't', desc: 'd', reason: 'r',
    topic: 'trip-in-fb', evidence: [], category: 'trip', generatedBy: 'rule-template'
  };
  scenario.onFeedback('completed', r2);
  if (signals.load(TODAY.getTime()).length !== 0) {
    f.push({ caseName: 'fb-r2-consume', reason: 'R2 completed 应消费信号' });
  }
  return f;
}

async function checkIdempotency(storage: DataManagerStorage, filesDir: string, createService: RecServiceFactory): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let dir = filesDir + '/rec-trip-idem';
  let sTrip = makeTripSignal('idem', '杭州', TOMORROW_KEY, '2026-11-21', TODAY);
  let clock = (): number => TODAY.getTime();
  let service = createService(storage, dir,
    (_sid: string): RecScenarioDeps => tripDeps([sTrip], TODAY, ''), clock);
  service.register(new TripScenario(storage, (): string => dir));
  let trigger: RecTrigger = {
    kind: REC_TRIGGER_TRIP_PLANNED, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(), payload: ''
  };
  let run1 = await service.onTrigger(trigger);
  if (!run1.triggered || run1.reused) {
    f.push({ caseName: 'idem-first', reason: '首次应触发生成' });
  }
  let run2 = await service.onTrigger(trigger);
  if (!run2.reused) {
    f.push({ caseName: 'idem-reuse', reason: '同 contextHash 应复用' });
  }
  return f;
}

async function checkDesensitize(): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let scenario = new TripScenario(new DataManagerStorage(), (): string => '');
  let sTrip = makeTripSignal('dz', '杭州西湖风景区', TODAY_KEY, '2026-11-21', TODAY, true, '杭州', ['断桥残雪']);
  let ctx = await scenario.assemble(tripDeps([sTrip], TODAY, '在家'), {
    kind: REC_TRIGGER_LOCATION_FENCE, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(),
    payload: payloadJson('在家', false, '杭州', ['断桥残雪'])
  });
  let safe = recToSafeContext(ctx);
  let leaks = recSafeContextLeaks(safe, ['杭州西湖风景区', '断桥残雪', '杭州']);
  if (leaks.length > 0) {
    f.push({ caseName: 'desensitize-leak', reason: 'SafeContext 泄漏原文: ' + leaks.join(',') });
  }
  if (scenario.llmPrompt(safe) !== null) {
    f.push({ caseName: 'llm-prompt-null', reason: 'trip llmPrompt 应恒返回 null' });
  }
  return f;
}

async function checkExpire(): Promise<RecEvalFailure[]> {
  let f: RecEvalFailure[] = [];
  let scenario = new TripScenario(new DataManagerStorage(), (): string => '');
  let sTrip = makeTripSignal('ex', '杭州', TOMORROW_KEY, '2026-11-21', TODAY);
  let ctx = await scenario.assemble(tripDeps([sTrip], TODAY, ''), {
    kind: REC_TRIGGER_TRIP_PLANNED, scenarioId: TRIP_SCENARIO_ID, firedAt: TODAY.toISOString(), payload: ''
  });
  let r1: RecCandidate = {
    id: 'trip-pre-ex', scenarioId: TRIP_SCENARIO_ID, title: 't', desc: 'd', reason: 'r',
    topic: 'trip-pre-ex', evidence: [{ ref: 'signal-ex', label: 'x' }], category: 'trip', generatedBy: 'rule-template'
  };
  let exp = scenario.expiresAt(ctx, r1);
  // R1 = startDate(明天=11-19) 当天 23:59 本地
  let expDate = new Date(exp);
  if (expDate.getFullYear() !== 2026 || expDate.getMonth() !== 10 || expDate.getDate() !== 19 ||
    expDate.getHours() !== 23) {
    f.push({ caseName: 'expire-r1', reason: 'R1 过期应为 startDate 23:59 本地，got ' + exp });
  }
  return f;
}
