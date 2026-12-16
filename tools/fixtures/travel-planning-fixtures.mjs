// 旅游规划测试的共享夹具：城市、地点、日期与常用假实现集中在这里，
// 各测试文件只引用这些标识，不在用例里重复书写具体地点、城市或日期。
import { addBriefDays, applyBriefChanges, createBrief } from '../../entry/src/main/ets/domain/travel/PlanningBrief.ts';
import { travelStraightMeters } from '../../entry/src/main/ets/domain/travel/TripScheduler.ts';

export const NOW = '2026-12-14T08:00:00.000Z';
export const CITY = { chengdu: '成都', chongqing: '重庆', other: '西安' };
export const TRIP = {
  start: '2027-04-04', switchDay: '2027-04-06', end: '2027-04-07', laterStart: '2027-04-10', laterEnd: '2027-04-13',
  shortEnd: '2027-04-05', dateList: ['2027-04-04', '2027-04-05', '2027-04-06', '2027-04-07']
};
export const STAYS = [
  { city: CITY.chengdu, startDate: TRIP.start, endDate: addBriefDays(TRIP.switchDay, -1) },
  { city: CITY.chongqing, startDate: TRIP.switchDay, endDate: TRIP.end }
];
export const SPOT = {
  wuhou: { name: '武侯祠', city: CITY.chengdu, latitude: 30.6448, longitude: 104.0472 },
  kuanzhai: { name: '宽窄巷子', city: CITY.chengdu, latitude: 30.669, longitude: 104.0553 },
  renmin: { name: '人民公园', city: CITY.chengdu, latitude: 30.6627, longitude: 104.056 },
  hotpotFirst: { name: '小龙坎火锅', city: CITY.chengdu, latitude: 30.65, longitude: 104.05 },
  hotpotSecond: { name: '蜀大侠火锅', city: CITY.chengdu, latitude: 30.655, longitude: 104.06 },
  jinli: { name: '锦里', city: CITY.chengdu, latitude: 30.643, longitude: 104.047 },
  dufu: { name: '杜甫草堂', city: CITY.chengdu, latitude: 30.659, longitude: 104.025 },
  wenshu: { name: '文殊院', city: CITY.chengdu, latitude: 30.675, longitude: 104.075 },
  dujiangyan: { name: '都江堰', city: CITY.chengdu, latitude: 31, longitude: 103.6 },
  hongya: { name: '洪崖洞', city: CITY.chongqing, latitude: 29.565, longitude: 106.578 },
  ciqikou: { name: '磁器口', city: CITY.chongqing, latitude: 29.58, longitude: 106.453 },
  jiefangbei: { name: '解放碑', city: CITY.chongqing, latitude: 29.557, longitude: 106.576 },
  chongqingHotpot: { name: '重庆火锅', city: CITY.chongqing, latitude: 29.56, longitude: 106.57 }
};
export const INTEREST = { food: '火锅' };
export const MISSING_SPOT = { name: '不存在的景点', city: CITY.chengdu };
export const ACCOUNT = 'account-a';
export const SESSION = { sessionId: 'travel-session' };
export const PACE = { relaxed: 'relaxed', balanced: 'balanced', packed: 'packed' };
export const JOURNEY = { arrival: { clock: '08:00', mode: 'train' }, departure: { clock: '23:59', mode: 'train' } };

/** 高德评分的几档取值：可选地点默认采用 4.5 分及以上的。 */
export const RATING = { good: 4.6, average: 4.2, low: 3.6 };
/** 默认停留时间（分钟）：必去点与可选点在用例里的常用取值。 */
export const DWELL = { short: 60, standard: 90, long: 120 };

export function poi(spot, priority = 'optional', dwellMinutes = DWELL.standard, extra = {}) {
  return { key: 'poi:' + spot.name, name: spot.name, city: spot.city, poiId: 'poi:' + spot.name, address: spot.city + '地址',
    latitude: spot.latitude, longitude: spot.longitude, priority, topic: '', dwellMinutes,
    basis: priority === 'must' ? '用户必去' : '兴趣', rating: RATING.good, ...extra };
}
export const visitId = key => 'visit:' + key;
export const mustId = index => 'must-' + index;
export const searchCall = (city, keyword) => 'search:' + city + ':' + keyword;

