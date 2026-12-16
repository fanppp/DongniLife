import test from 'node:test';
import assert from 'node:assert/strict';
import { applyBriefChanges, cloneBrief, createBrief } from '../entry/src/main/ets/domain/travel/PlanningBrief.ts';
import { emptyTravelCheckpoint, runTravelPlanning } from '../entry/src/main/ets/domain/travel/TravelPlanningPipeline.ts';
import { checkSchedule, scheduleTrip, travelMinutes } from '../entry/src/main/ets/domain/travel/TripScheduler.ts';
import { prepareTripPlan, cloneTripPlan } from '../entry/src/main/ets/domain/travel/TripPlan.ts';
import { travelPlanPageView } from '../entry/src/main/ets/domain/travel/TravelJourneyView.ts';
import { CITY, CATEGORY, JOURNEY, NOW, TRIP, WUHOU, day, fakeGuide, fakeMap, input, signal, progress } from './fixtures/travel-planning-fixtures.mjs';

const city = CITY.chengdu;
const brief = (changes = {}) => applyBriefChanges(createBrief('b', 'p', NOW), 0, {
  cities: [{ city }], startDate: TRIP.start, durationDays: 1, ...JOURNEY, ...changes
}, NOW).brief;
const run = (requirements, searchPlaces, guide) => runTravelPlanning(
  { brief: cloneBrief(requirements), checkpoint: emptyTravelCheckpoint() }, fakeMap({ searchPlaces }), signal(), progress(), guide);
const mountain = { ...WUHOU, name: '青城山', category: CATEGORY.scenic };

test('成都实测：武侯祠匹配主馆，宽窄巷子内的小路不另占一站', async () => {
  const places = ['成都武侯祠博物馆','武侯祠锦里中心','宽窄巷子景区-窄径','宽窄巷子景区'].map((name,i) =>
    ({...WUHOU, name, poiId:'poi'+i, category:i===0?CATEGORY.museum:CATEGORY.scenic}));
  const result = await run(brief({mustVisit:[{city,name:'武侯祠'}]}),async () => places);
  assert.equal(result.kind,'draft');
  assert.equal(result.steps.find(s => s.required && s.kind==='visit').title,places[0].name);
  assert.ok(!result.steps.some(s => s.title.includes('窄径')));
});
const must = { city, name: mountain.name, durationMinutes: 180 };

test('同名异地及内部设施剔除，同一景点保留一次用户指定的完整游览', async () => {
  const guide = fakeGuide({ [city]: [{ name: mountain.name, dwellMinutes: 60, topic: '观光', reason: '山景' }] });
  const result = await run(brief({ mustVisit: [{ ...must, bookingState: 'confirmed' }], companions: '父母，少走路' }),
    async () => [mountain, { ...mountain, city: '重庆', poiId: 'wrong' }, { ...mountain, name: '青城山南门', poiId: 'gate' }], guide);
  assert.equal(result.kind, 'draft');
  const visits = result.steps.filter(step => step.kind === 'visit');
  assert.equal(visits.length, 1);
  assert.equal(visits[0].durationMinutes, 180);
  assert.equal(visits[0].bookingState, 'confirmed');
  assert.equal(guide.calls[0].startDate, TRIP.start);
  assert.match(guide.calls[0].companions, /少走路/);
  assert.match(result.days[0].transport, /山路/);
});

test('预约不可用时必去需确认，可选剔除，同城分类不足保留空档', async () => {
  const search = async (_, keyword) => keyword.endsWith('博物馆') ?
    [{ ...WUHOU, category: CATEGORY.museum, poiId: 'museum' }] : [{ ...mountain, bookingState: 'unavailable' }];
  const blocked = await run(brief({ mustVisit: [must] }), search);
  assert.equal(blocked.kind, 'waiting');
  assert.match(blocked.waitingFor[0].message, /预约/);
  const sparse = await run(brief(), search);
  assert.deepEqual(sparse.steps.filter(step => step.kind === 'visit').map(step => step.poiId), ['museum']);
  assert.match(sparse.notes.join(''), /空档/);
});