export const WUHOU = poi(SPOT.wuhou, 'must', DWELL.long);
export const KUANZHAI = poi(SPOT.kuanzhai);
export const RENMIN = poi(SPOT.renmin);
export const HOTPOT_A = poi(SPOT.hotpotFirst, 'optional', DWELL.standard, { topic: INTEREST.food });
export const HOTPOT_B = poi(SPOT.hotpotSecond, 'optional', DWELL.standard, { topic: INTEREST.food });
export const HONGYA = poi(SPOT.hongya, 'must', DWELL.standard);
export const JIEFANGBEI = poi(SPOT.jiefangbei, 'optional', DWELL.short);

/** 高德返回的地点类别：景点、展馆、餐饮，以及游客不会专程前往的车站。 */
export const CATEGORY = { scenic: '风景名胜;风景名胜;国家级景点', museum: '科教文化服务;博物馆;博物馆',
  food: '餐饮服务;中餐厅;四川菜(川菜)', metro: '交通设施服务;地铁站;地铁站' };
/** 没有攻略参考时，规划管线按这个通用游览关键词在地图上找景点。 */
export const FALLBACK_TOPIC = { keyword: '旅游', topic: '观光' };
/** 名称里带必去点名字、但只是车站的地点，用来验证不会被当成景点。 */
export const METRO_STOP = { name: SPOT.wuhou.name + '(地铁站)', city: CITY.chengdu, latitude: 30.645, longitude: 104.0475 };

/** 假地图：按“城市 → 关键词 → 地点”返回固定结果。 */
export const MAP_PLACES = {
  [CITY.chengdu]: {
    [SPOT.wuhou.name]: [{ ...WUHOU, category: CATEGORY.museum }, poi(METRO_STOP, 'optional', DWELL.short, { category: CATEGORY.metro })],
    [SPOT.kuanzhai.name]: [{ ...KUANZHAI, category: CATEGORY.scenic }],
    [INTEREST.food]: [{ ...HOTPOT_A, category: CATEGORY.food }, { ...HOTPOT_B, category: CATEGORY.food }],
    [SPOT.jinli.name]: [poi(SPOT.jinli, 'optional', DWELL.short)],
    [SPOT.dufu.name]: [poi(SPOT.dufu, 'optional', DWELL.long, { category: CATEGORY.scenic })],
    [SPOT.wenshu.name]: [poi(SPOT.wenshu, 'optional', DWELL.standard, { category: CATEGORY.museum })],
    [FALLBACK_TOPIC.keyword]: [poi(SPOT.dufu, 'optional', DWELL.long, { category: CATEGORY.scenic }),
      poi(SPOT.wenshu, 'optional', DWELL.standard, { category: CATEGORY.museum })]
  },
  [CITY.chongqing]: { [SPOT.hongya.name]: [{ ...HONGYA, category: CATEGORY.scenic }], [SPOT.jiefangbei.name]: [JIEFANGBEI],
    [INTEREST.food]: [poi(SPOT.chongqingHotpot)],
    [SPOT.ciqikou.name]: [poi(SPOT.ciqikou, 'optional', DWELL.long, { category: CATEGORY.scenic })],
    [FALLBACK_TOPIC.keyword]: [poi(SPOT.ciqikou, 'optional', DWELL.long, { category: CATEGORY.scenic })] }
};

/** 假攻略参考：按“城市 → 推荐地点”返回固定清单，并记录收到的请求。 */
export function fakeGuide(suggestionsByCity = {}) {
  const guide = { calls: [], cancelled: false, ...{
    async suggest(request) { guide.calls.push(request); return suggestionsByCity[request.city] ?? []; },
    cancel() { guide.cancelled = true; }
  } };
  return guide;
}

/** 假路线：按直线距离以固定步速折算步行分钟数。 */
const WALK_METERS_PER_MINUTE = 80;
export const walkRoute = (from, to) => {
  const meters = travelStraightMeters(from.latitude, from.longitude, to.latitude, to.longitude);
  return { minutes: Math.ceil(meters / WALK_METERS_PER_MINUTE), meters, exact: true };
};

export function fakeMap(overrides = {}) {
  const calls = [];
  return { calls, ...{
    async searchPlaces(city, keyword) { calls.push(searchCall(city, keyword)); return (MAP_PLACES[city] ?? {})[keyword] ?? []; },
    async forecast(city) { calls.push('forecast:' + city); return TRIP.dateList.map(date => ({ date, city, text: '多云 15~24℃' })); },
    async route(from, to) { calls.push('route'); return walkRoute(from, to); },
    async searchRestaurants(latitude, longitude, radiusMeters) { calls.push('restaurants:' + radiusMeters.toString()); return []; }
  }, ...overrides };
}

export const signal = () => ({ cancelled: false, throwIfCancelled() {} });
export const progress = () => { const phases = []; return { phases, async phase(phase) { phases.push(phase); } }; };
export const day = (date, city, startTime = '09:00', endTime = '18:00') => ({ date, city, startTime, endTime });
export const input = (days, places, extra = {}) => ({ days, places, transfers: [], route: walkRoute, transport: 'walk',
  pace: PACE.balanced, interests: [], avoid: [], budgetCny: 0, ...extra });
export const hardCodes = issues => issues.filter(issue => issue.severity === 'hard').map(issue => issue.code);
export const visitTitles = result => result.steps.filter(step => step.kind === 'visit').map(step => step.title);

/** 城市与日期都已齐全的需求：两个城市各两天。 */
export function readyBrief(id = 'brief-1') {
  let brief = createBrief(id, 'plan-of-' + id, NOW);
  brief = applyBriefChanges(brief, 0, { cities: [{ city: CITY.chengdu }, { city: CITY.chongqing }] }, NOW).brief;
  brief = applyBriefChanges(brief, 1, { startDate: TRIP.start, durationDays: TRIP.dateList.length }, NOW).brief;
  return applyBriefChanges(brief, 2, { cities: [{ city: CITY.chengdu, days: 2 }, { city: CITY.chongqing, days: 2 }], ...JOURNEY }, NOW).brief;
}

/** 在齐全的需求上加入兴趣、必去点和建议地点。 */
export function plannedBrief(id = 'brief-1') {
  const brief = readyBrief(id);
  return applyBriefChanges(brief, brief.version, { interests: [INTEREST.food],
    mustVisit: [{ name: SPOT.wuhou.name, city: CITY.chengdu }, { name: SPOT.hongya.name, city: CITY.chongqing }],
    suggestions: [{ name: SPOT.kuanzhai.name, city: CITY.chengdu }] }, NOW).brief;
}

// —— 应用服务的测试替身：内存存储、立即执行的 Harness、可检查的偏好端口 ——

import { TravelPlanningService } from '../../entry/src/main/ets/domain/travel/TravelPlanningService.ts';

/** 等待规划结果的时长（毫秒）：默认等任务结束。 */
export const SHORT_WAIT_MS = 500;
/** 不等待规划结果，用于验证任务仍在进行中的场景。 */
export const NO_WAIT_MS = 0;
const TASK_ACTIVE_STATES = ['queued', 'running'];