test('每日休息固定占时，景点间步行超限时移除可选点', () => {
  const restWindow = { startTime: '12:30', endTime: '13:30' };
  const options = cloneBrief(brief({ dailyWalkLimitMeters: 500, restWindow }));
  const schedule = input([day(TRIP.start, city)], [WUHOU, { ...mountain, key: 'other', priority: 'optional' }],
    { dailyWalkLimitMeters: options.dailyWalkLimitMeters, restWindow: options.restWindow,
      route: () => ({ minutes: 10, exact: true, meters: 800 }) });
  const result = scheduleTrip(schedule);
  assert.equal(result.steps.find(step => step.kind === 'rest')?.startTime, '12:30');
  assert.deepEqual(result.placedKeys, [WUHOU.key]);
  assert.ok(!checkSchedule(result, schedule).some(issue => issue.severity === 'hard'));
});

test('比较含酒店和午餐的 70 与 145 分钟路线，近路闭馆后改走远路', () => {
  const [hotel, a, b, lunch, c] = ['H', 'A', 'B', 'L', 'C'].map(key =>
    ({ ...WUHOU, key, poiId: key, name: key, dwellMinutes: 60 }));
  Object.assign(lunch, { fixedDate: TRIP.start, fixedStart: '12:30', fixedKind: 'meal', name: '午餐' });
  c.openHours = { open: '13:30', close: '17:30', closedWeekdays: [] };
  const times = { HA: 10, AB: 15, BL: 15, LC: 15, CH: 15, HB: 35, BA: 40, AL: 40 };
  const route = (from, to) => ({ minutes: (times[from.key + to.key] ?? 200) / 1.25, meters: 500, exact: true });
  const schedule = input([{ ...day(TRIP.start, city, '08:00', '17:00'), startPlace: hotel, endPlace: hotel }],
    [b, a, lunch, c], { route });
  const total = () => {
    const result = scheduleTrip(schedule);
    assert.deepEqual(checkSchedule(result, schedule).filter(issue => issue.severity === 'hard'), []);
    assert.equal(result.steps.filter(s => s.kind === 'meal').length, 1);
    const path = [hotel, ...result.steps.map(step => schedule.places.find(place => place.key === step.placeKey)), hotel];
    return path.slice(1).reduce((sum, place, i) => sum + travelMinutes(route, path[i], place, 'walk').minutes, 0);
  };
  assert.equal(total(), 70);
  b.openHours = { open: '08:00', close: '09:40', closedWeekdays: [] };
  assert.equal(total(), 145);
});

test('公交和地铁备选随攻略保存，步行数据不足可见', async () => {
  const options = [{ mode: 'bus', minutes: 30, instructions: ['12路'] }, { mode: 'metro', minutes: 35, instructions: ['2号线'] }];
  const map = fakeMap({ async route() { return { mode: 'bus', minutes: 30, meters: 5000, exact: true, options }; } });
  const result = await runTravelPlanning({ brief: brief({ transport: 'public', dailyWalkLimitMeters: 1000 }),
    checkpoint: emptyTravelCheckpoint() }, map, signal(), progress());
  assert.equal(result.kind, 'draft');
  assert.match(result.days[0].transport, /无法核实/);
  assert.doesNotMatch(result.days[0].transport, /已知步行 0 米/);
  const saved = prepareTripPlan('p', city, [{ city, startDate: TRIP.start, endDate: TRIP.start }], result.steps);
  const view = travelPlanPageView(cloneTripPlan(JSON.parse(JSON.stringify(saved))));
  const choices = view.days[0].steps.flatMap(step => step.routeChoices).join(' ');
  assert.match(choices, /12路/);
  assert.match(choices, /2号线/);
});