/** 与真实存储一致：写入和读取都是副本，调用方拿到的对象之后被修改不会影响已保存的数据。 */
export function fakeStore() {
  const data = { briefs: [], plans: [], drafts: [], tasks: [], events: {}, attempts: {}, bindings: {} };
  const clone = value => value === undefined || value === null ? value : structuredClone(value);
  const replaceIn = (list, key, item) => list.filter(x => x[key] !== item[key]).concat([clone(item)]);
  const copyList = list => list.map(item => clone(item));
  return {
    data,
    loadBriefs: () => copyList(data.briefs),
    saveBrief: brief => { data.briefs = replaceIn(data.briefs, 'id', brief); },
    loadPlans: () => copyList(data.plans),
    savePlan: plan => { data.plans = replaceIn(data.plans, 'id', plan); },
    loadPlanDrafts: () => copyList(data.drafts),
    savePlanDraft: draft => { data.drafts = replaceIn(data.drafts, 'planId', draft); },
    removePlanDraft: planId => { data.drafts = data.drafts.filter(x => x.planId !== planId); },
    loadTasks: () => copyList(data.tasks),
    saveTask: record => { data.tasks = replaceIn(data.tasks, 'taskId', record); },
    appendTaskEvent: event => { (data.events[event.taskId] ??= []).push(clone(event)); },
    loadTaskEvents: (taskId, after) => (data.events[taskId] ?? []).filter(event => event.seq > after).map(event => clone(event)),
    loadAttemptState: taskId => clone(data.attempts[taskId] ?? null),
    saveAttemptState: (taskId, state) => { data.attempts[taskId] = clone(state); },
    loadSessionBinding: sessionId => clone(data.bindings[sessionId] ?? null),
    saveSessionBinding: binding => { data.bindings[binding.sessionId] = clone(binding); },
    removeBriefBindings: id => {
      for (const key of Object.keys(data.bindings)) if (data.bindings[key].briefId === id) delete data.bindings[key];
    },
    listSessionBindings: () => Object.values(data.bindings).map(binding => clone(binding))
  };
}

/** 立即运行执行器并记录提交与取消；取消时置位传给执行器的信号。 */
export function fakeHarness() {
  const harness = { calls: [], signals: {} };
  harness.submit = async (taskId, _sessionId, goal, executor) => {
    harness.calls.push({ taskId, goal });
    const signal = { cancelled: false, throwIfCancelled() { if (this.cancelled) throw new Error('cancelled'); } };
    harness.signals[taskId] = signal;
    try {
      await executor(signal);
      return 'completed';
    } catch (error) {
      return signal.cancelled ? 'cancelled_by_user' : 'failed';
    }
  };
  harness.cancel = taskId => {
    harness.calls.push({ cancel: taskId });
    if (harness.signals[taskId] !== undefined) harness.signals[taskId].cancelled = true;
    return true;
  };
  return harness;
}

export function fakePreferences() {
  const preferences = { list: [], remembered: [], forgotten: [] };
  preferences.read = async () => preferences.list;
  preferences.remember = async statement => { preferences.remembered.push(statement); };
  preferences.forget = async memoryId => { preferences.forgotten.push(memoryId); };
  return preferences;
}

let idSequence = 0;

/** 组装一份使用测试替身的规划服务；overrides 可以替换其中的任意依赖。 */
export function travelEnvironment(overrides = {}) {
  const store = fakeStore();
  const harness = fakeHarness();
  const preferences = fakePreferences();
  const deps = { store, harness, map: fakeMap(), preferences, accountKey: () => ACCOUNT, now: () => NOW,
    nextId: prefix => prefix + '-' + (++idSequence).toString(), confirmWaitMs: SHORT_WAIT_MS, ...overrides };
  return { service: new TravelPlanningService(deps), store, harness, preferences, deps };
}

/** 让事件循环推进一轮。 */
export const tick = () => new Promise(resolve => setTimeout(resolve, 0));

/** 等一个后台任务离开排队与运行状态，返回最终的任务记录。 */
export async function settled(env, taskId) {
  const deadline = Date.now() + SHORT_WAIT_MS * 4;
  let record = env.store.data.tasks.find(item => item.taskId === taskId);
  while (record !== undefined && TASK_ACTIVE_STATES.includes(record.state) && Date.now() < deadline) {
    await tick();
    record = env.store.data.tasks.find(item => item.taskId === taskId);
  }
  return record;
}
