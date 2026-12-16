import test from 'node:test';
import assert from 'node:assert/strict';
import { isValidTripDate, prepareTripPlan, nextTripSteps, tripKnownCostCny, tripPendingCostCount,
  tripTransferKey, updateTripStep } from '../entry/src/main/ets/domain/travel/TripPlan.ts';
import { addBriefDays, applyBriefChanges, applyBriefPreferences, briefDayIndexOf, briefDateOfDay, cloneBrief, createBrief,
  nextMissingField } from '../entry/src/main/ets/domain/travel/PlanningBrief.ts';
import { resolveTravelTarget } from '../entry/src/main/ets/domain/travel/TravelTargeting.ts';
import { TRAVEL_TASK_PHASES, applyTravelTaskEvent, applyTravelTaskEvents, canCancelTravelTask, canRetryTravelTask,
  createTravelTask, mergeTravelTaskEvents, travelInputFingerprint, travelSubmissionKey, travelTaskProgressLabel } from '../entry/src/main/ets/domain/travel/TravelTask.ts';
import { checkSchedule, roughRouteMinutes, scheduleTrip, travelStraightMeters } from '../entry/src/main/ets/domain/travel/TripScheduler.ts';
import { buildScheduleInput, emptyTravelCheckpoint, runTravelPlanning, weatherAdvice } from '../entry/src/main/ets/domain/travel/TravelPlanningPipeline.ts';
import { parseTravelGuideSuggestions, parseTravelMealPick, travelGuideRequestText,
  travelMealRequestText } from '../entry/src/main/ets/domain/travel/TravelGuideSuggestions.ts';
import { parseCostCny } from '../entry/src/main/ets/domain/travel/TravelPlaceFacts.ts';
import { reviewAdjustment } from '../entry/src/main/ets/domain/travel/TravelAdjustment.ts';
import { parseOpenHours, openHoursText } from '../entry/src/main/ets/domain/travel/TravelOpenHours.ts';

test('seasonal hours follow visit date and last admission stays distinct from closing', () => {
  const mountain = '3月5日-11月30日:周一至周五:7:00-17:10；周六-周日及小长假6:30-17:40；12月1日-3月4日(含周六、周日及小长假):8:00-16:40';
  assert.equal(parseOpenHours(mountain,'2026-12-15').close,'16:40');
  assert.equal(parseOpenHours(mountain,'2026-06-06').open,'06:30');
  assert.equal(parseOpenHours(mountain,'2026-06-08').open,'07:00');
  const park = '1月至3月,11月至12月 周一至周日 06:30-20:00 最晚进入19:30；4月至10月 周一至周日 06:00-21:00 最晚进入20:30';
  assert.equal(parseOpenHours(park,'2026-12-15').lastEntry,'19:30');
  const island = parseOpenHours('全年 08:00-18:00开放(17:30停止售票,17:30停止入园)；7月19日 09:00-18:00开放','2026-12-15');
  assert.equal(island.lastEntry,'17:30');
  assert.equal(island.close,'18:00');
  const step = { id:'park', title:'森林公园', startsAt:'2026-12-15T17:31:00+08:00',
    endsAt:'2026-12-15T17:55:00+08:00', lastEntryAt:'2026-12-15T17:30:00+08:00', closesAt:'2026-12-15T18:00:00+08:00' };
  assert.throws(() => reviewAdjustment({steps:[step]}), /最晚入园/);
  assert.doesNotThrow(() => reviewAdjustment({steps:[{...step, startsAt:step.lastEntryAt}]}));
});
import { travelJourneyStateLabel, travelJourneyViews, travelPlanPageView } from '../entry/src/main/ets/domain/travel/TravelJourneyView.ts';
import { travelPlanLines } from '../entry/src/main/ets/domain/travel/TravelText.ts';

// 夹具（城市、地点、日期与假实现）集中定义在共享模块里，用例只引用标识。
import { ACCOUNT, CATEGORY, CITY, DWELL, FALLBACK_TOPIC, HONGYA, HOTPOT_A, HOTPOT_B, INTEREST, JIEFANGBEI, KUANZHAI, MAP_PLACES, METRO_STOP, MISSING_SPOT, NOW, PACE, RATING, RENMIN, SPOT, STAYS, TRIP, WUHOU,
  day, fakeGuide, fakeMap, hardCodes, input, mustId, plannedBrief, poi, progress, readyBrief, searchCall, signal, visitId, visitTitles,
  walkRoute } from './fixtures/travel-planning-fixtures.mjs';

// —— 攻略模型：沿用存量 ID，兼容缺少新字段的旧数据 ——

test('a plan keeps the cross-city step and rejects steps outside their city dates', () => {
  const misplaced = { id: 'visit', kind: 'visit', city: CITY.chengdu, date: TRIP.switchDay, title: SPOT.hongya.name };
  const plan = prepareTripPlan('trip', '川渝', STAYS, [{ ...misplaced, city: CITY.chongqing }]);
  assert.deepEqual(plan.steps.map(step => step.kind), ['transfer', 'visit']);
  assert.match(plan.steps[0].title, /待确认车次/);
  assert.equal(plan.steps[0].estimateState, 'pending');
  assert.throws(() => prepareTripPlan('trip', '川渝', STAYS, [misplaced]));
  assert.equal(isValidTripDate('2027-02-31'), false);
});

test('a user-specified transfer time turns the pending step into a timed one', () => {
  const startsAt = TRIP.switchDay + 'T09:00:00+08:00';
  const transfers = [{ fromCity: CITY.chengdu, toCity: CITY.chongqing, date: TRIP.switchDay, startsAt, durationMinutes: 120, mode: '高铁' }];
  const plan = prepareTripPlan('trip', '川渝', STAYS, [], undefined, transfers);
  assert.equal(plan.steps[0].id, tripTransferKey(CITY.chengdu, CITY.chongqing, TRIP.switchDay));
  assert.equal(plan.steps[0].startsAt, startsAt);
  assert.equal(plan.steps[0].durationMinutes, 120);
  assert.doesNotMatch(plan.steps[0].title, /待确认/);
});

test('completion survives identical regeneration and resets after a real change', () => {
  const visit = { id: 'visit', kind: 'visit', city: CITY.chongqing, date: TRIP.end, title: '重庆游览' };
  const plan = prepareTripPlan('trip', '川渝', STAYS, [visit]);
  plan.status = 'confirmed';
  updateTripStep(plan, 1, 'visit', true);
  assert.equal(prepareTripPlan('trip', '川渝', STAYS, [visit], plan).steps[1].completed, true);
  const changed = prepareTripPlan('trip', '川渝', STAYS, [{ ...visit, date: TRIP.switchDay }], plan);
  assert.equal(changed.steps[1].completed, false);
  assert.equal(changed.revision, plan.revision + 1);
  assert.throws(() => updateTripStep(plan, 0, 'visit', true));
});

test('known costs and pending costs are counted separately', () => {
  const steps = [
    { id: 'a', kind: 'visit', city: CITY.chengdu, date: TRIP.start, title: '门票', estimatedCny: 50, costState: 'map' },
    { id: 'b', kind: 'meal', city: CITY.chengdu, date: TRIP.start, title: '午餐', estimatedCny: 0, costState: 'pending' },
    { id: 'c', kind: 'visit', city: CITY.chengdu, date: TRIP.start, title: '待核验', estimatedCny: 999, costState: 'pending' },
    { id: 'd', kind: 'transfer', city: CITY.chongqing, date: TRIP.switchDay, title: '高铁' }
  ];
  assert.equal(tripKnownCostCny(steps), 50);
  assert.equal(tripPendingCostCount(steps), 2);
});

test('pending and unverified reservation windows are never treated as verified', () => {
  const opensAt = TRIP.switchDay + 'T10:00:00+08:00';
  const reservation = { id: 'reserve', kind: 'reservation', city: CITY.chongqing, date: TRIP.switchDay, title: '景点预约', opensAt };
  const plan = prepareTripPlan('trip', '川渝', STAYS, [reservation]);
  plan.status = 'confirmed';
  const eve = addBriefDays(TRIP.switchDay, -1) + 'T01:00:00Z';
  const withinHorizon = addBriefDays(TRIP.switchDay, -1) + 'T03:00:00Z';
  assert.equal(nextTripSteps(plan, eve).length, 0, 'unverified and outside the horizon');
  plan.steps.find(step => step.id === 'reserve').reservationSource = 'https://example.org/booking';
  plan.steps.find(step => step.id === 'reserve').verifiedAt = addBriefDays(TRIP.switchDay, -1) + 'T00:00:00Z';
  assert.equal(nextTripSteps(plan, withinHorizon)[0].id, 'reserve');
  assert.equal(nextTripSteps(updateTripStep(plan, 1, 'reserve', true), withinHorizon).length, 0);
  assert.throws(() => updateTripStep(plan, 0, 'reserve', true));
});

// —— 需求：缺项顺序、城市分配、版本冲突与原子更新 ——

test('the brief asks for one missing field at a time: cities, dates, then the city allocation', () => {
  let brief = createBrief('brief-1', 'plan-1', NOW);
  assert.equal(nextMissingField(brief), 'cities');
  brief = applyBriefChanges(brief, 0, { cities: [{ city: CITY.chengdu }, { city: CITY.chongqing }] }, NOW).brief;
  assert.equal(nextMissingField(brief), 'dates');
  brief = applyBriefChanges(brief, 1, { startDate: TRIP.start, durationDays: TRIP.dateList.length }, NOW).brief;
  assert.equal(brief.endDate, TRIP.end);
  assert.equal(nextMissingField(brief), 'city_allocation');
  brief = applyBriefChanges(brief, 2, { cities: [{ city: CITY.chengdu, days: 2 }, { city: CITY.chongqing, days: 2 }] }, NOW).brief;
  assert.equal(nextMissingField(brief), 'journey_times');
  brief = applyBriefChanges(brief, brief.version, {
    arrival: { clock: '09:00', mode: 'drive' }, departure: { clock: '18:00', mode: 'train' }
  }, NOW).brief;
  assert.equal(nextMissingField(brief), null);
  assert.equal(brief.status, 'ready');
  assert.deepEqual(brief.cities.map(segment => [segment.city, segment.startDate, segment.endDate]),
    [[CITY.chengdu, TRIP.start, addBriefDays(TRIP.switchDay, -1)], [CITY.chongqing, TRIP.switchDay, TRIP.end]]);
});

test('a single city takes the whole range and an inconsistent allocation is rejected', () => {
  let brief = createBrief('b', 'p', NOW);
  brief = applyBriefChanges(brief, 0, { cities: [{ city: CITY.chengdu }], startDate: TRIP.start, endDate: TRIP.shortEnd }, NOW).brief;
  assert.equal(nextMissingField(brief), 'journey_times');
  assert.equal(brief.cities[0].endDate, TRIP.shortEnd);
  const bad = applyBriefChanges(brief, brief.version, { cities: [{ city: CITY.chengdu, days: 2 }, { city: CITY.chongqing }] }, NOW);
  assert.equal(bad.status, 'rejected');
  assert.equal(bad.field, 'city_allocation');
  const sum = applyBriefChanges(brief, brief.version, { cities: [{ city: CITY.chengdu, days: 2 }, { city: CITY.chongqing, days: 1 }] }, NOW);
  assert.equal(sum.status, 'rejected');
  assert.match(sum.message, /合计应为 2 天/);
  assert.equal(briefDateOfDay(brief, 2), TRIP.dateList[1]);
  assert.equal(briefDayIndexOf(brief, TRIP.dateList[1]), 2);
  assert.equal(briefDayIndexOf(brief, TRIP.dateList[2]), 0, 'outside a two-day trip');
  assert.equal(briefDayIndexOf(brief, '2027-05-06'), 0);
});

test('partial updates keep other fields, null clears, and a stale version returns a conflict', () => {
  const brief = readyBrief();
  const changed = applyBriefChanges(brief, brief.version, { budgetCny: 3000, interests: [INTEREST.food, '历史'] }, NOW);
  assert.equal(changed.status, 'updated');
  assert.equal(changed.brief.budgetCny, 3000);
  assert.deepEqual(changed.brief.interests, [INTEREST.food, '历史']);
  assert.deepEqual(changed.brief.cities.map(segment => segment.city), [CITY.chengdu, CITY.chongqing]);
  assert.equal(changed.brief.provenance['budgetCny'].constraint, 'hard');
  assert.equal(changed.brief.provenance['interests'].constraint, 'soft');
  assert.equal(changed.brief.version, brief.version + 1);
  const conflict = applyBriefChanges(changed.brief, brief.version, { budgetCny: 1 }, NOW);
  assert.equal(conflict.status, 'rejected');
  assert.equal(conflict.reason, 'version_conflict');
  assert.equal(conflict.brief.version, changed.brief.version);
  assert.equal(conflict.brief.budgetCny, 3000);
  const cleared = applyBriefChanges(changed.brief, changed.brief.version, { budgetCny: null, interests: null }, NOW).brief;
  assert.equal(cleared.budgetCny, 0);
  assert.equal(cleared.provenance['budgetCny'].source, 'default');
  assert.deepEqual(cleared.interests, []);
  assert.equal(cleared.pace, 'balanced');
});

test('related changes are validated together: one invalid field means nothing is written', () => {
  const brief = readyBrief();
  const result = applyBriefChanges(brief, brief.version, { budgetCny: 3000,
    dayWindows: [{ dayIndex: TRIP.dateList.length + 5, startTime: '10:00', endTime: '12:00' }] }, NOW);
  assert.equal(result.status, 'rejected');
  assert.equal(result.field, 'dayWindows');
  assert.equal(result.brief.budgetCny, 0);
  assert.equal(result.brief.version, brief.version);
  assert.equal(brief.budgetCny, 0);
  const clone = cloneBrief(brief);
  clone.mustVisit.push({ id: 'x', kind: 'visit', name: 'x', city: CITY.chengdu });
  clone.cities[0].city = '改';
  assert.equal(brief.mustVisit.length, 0);
  assert.equal(brief.cities[0].city, CITY.chengdu);
});

test('a later start keeps the trip length, and the second day can start at ten', () => {
  const brief = readyBrief();
  const moved = applyBriefChanges(brief, brief.version, { startDate: TRIP.laterStart }, NOW).brief;
  assert.equal(moved.endDate, TRIP.laterEnd);
  assert.equal(moved.cities[1].startDate, addBriefDays(moved.endDate, -1));
  const shifted = applyBriefChanges(moved, moved.version, { dayWindows: [{ dayIndex: 2, startTime: '10:00', endTime: '20:00' }] }, NOW).brief;
  assert.deepEqual(shifted.dayWindows, [{ dayIndex: 2, startTime: '10:00', endTime: '20:00' }]);
  const invalid = applyBriefChanges(shifted, shifted.version, { windowEnd: '08:00' }, NOW);
  assert.equal(invalid.status, 'rejected');
  const shorter = applyBriefChanges(shifted, shifted.version, { durationDays: 2 }, NOW);
  assert.equal(shorter.status, 'rejected', 'the per-city days no longer add up');
  assert.equal(shorter.field, 'city_allocation');
});

test('places bound to a removed city are flagged for rematching instead of being scheduled', () => {
  const brief = readyBrief();
  const withPlaces = applyBriefChanges(brief, brief.version, {
    mustVisit: [{ name: SPOT.hongya.name, city: CITY.chongqing }, { name: SPOT.wuhou.name, city: CITY.chengdu }],
    suggestions: [{ name: SPOT.jiefangbei.name, city: CITY.chongqing }] }, NOW).brief;
  assert.deepEqual(withPlaces.mustVisit.map(item => item.id), [mustId(1), mustId(2)]);
  const removed = applyBriefChanges(withPlaces, withPlaces.version, { cities: [{ city: CITY.chengdu, days: 2 }], durationDays: 2 }, NOW).brief;
  assert.equal(removed.endDate, TRIP.shortEnd);
  assert.equal(removed.mustVisit.find(item => item.name === SPOT.hongya.name).unmatched, true);
  assert.equal(removed.mustVisit.find(item => item.name === SPOT.wuhou.name).unmatched, false);
  assert.equal(removed.suggestions[0].unmatched, true);
  assert.equal(removed.cities.length, 1);
  const replaced = applyBriefChanges(withPlaces, withPlaces.version,
    { mustVisit: [{ id: mustId(1), name: SPOT.hongya.name, city: CITY.chongqing, dayIndex: 3 }] }, NOW).brief;
  assert.equal(replaced.mustVisit[0].dayIndex, 3);
  const outside = applyBriefChanges(withPlaces, withPlaces.version, { mustVisit: [{ name: '外滩', city: CITY.other }] }, NOW);
  assert.equal(outside.status, 'rejected');
  assert.equal(outside.field, 'mustVisit');
});

test('confirmed preferences fill fields the user has not set, and a same-trip override is recorded', () => {
  const brief = readyBrief();
  const preferences = [
    { memoryId: 'm1', key: 'activity_start', value: '08:00', content: '喜欢早出发' },
    { memoryId: 'm2', key: 'pace', value: 'relaxed', content: '节奏放松' }
  ];
  const applied = applyBriefPreferences(brief, preferences, NOW);
  assert.equal(applied.window.startTime, '08:00');
  assert.equal(applied.pace, 'relaxed');
  assert.equal(applied.provenance['window'].source, 'preference');
  assert.equal(applied.version, brief.version + 1);
  assert.deepEqual(applied.preferencesUsed.map(item => [item.field, item.overridden]), [['windowStart', false], ['pace', false]]);
  const overridden = applyBriefChanges(applied, applied.version, { windowStart: '10:00' }, NOW).brief;
  const refreshed = applyBriefPreferences(overridden, preferences, NOW);
  assert.equal(refreshed.window.startTime, '10:00');
  assert.deepEqual(refreshed.preferencesUsed.map(item => [item.field, item.overridden]), [['windowStart', true], ['pace', false]]);
  assert.equal(refreshed.version, overridden.version);
});

// —— 目标定位 ——

const candidate = (kind, id, cities, updatedAt, extra = {}) => ({ kind, id, briefId: 'b-' + id, planId: 'p-' + id, taskId: 't-' + id,
  title: id + '攻略', cities, startDate: TRIP.start, endDate: TRIP.end, status: 'draft', updatedAt, sessionId: 'other', ...extra });

test('a target is located by explicit reference, then the session binding, then a unique recent match', () => {
  const list = [candidate('plan', 'a', [CITY.chengdu], '2026-12-13T00:00:00.000Z'),
    candidate('plan', 'b', [CITY.chongqing], '2026-12-12T00:00:00.000Z'),
    candidate('task', 'c', [CITY.chengdu], '2026-12-01T00:00:00.000Z', { title: '成都规划任务' })];
  const hint = { sessionId: 's', now: NOW };
  const explicit = resolveTravelTarget({ ...hint, explicitId: 'b' }, list);
  assert.equal(explicit.target.id, 'b');
  assert.equal(explicit.via, 'explicit');
  assert.equal(resolveTravelTarget({ ...hint, explicitId: 'missing' }, list).kind, 'none');
  assert.equal(resolveTravelTarget(hint, list).kind, 'none', 'no reference and no binding');
  const bound = list.concat([candidate('plan', 'd', [CITY.other], '2026-11-01T00:00:00.000Z', { sessionId: 's' })]);
  const sessionTarget = resolveTravelTarget(hint, bound);
  assert.equal(sessionTarget.target.id, 'd');
  assert.equal(sessionTarget.via, 'session');
  const recent = resolveTravelTarget({ ...hint, referenced: true, mention: CITY.chongqing }, list);
  assert.equal(recent.kind, 'found');
  assert.equal(recent.target.id, 'b');
  const many = resolveTravelTarget({ ...hint, referenced: true, mention: '攻略' }, list);
  assert.equal(many.kind, 'selection');
  assert.deepEqual(many.candidates.map(item => item.id), ['a', 'b']);
  assert.equal(resolveTravelTarget({ ...hint, referenced: true, want: 'task' }, list).target.id, 'c');
  assert.equal(resolveTravelTarget({ ...hint, referenced: true, mention: CITY.other }, list).kind, 'none');
});

// —— 任务状态机 ——

test('the submission key is idempotent per account, brief and confirmed version', () => {
  const key = travelSubmissionKey(ACCOUNT, 'brief-1', 3);
  assert.equal(travelSubmissionKey(ACCOUNT, 'brief-1', 3), key);
  assert.notEqual(travelSubmissionKey(ACCOUNT, 'brief-1', 4), key);
  const task = createTravelTask('task-1', ACCOUNT, 's', 'brief-1', 'plan-1', 3,
    travelInputFingerprint([CITY.chengdu, CITY.chongqing], TRIP.start, TRIP.end, 'walk'), NOW);
  assert.equal(task.submissionKey, key);
  assert.equal(task.state, 'queued');
  assert.deepEqual(TRAVEL_TASK_PHASES, ['research', 'places', 'routes', 'schedule', 'check', 'dining', 'save']);
});

test('events drive the state machine and late or illegal events never overwrite a terminal state', () => {
  const TASK = 'task-1';
  const event = (seq, type, extra = {}) => ({ taskId: TASK, seq, type, at: NOW, attempt: 1, ...extra });
  const fresh = () => createTravelTask(TASK, ACCOUNT, 's', 'brief-1', 'plan-1', 3, 'f', NOW);
  let task = applyTravelTaskEvents(fresh(), [event(1, 'attempt_started'), event(2, 'phase', { phase: 'schedule' })]);
  assert.equal(task.state, 'running');
  assert.equal(task.phase, 'schedule');
  assert.equal(travelTaskProgressLabel(task), '正在排程');
  assert.equal(canCancelTravelTask(task.state), true);
  task = applyTravelTaskEvents(task, [event(3, 'waiting_input'), event(4, 'phase', { phase: 'check' })]);
  assert.equal(task.state, 'waiting_input');
  assert.equal(task.phase, 'schedule');
  assert.equal(canRetryTravelTask(task.state), false);
  task = applyTravelTaskEvents(task, [event(4, 'requeued', { attempt: 2 }), event(5, 'attempt_started', { attempt: 2 }), event(6, 'succeeded', { detail: '4' })]);
  assert.equal(task.state, 'succeeded');
  assert.equal(task.attempt, 2);
  assert.equal(task.resultRevision, 4);
  assert.equal(canCancelTravelTask(task.state), false);
  task = applyTravelTaskEvent(task, event(7, 'cancelled'));
  assert.equal(task.state, 'succeeded', 'a cancel after success returns the existing terminal state');
  const cancelled = applyTravelTaskEvents(fresh(), [event(1, 'attempt_started'), event(2, 'cancelled'), event(3, 'succeeded', { detail: '1' })]);
  assert.equal(cancelled.state, 'cancelled');
  assert.equal(cancelled.resultRevision, 0);
  const reason = '高德超时';
  const failed = applyTravelTaskEvents(fresh(), [event(1, 'attempt_started'), event(2, 'failed', { detail: reason })]);
  assert.equal(failed.state, 'failed');
  assert.equal(canRetryTravelTask(failed.state), true);
  assert.match(travelTaskProgressLabel(failed), new RegExp(reason));
  assert.equal(applyTravelTaskEvent(failed, event(2, 'failed')).seq, 2, 'a repeated sequence is ignored');
});

test('persisted and live events are merged by sequence without duplicates', () => {
  const event = (seq, type) => ({ taskId: 't', seq, type, at: NOW, attempt: 1 });
  const merged = mergeTravelTaskEvents([event(2, 'phase'), event(3, 'phase')],
    [event(3, 'phase'), event(1, 'attempt_started'), event(4, 'succeeded')], 1);
  assert.deepEqual(merged.map(item => item.seq), [2, 3, 4]);
});

// —— 排程与独立检查 ——

test('fixed blocks come first and must-visit places are placed before optional ones inside the window', () => {
  const places = [KUANZHAI, HOTPOT_A, WUHOU, RENMIN, HOTPOT_B];
  const result = scheduleTrip(input([day(TRIP.start, CITY.chengdu)], places));
  const visits = result.steps.filter(step => step.kind === 'visit');
  assert.equal(visits[0].title, SPOT.wuhou.name);
  assert.equal(visits[0].startTime, '09:00');
  assert.equal(visits[0].endTime, '11:00');
  for (const step of result.steps) {
    assert.ok(step.startTime >= '09:00' && step.endTime <= '18:00', step.title + ' stays inside the window');
  }
  const ordered = result.steps.slice().sort((a, b) => a.startTime.localeCompare(b.startTime));
  for (let i = 1; i < ordered.length; i++) assert.ok(ordered[i].startTime >= ordered[i - 1].endTime, 'no overlap: ' + ordered[i].title);
  assert.deepEqual(hardCodes(checkSchedule(result, input([day(TRIP.start, CITY.chengdu)], places))), []);
  const shuffled = [HOTPOT_B, RENMIN, WUHOU, KUANZHAI, HOTPOT_A];
  assert.deepEqual(visitTitles(scheduleTrip(input([day(TRIP.start, CITY.chengdu)], shuffled))), visitTitles(result), 'stable for the same input');
});

test('pace influences the number of optional places without fixing a daily quota', () => {
  const days = [day(TRIP.start, CITY.chengdu, '09:00', '22:00')];
  const places = [{ ...WUHOU, dwellMinutes: 90 }, KUANZHAI, RENMIN, HOTPOT_A, HOTPOT_B];
  const relaxed = scheduleTrip(input(days, places, { pace: PACE.relaxed }));
  const balanced = scheduleTrip(input(days, places, { pace: PACE.balanced }));
  const packed = scheduleTrip(input(days, places, { pace: PACE.packed }));
  assert.ok(visitTitles(relaxed).length < visitTitles(balanced).length);
  assert.ok(visitTitles(balanced).length <= visitTitles(packed).length);
  for (const result of [relaxed, balanced, packed]) {
    const visits = result.steps.filter(step => step.kind === 'visit');
    assert.equal(visits[0].title, SPOT.wuhou.name);
    assert.equal(visits[0].startTime, '09:00');
  }
  assert.ok(packed.steps.every(step => step.endTime <= '22:00'));
});

test('route buffers are kept between neighbouring places and rough estimates are marked', () => {
  const short = source => ({ ...source, dwellMinutes: 60 });
  const days = [day(TRIP.start, CITY.chengdu, '09:00', '12:00')];
  const places = [short(WUHOU), short(KUANZHAI)];
  const rough = input(days, places, { pace: PACE.packed, route: () => ({ minutes: 40, meters: 2600, exact: false }) });
  const result = scheduleTrip(rough);
  const visits = result.steps.filter(step => step.kind === 'visit');
  assert.equal(visits.length, 2);
  assert.equal(visits[1].routeMinutes, 50);
  assert.equal(visits[1].routeExact, false);
  assert.equal(visits[1].startTime, '10:50');
  assert.deepEqual(hardCodes(checkSchedule(result, rough)), []);
  const noBuffer = { ...result, steps: [visits[0], { ...visits[1], startTime: '10:10', routeMinutes: 5 }] };
  assert.deepEqual(hardCodes(checkSchedule(noBuffer, rough)), ['route_buffer_missing']);
  assert.equal(roughRouteMinutes(2000, 'walk'), 35);
  assert.equal(roughRouteMinutes(2000, 'taxi'), 15);
  assert.ok(travelStraightMeters(30.64, 104.04, 30.67, 104.06) > 3000);
});

test('a must-visit place that does not fit is reported while feasible visits remain available', () => {
  const long = { ...poi(SPOT.dujiangyan, 'must', 240) };
  const narrow = day(TRIP.start, CITY.chengdu, '10:00', '13:00');
  const result = scheduleTrip(input([narrow], [KUANZHAI, long]));
  assert.deepEqual(hardCodes(result.issues), ['must_visit_unplaced']);
  assert.match(result.issues[0].neededInput, /延长活动时间/);
  assert.deepEqual(result.placedKeys, [KUANZHAI.key]);
  const wide = day(TRIP.start, CITY.chengdu, '10:00', '18:00');
  const widened = scheduleTrip(input([wide], [KUANZHAI, long]));
  assert.ok(widened.placedKeys.includes(long.key));
  assert.deepEqual(hardCodes(checkSchedule(widened, input([wide], [KUANZHAI, long]))), []);
});

test('avoided places are never scheduled and fixed times outside the window are a hard conflict', () => {
  const days = [day(TRIP.switchDay, CITY.chongqing)];
  const fixedEvening = { ...HONGYA, fixedDate: TRIP.switchDay, fixedStart: '19:00' };
  const result = scheduleTrip(input(days, [fixedEvening, JIEFANGBEI], { avoid: [SPOT.jiefangbei.name] }));
  assert.deepEqual(hardCodes(result.issues), ['fixed_outside_window']);
  assert.ok(!result.steps.some(step => step.title === SPOT.jiefangbei.name));
  const fixedAfternoon = { ...HONGYA, fixedDate: TRIP.switchDay, fixedStart: '14:00' };
  const ok = scheduleTrip(input(days, [fixedAfternoon, JIEFANGBEI]));
  assert.equal(ok.steps.find(step => step.id === visitId(HONGYA.key)).startTime, '14:00');
  const missing = { ...ok, steps: ok.steps.filter(step => step.id !== visitId(HONGYA.key)) };
  assert.deepEqual(hardCodes(checkSchedule(missing, input(days, [HONGYA, JIEFANGBEI]))), ['must_visit_missing']);
});

test('known costs above an explicit budget fail the check while unknown costs are only pending', () => {
  const priced = { ...WUHOU, estimatedCny: 500, costState: 'map' };
  const days = [day(TRIP.start, CITY.chengdu)];
  const result = scheduleTrip(input(days, [priced]));
  const issues = checkSchedule(result, input(days, [priced]));
  assert.deepEqual(issues.map(issue => [issue.severity, issue.code]), [['soft', 'cost_unverified']]);
  assert.deepEqual(hardCodes(checkSchedule(result, input(days, [priced], { budgetCny: 300 }))), ['budget_exceeded']);
});

test('an unknown transfer time keeps the day unscheduled and asks for the arrival time before fixed items', () => {
  const days = [day(TRIP.switchDay, CITY.chongqing)];
  const transfer = { date: TRIP.switchDay, fromCity: CITY.chengdu, toCity: CITY.chongqing, mode: '高铁' };
  const result = scheduleTrip(input(days, [HONGYA], { transfers: [transfer] }));
  assert.equal(result.steps.length, 0);
  assert.deepEqual(hardCodes(result.issues), ['transfer_time_required']);
  assert.match(result.issues.at(-1).neededInput, /说明从 成都 到 重庆 的时间或车次/);
  const fixedEvening = { ...HONGYA, fixedDate: TRIP.switchDay, fixedStart: '19:00' };
  const blocked = scheduleTrip(input(days, [fixedEvening], { transfers: [transfer] }));
  assert.deepEqual(hardCodes(blocked.issues).sort(), ['fixed_outside_window', 'transfer_time_required']);
  const timed = scheduleTrip(input(days, [HONGYA], { transfers: [{ ...transfer, startTime: '09:00', durationMinutes: 120 }] }));
  assert.equal(timed.steps.find(step => step.id === visitId(HONGYA.key)).startTime, '11:00');
});

// —— 规划管线 ——

test('the pipeline collects places and weather, schedules and checks before producing a draft', async () => {
  const map = fakeMap();
  const report = progress();
  const packed = applyBriefChanges(plannedBrief(), plannedBrief().version, { pace: PACE.packed }, NOW).brief;
  const outcome = await runTravelPlanning({ brief: packed, checkpoint: emptyTravelCheckpoint() }, map, signal(), report);
  assert.equal(outcome.kind, 'draft');
  assert.deepEqual(report.phases.slice(0, 4), ['research', 'places', 'routes', 'schedule']);
  assert.ok(map.calls.includes(searchCall(CITY.chengdu, SPOT.wuhou.name)) && map.calls.includes('forecast:' + CITY.chongqing));
  assert.ok(outcome.steps.some(step => step.id === visitId('must:' + mustId(1)) && step.startsAt === TRIP.start + 'T09:00:00+08:00'));
  assert.ok(outcome.steps.some(step => step.id === visitId('must:' + mustId(2))));
  assert.equal(outcome.steps.filter(step => step.id === visitId('must:' + mustId(2))).length, 1, 'a must-visit place is scheduled once');
  assert.equal(outcome.days.length, TRIP.dateList.length);
  assert.equal(outcome.days[0].weather, '多云 15~24℃');
  assert.ok(outcome.issues.every(issue => issue.severity === 'soft'), JSON.stringify(outcome.issues));
  const plan = prepareTripPlan('plan-1', '川渝 4 日游', plannedBrief().cities.map(segment => ({ city: segment.city,
    startDate: segment.startDate, endDate: segment.endDate })), outcome.steps);
  assert.equal(plan.steps.filter(step => step.kind === 'transfer').length, 1);
  assert.equal(new Set(plan.steps.map(step => step.id)).size, plan.steps.length);
});

test('a must-visit name shared by several places, a missing place and a hard schedule conflict all wait for input', async () => {
  const brief = plannedBrief();
  const withMust = extra => applyBriefChanges(brief, brief.version, { mustVisit: extra }, NOW).brief;
  // 名称相同、地址不同的两个地点：地图的相关度分不出高低，需要用户选择。
  const sameNameElsewhere = { ...KUANZHAI, key: 'poi:elsewhere', poiId: 'poi:elsewhere', name: SPOT.wuhou.name };
  const ambiguous = await runTravelPlanning({ brief: withMust([{ name: SPOT.wuhou.name, city: CITY.chengdu }]),
    checkpoint: emptyTravelCheckpoint() }, fakeMap({ async searchPlaces(city, keyword) {
    return keyword === SPOT.wuhou.name ? [WUHOU, sameNameElsewhere] : (MAP_PLACES[city] ?? {})[keyword] ?? [];
  } }), signal(), progress());
  assert.equal(ambiguous.kind, 'waiting');
  assert.equal(ambiguous.waitingFor[0].field, 'places');
  assert.equal(ambiguous.waitingFor[0].items.length, 2);
  assert.match(ambiguous.waitingFor[0].message, /同名/);
  const missing = await runTravelPlanning({ brief: withMust([MISSING_SPOT]), checkpoint: emptyTravelCheckpoint() }, fakeMap(), signal(), progress());
  assert.equal(missing.kind, 'waiting');
  assert.match(missing.waitingFor[0].message, /高德没有找到/);
  const allDay = await runTravelPlanning({ brief: withMust([{ name: SPOT.wuhou.name, city: CITY.chengdu, durationMinutes: 600,
    dayIndex: 1, startTime: '15:00' }]),
    checkpoint: emptyTravelCheckpoint() }, fakeMap(), signal(), progress());
  assert.equal(allDay.kind, 'waiting');
  assert.equal(allDay.waitingFor[0].field, 'fixed_outside_window');
});

test('checkpoints are reused only while the city, date and transport fingerprint is unchanged', async () => {
  const checkpoint = emptyTravelCheckpoint();
  const brief = plannedBrief();
  await runTravelPlanning({ brief, checkpoint }, fakeMap(), signal(), progress());
  assert.ok(checkpoint.places.length > 0);
  const map = fakeMap();
  await runTravelPlanning({ brief, checkpoint }, map, signal(), progress());
  assert.equal(map.calls.filter(call => call.startsWith('search:')).length, 0, 'places come from the checkpoint');
  const moved = applyBriefChanges(brief, brief.version, { startDate: TRIP.laterStart }, NOW).brief;
  await runTravelPlanning({ brief: moved, checkpoint }, map, signal(), progress());
  assert.ok(map.calls.some(call => call.startsWith('search:')), 'a date change re-queries the map');
});

test('a cancelled signal stops the pipeline, weather failures do not block planning, and an unreachable map fails clearly', async () => {
  const cancelled = { cancelled: false, throwIfCancelled() { if (this.cancelled) throw new Error('cancelled'); } };
  const stopping = fakeMap({ async searchPlaces() { cancelled.cancelled = true; return []; } });
  await assert.rejects(runTravelPlanning({ brief: plannedBrief(), checkpoint: emptyTravelCheckpoint() }, stopping, cancelled, progress()),
    /cancelled/);
  const noWeather = fakeMap({ async forecast() { throw new Error('no network'); } });
  const packed = applyBriefChanges(plannedBrief(), plannedBrief().version, { pace: PACE.packed }, NOW).brief;
  const outcome = await runTravelPlanning({ brief: packed, checkpoint: emptyTravelCheckpoint() }, noWeather, signal(), progress());
  assert.equal(outcome.kind, 'draft');
  assert.equal(outcome.days[0].weather, '');
  const offline = fakeMap({ async searchPlaces() { throw new Error('未配置高德 Web 服务 Key'); } });
  const failed = await runTravelPlanning({ brief: plannedBrief(), checkpoint: emptyTravelCheckpoint() }, offline, signal(), progress());
  assert.equal(failed.kind, 'failed');
  const scheduleInput = buildScheduleInput(plannedBrief(), [], emptyTravelCheckpoint(), [TRIP.switchDay]);
  assert.deepEqual(scheduleInput.days.map(item => item.date), [TRIP.switchDay]);
});

// —— 首页旅程区与攻略页视图 ——

const JOURNEY_STATE = { collecting: 'collecting', queued: 'queued', running: 'running', waiting_input: 'waiting_input', failed: 'failed',
  draft: 'draft', confirmed: 'confirmed' };
const TASK_EVENT_AT = NOW;

/** 按真实状态机生成一条处于指定状态的任务记录。 */
function taskInState(briefId, state) {
  const taskId = 'task-of-' + briefId;
  const events = [{ taskId, seq: 1, type: 'queued', at: TASK_EVENT_AT, attempt: 1 },
    { taskId, seq: 2, type: 'attempt_started', at: TASK_EVENT_AT, attempt: 1 }];
  if (state === 'waiting_input') {
    events.push({ taskId, seq: 3, type: 'waiting_input', at: TASK_EVENT_AT, attempt: 1,
      detail: JSON.stringify([{ field: 'places', message: '请选择具体地址', date: '', items: [] }]) });
  }
  if (state === 'failed') events.push({ taskId, seq: 3, type: 'failed', at: TASK_EVENT_AT, attempt: 1, detail: '高德超时' });
  return applyTravelTaskEvents(createTravelTask(taskId, ACCOUNT, 's', briefId, 'plan-1', 1, 'f', NOW), events);
}

function visitStep(id, date, title, extra = {}) {
  return { id, kind: 'visit', city: date < TRIP.switchDay ? CITY.chengdu : CITY.chongqing, date, title, ...extra };
}

const noDrafts = () => null;

test('a journey card follows the planning task first, then the plan and any pending revision', () => {
  const collecting = applyBriefChanges(createBrief('brief-collecting', 'plan-collecting', NOW), 0,
    { cities: [{ city: CITY.chengdu }, { city: CITY.chongqing }] }, NOW).brief;
  const planned = applyBriefChanges(readyBrief('brief-planned'), readyBrief('brief-planned').version, { budgetCny: 3000 }, NOW).brief;
  const plan = { ...prepareTripPlan('plan-1', '川渝 4 日游', STAYS, [visitStep('v1', TRIP.start, SPOT.wuhou.name)]),
    briefId: 'brief-planned' };
  const cases = [
    { task: null, plan: null, state: JOURNEY_STATE.collecting, detail: '需求已齐全，确认后开始规划' },
    { task: taskInState('brief-planned', 'running'), plan: null, state: JOURNEY_STATE.running, detail: '正在参考攻略推荐' },
    { task: taskInState('brief-planned', 'waiting_input'), plan: null, state: JOURNEY_STATE.waiting_input, detail: '请选择具体地址' },
    { task: taskInState('brief-planned', 'failed'), plan: null, state: JOURNEY_STATE.failed, detail: '高德超时' },
    { task: null, plan: plan, state: JOURNEY_STATE.draft, detail: '攻略草稿待确认' },
    { task: null, plan: { ...plan, status: 'confirmed' }, state: JOURNEY_STATE.confirmed, detail: '攻略已生效' }
  ];
  for (const item of cases) {
    const views = travelJourneyViews([collecting, planned], item.task === null ? [] : [item.task], item.plan === null ? [] : [item.plan], noDrafts);
    const card = views.find(view => view.id === 'brief-planned');
    assert.equal(card.state, item.state, JSON.stringify(item));
    assert.equal(card.detail, item.detail);
    assert.equal(card.taskId, item.task === null ? '' : item.task.taskId);
  }
  const base = travelJourneyViews([collecting], [], [], noDrafts);
  assert.equal(base[0].state, JOURNEY_STATE.collecting);
  assert.equal(base[0].detail, '目的地：成都、重庆', 'an incomplete brief shows what is already known');
  assert.equal(base[0].dateText, '日期待定');
  const withPlan = travelJourneyViews([planned], [], [{ ...plan, briefId: 'brief-planned', status: 'confirmed' }], noDrafts);
  assert.deepEqual(withPlan[0].steps.map(step => step.kind), ['visit', 'transfer'], 'the home card lists every step of the plan');
  const revising = travelJourneyViews([planned], [], [{ ...plan, briefId: 'brief-planned', status: 'confirmed' }],
    () => ({ ...plan, status: 'draft', revision: 2 }));
  assert.equal(revising[0].state, JOURNEY_STATE.draft);
  assert.equal(revising[0].detail, '修订草稿待确认，原版本仍在使用');
  assert.equal(travelJourneyStateLabel(revising[0].state), '待确认');
  // 取消的攻略不展示；没有关联需求的存量攻略照常展示。
  const hidden = travelJourneyViews([planned], [], [{ ...plan, briefId: 'brief-planned', status: 'cancelled' }], noDrafts);
  assert.deepEqual(hidden, [], 'a cancelled trip no longer appears among active journeys');
  const legacy = travelJourneyViews([], [], [{ ...plan, briefId: undefined, status: 'confirmed' }], noDrafts);
  assert.equal(legacy[0].id, 'plan:plan-1');
  assert.equal(legacy[0].state, JOURNEY_STATE.confirmed);
  assert.deepEqual(travelJourneyViews([], [], [{ ...plan, briefId: undefined, status: 'cancelled' }], noDrafts), []);
});

test('the plan page groups steps by day with route, cost, basis and reservation hints', () => {
  const exactRoute = { mode: 'public', minutes: 35, meters: 2100, exact: true, costCny: 6 };
  const steps = [
    { id: 'reserve', kind: 'reservation', city: CITY.chengdu, date: TRIP.start, title: SPOT.wuhou.name, poiId: 'poi-1',
      address: '武侯大街', startsAt: TRIP.start + 'T09:00:00+08:00', endsAt: TRIP.start + 'T09:30:00+08:00',
      route: exactRoute, durationMinutes: 30, estimatedCny: 50, costState: 'map', basis: '用户必去', required: true },
    { id: 'rough', kind: 'visit', city: CITY.chongqing, date: TRIP.end, title: SPOT.hongya.name,
      route: { mode: 'walk', minutes: 20, meters: 900, exact: false } },
    { id: 'meal', kind: 'meal', city: CITY.chongqing, date: TRIP.end, title: '午餐', startsAt: TRIP.end + 'T12:00:00+08:00' }
  ];
  const plan = prepareTripPlan('plan-1', '川渝 4 日游', STAYS, steps);
  plan.status = 'confirmed';
  const page = travelPlanPageView(plan, null);
  assert.equal(page.days.length, 3, 'steps without a scheduled time still belong to their day');
  assert.equal(page.pendingRevision, false);
  assert.equal(page.statusLabel, '已生效');
  assert.deepEqual(page.cities, [CITY.chengdu, CITY.chongqing]);
  const reservation = page.days[0].steps.find(step => step.id === 'reserve');
  assert.equal(reservation.clock, '09:00-09:30');
  assert.equal(reservation.canOpenMap, true);
  assert.deepEqual(reservation.routeChoices, ['路线：公交，约 35 分钟，2.1 公里，地图估算，约 6 元']);
  assert.ok(reservation.lines.includes('费用约 50 元') && reservation.lines.includes('依据：用户必去'));
  assert.ok(reservation.lines.includes('预约线索，请以官方渠道的预约规则为准'));
  const rough = page.days[2].steps.find(step => step.id === 'rough');
  assert.deepEqual(rough.routeChoices, ['路线：步行，约 20 分钟，0.9 公里，按直线距离粗估']);
  assert.ok(rough.lines.includes('费用待核验'));
  assert.equal(rough.canOpenMap, false, 'a step without a map place has no map link');
  assert.equal(page.days[2].steps.find(step => step.id === 'meal').canOpenMap, false);
  assert.match(page.costText, /已知费用 56 元，另有 2 项待核验/);
  const revision = travelPlanPageView(plan, { ...plan, status: 'draft', revision: plan.revision + 1 });
  assert.equal(revision.pendingRevision, true);
  assert.equal(revision.statusLabel, '草稿待确认');
});

test('fares returned by the map count as known costs in the budget check and the daily total', async () => {
  const priced = { ...WUHOU, dwellMinutes: DWELL.short };
  const days = [day(TRIP.start, CITY.chengdu, '09:00', '12:00')];
  const places = [priced, { ...KUANZHAI, dwellMinutes: DWELL.short }];
  const transit = input(days, places, { transport: 'public', pace: PACE.packed,
    route: () => ({ minutes: 10, meters: 600, exact: true, costCny: 400 }) });
  const result = scheduleTrip(transit);
  const second = result.steps.filter(step => step.kind === 'visit')[1];
  assert.equal(second.routeCostCny, 400);
  assert.deepEqual(hardCodes(checkSchedule(result, transit)), []);
  assert.deepEqual(hardCodes(checkSchedule(result, { ...transit, budgetCny: 300 })), ['budget_exceeded']);
  const packed = applyBriefChanges(plannedBrief(), plannedBrief().version, { pace: PACE.packed }, NOW).brief;
  const outcome = await runTravelPlanning({ brief: packed, checkpoint: emptyTravelCheckpoint() },
    fakeMap({ async route(from, to) { return { ...walkRoute(from, to), costCny: 7 }; } }), signal(), progress());
  const fare = outcome.steps.find(step => step.route !== undefined);
  assert.equal(fare.route.costCny, 7);
  assert.ok(outcome.days.every(item => item.costCny >= 0));
  assert.ok(outcome.days.some(item => item.costCny > 0), 'the daily total includes fares');
});
// —— 攻略参考与地点核实 ——

test('places recommended by the guide are verified on the map and scheduled ahead of map-popularity results', async () => {
  const guideSuggestions = [{ name: SPOT.dufu.name, topic: '园林', dwellMinutes: 150, reason: '杜甫故居，园林清幽' },
    { name: SPOT.wenshu.name, topic: '古寺', dwellMinutes: 60, reason: '市区里的清净古刹' },
    { name: MISSING_SPOT.name, topic: '展馆', dwellMinutes: 90, reason: '查不到的地点' }];
  const guide = fakeGuide({ [CITY.chengdu]: guideSuggestions });
  const map = fakeMap();
  const outcome = await runTravelPlanning({ brief: plannedBrief(), checkpoint: emptyTravelCheckpoint() }, map, signal(), progress(), guide);
  assert.equal(outcome.kind, 'draft');
  // 攻略参考按城市拿到这次行程的条件：停留天数、兴趣、回避、同行人和节奏。
  const chengdu = guide.calls.find(call => call.city === CITY.chengdu);
  assert.deepEqual([chengdu.days, chengdu.interests, chengdu.avoid, chengdu.pace], [2, [INTEREST.food], [], 'balanced']);
  assert.equal(guide.calls.length, 2, 'every city on the trip gets its own recommendations');
  // 每个推荐地点都到地图上核实过；查不到的不安排，并在说明里如实告知。
  assert.ok(map.calls.includes(searchCall(CITY.chengdu, SPOT.dufu.name)));
  assert.ok(!outcome.steps.some(step => step.title === MISSING_SPOT.name));
  assert.ok(outcome.notes.some(note => note.includes('1 个攻略推荐的地点') && note.includes('没有查到')));
  const dufu = outcome.steps.find(step => step.title === SPOT.dufu.name);
  assert.equal(dufu.durationMinutes, 150, 'the guide suggested dwell time is used');
  assert.match(dufu.basis, /攻略推荐：杜甫故居/);
  // 核实过的攻略推荐地点只要排得下就会进入行程，不必让位给只按地图热度和兴趣找到的地点。
  for (const name of [SPOT.dufu.name, SPOT.wenshu.name]) {
    const step = outcome.steps.find(item => item.title === name);
    assert.ok(step !== undefined, name + ' is scheduled');
    assert.match(step.basis, /攻略推荐：/);
  }
  const basisTexts = outcome.steps.map(step => step.basis ?? '');
  assert.ok(basisTexts.some(text => text.indexOf('攻略推荐：') === 0), 'recommended places carry their reason');
  // 同一天里，只按地图热度找到的地点不会排在攻略推荐的地点前面。
  for (const date of TRIP.dateList) {
    const bases = outcome.steps.filter(step => step.date === date && step.kind === 'visit' && step.required !== true)
      .map(step => step.basis ?? '');
    const lastGuide = bases.reduce((last, text, index) => text.indexOf('攻略推荐：') === 0 ? index : last, -1);
    const firstPopularity = bases.findIndex(text => text === '地图热度');
    if (firstPopularity >= 0 && lastGuide >= 0) assert.ok(firstPopularity > lastGuide, date);
  }
});

test('a missing or failing guide falls back to scenic places found on the map', async () => {
  const bare = applyBriefChanges(plannedBrief(), plannedBrief().version, { interests: [], suggestions: [],
    removeMustVisit: [mustId(1), mustId(2)] }, NOW).brief;
  // 没有攻略参考：按通用游览关键词找景点，一天里除了用餐还有可去的地点。
  const map = fakeMap();
  const fallback = await runTravelPlanning({ brief: bare, checkpoint: emptyTravelCheckpoint() }, map, signal(), progress());
  assert.equal(fallback.kind, 'draft');
  assert.ok(map.calls.includes(searchCall(CITY.chengdu, FALLBACK_TOPIC.keyword)));
  const visits = fallback.steps.filter(step => step.kind === 'visit');
  assert.deepEqual(visits.map(step => step.title).sort(), [SPOT.dufu.name, SPOT.wenshu.name, SPOT.ciqikou.name].sort());
  assert.ok(visits.every(step => step.basis === '地图热度'));
  // 攻略参考出错：不影响规划，说明里告知这次只按地图热度安排。
  const broken = fakeGuide();
  broken.suggest = async () => { throw new Error('model unavailable'); };
  const withFailure = await runTravelPlanning({ brief: bare, checkpoint: emptyTravelCheckpoint() }, fakeMap(), signal(), progress(), broken);
  assert.equal(withFailure.kind, 'draft');
  assert.ok(withFailure.notes.some(note => note.includes('攻略参考暂时不可用')));
});

test('transport stops are never taken for a named place, and a plan with no place is refused instead of listing only meals', async () => {
  // 名称里带“武侯祠”的地铁站不会被当成武侯祠：只有真正的地点被选中。
  const metroOnly = fakeMap({ async searchPlaces(city, keyword) {
    return keyword === SPOT.wuhou.name ? [poi(METRO_STOP, 'optional', DWELL.short, { category: CATEGORY.metro })] : [];
  } });
  const withMust = applyBriefChanges(plannedBrief(), plannedBrief().version,
    { mustVisit: [{ id: mustId(1), name: SPOT.wuhou.name, city: CITY.chengdu }], interests: [], suggestions: [],
      removeMustVisit: [mustId(2)] }, NOW).brief;
  const notFound = await runTravelPlanning({ brief: withMust, checkpoint: emptyTravelCheckpoint() }, metroOnly, signal(), progress());
  assert.equal(notFound.kind, 'waiting');
  assert.match(notFound.waitingFor[0].message, /没有找到/);
  // 地图候选耗尽时报告数据不足，不要求用户指定必去点。
  const empty = fakeMap({ async searchPlaces() { return []; } });
  const bare = applyBriefChanges(plannedBrief(), plannedBrief().version, { interests: [], suggestions: [],
    removeMustVisit: [mustId(1), mustId(2)] }, NOW).brief;
  const nothing = await runTravelPlanning({ brief: bare, checkpoint: emptyTravelCheckpoint() }, empty, signal(), progress());
  assert.equal(nothing.kind, 'failed');
  assert.match(nothing.error, /地图暂未返回可安排的地点/);
  // 地图查询全部失败：规划失败并带回原因，而不是静默生成一份空行程。
  const offline = fakeMap({ async searchPlaces() { throw new Error('高德 Key 无效'); } });
  const failed = await runTravelPlanning({ brief: bare, checkpoint: emptyTravelCheckpoint() }, offline, signal(), progress());
  assert.equal(failed.kind, 'failed');
  assert.match(failed.error, /高德 Key 无效/);
});

test('cancelling the planning task also cancels the guide request', async () => {
  let cancelled = false;
  const signalState = { cancelled: false, throwIfCancelled() { if (this.cancelled) throw new Error('cancelled'); },
    onCancel(listener) { this.listeners = [...(this.listeners ?? []), listener]; return () => {}; }, listeners: [] };
  const guide = fakeGuide();
  guide.suggest = async () => { signalState.cancelled = true; signalState.listeners.forEach(listener => listener()); signalState.throwIfCancelled(); return []; };
  await assert.rejects(runTravelPlanning({ brief: plannedBrief(), checkpoint: emptyTravelCheckpoint() }, fakeMap(), signalState, progress(), guide),
    /cancelled/);
  assert.equal(guide.cancelled, true, 'the model request is cancelled together with the task');
});
// —— 天气与出行提示 —--

/** 四天行程的天气夹具：第一天下雨，第二天高温，第三天没有预报，第四天寒冷且温差大。 */
const WEATHER = {
  rainy: { dayWeather: '中雨', nightWeather: '小雨', dayTemp: 18, nightTemp: 12 },
  hot: { dayWeather: '晴', nightWeather: '多云', dayTemp: 33, nightTemp: 25 },
  cold: { dayWeather: '晴', nightWeather: '晴', dayTemp: 20, nightTemp: 2 }
};
const WEATHER_BY_DATE = index => [WEATHER.rainy, WEATHER.hot, undefined, WEATHER.cold][index];
const FORECAST_OF = index => {
  const item = WEATHER_BY_DATE(index);
  return item === undefined ? [] : [{ date: TRIP.dateList[index], dayWeather: item.dayWeather, nightWeather: item.nightWeather,
    dayTemp: item.dayTemp, nightTemp: item.nightTemp }];
};

test('the actual forecast informs travel advice, and a missing forecast is omitted', async () => {
  const map = fakeMap({ async forecast(city) {
    return TRIP.dateList.flatMap((date, index) => FORECAST_OF(index).map(item => ({ ...item, city, text: '预报' })));
  } });
  const outcome = await runTravelPlanning({ brief: plannedBrief(), checkpoint: emptyTravelCheckpoint() }, map, signal(), progress());
  assert.equal(outcome.kind, 'draft');
  const adviceOf = index => outcome.days.find(item => item.date === TRIP.dateList[index]).advice;
  assert.match(adviceOf(0), /当天有中雨.*带伞/);
  assert.match(adviceOf(1), /最高 33℃.*防晒/);
  assert.equal(adviceOf(2), undefined);
  const cold = adviceOf(3);
  assert.match(cold, /最低 2℃.*保暖/);
  assert.match(cold, /昼夜温差 18℃/);
  assert.equal(weatherAdvice(undefined), '');
  assert.equal(weatherAdvice({ date: TRIP.start, city: CITY.chengdu, text: '晴', dayWeather: '晴', nightWeather: '多云', dayTemp: 22, nightTemp: 15 }), '');
});

test('a rainy day prefers indoor places, without touching must-visit places', () => {
  const outdoor = poi({ ...SPOT.renmin, name: 'a-park' }, 'optional', DWELL.short, { category: CATEGORY.scenic });
  const indoor = poi({ ...SPOT.wenshu, name: 'b-museum' }, 'optional', DWELL.short, { category: CATEGORY.museum, indoor: true });
  const days = [day(TRIP.start, CITY.chengdu)];
  const dry = scheduleTrip(input(days, [outdoor, indoor]));
  const rainy = scheduleTrip(input(days, [outdoor, indoor], { badWeatherDates: [TRIP.start] }));
  const titles = result => result.steps.filter(step => step.kind === 'visit').map(step => step.title);
  assert.deepEqual(titles(dry).sort(), ['a-park', 'b-museum']);
  assert.deepEqual(titles(rainy), ['b-museum', 'a-park'], 'in rain the indoor place comes first');
  const must = { ...outdoor, key: 'poi:a-park', priority: 'must' };
  assert.equal(scheduleTrip(input(days, [must, indoor], { badWeatherDates: [TRIP.start] })).steps.find(step => step.title === 'a-park').required, true);
});
test('guide suggestions are parsed strictly: only complete entries survive, duplicates and fences are handled', () => {
  const reply = '```json\n' + JSON.stringify([
    { name: ' 甲地点 ', topic: '园林', dwellMinutes: 150, reason: '值得慢逛' },
    { name: '乙地点', topic: '展馆', dwellMinutes: '九十', reason: '了解历史' },
    { name: '甲地点', topic: '街区', dwellMinutes: 60, reason: '重复的地点' },
    { name: '', topic: '公园', dwellMinutes: 60, reason: '没有名称' },
    { name: '丙地点', topic: '', dwellMinutes: 60, reason: '没有类别' },
    { name: '丁地点', topic: '自然', reason: '没有停留时间' },
    '不是对象'
  ]) + '\n```';
  assert.deepEqual(parseTravelGuideSuggestions(reply), [
    { name: '甲地点', topic: '园林', dwellMinutes: 150, reason: '值得慢逛' },
    { name: '乙地点', topic: '展馆', dwellMinutes: 0, reason: '了解历史' },
    { name: '丁地点', topic: '自然', dwellMinutes: 0, reason: '没有停留时间' }
  ]);
  assert.deepEqual(parseTravelGuideSuggestions('抱歉，我无法给出建议'), []);
  assert.deepEqual(parseTravelGuideSuggestions('{"places": []}'), []);
  const many = Array.from({ length: 40 }, (_, index) => ({ name: '地点' + index.toString(), topic: '其它', dwellMinutes: 60, reason: '理由' }));
  assert.equal(parseTravelGuideSuggestions(JSON.stringify(many)).length, 12);
  // 请求里只有这次行程的条件。
  const request = travelGuideRequestText({ city: CITY.chengdu, days: 2, interests: [INTEREST.food], avoid: [], companions: '', pace: PACE.balanced });
  assert.deepEqual(JSON.parse(request), { city: CITY.chengdu, days: 2, interests: [INTEREST.food], avoid: [], companions: '', pace: PACE.balanced });
});
// —— 必去地点的匹配、评分筛选、开放时间、餐厅安排 —--

test('a must-visit place is matched even when the name is not exact, and true duplicates still ask the user', async () => {
  const base = applyBriefChanges(plannedBrief(), plannedBrief().version, { removeMustVisit: [mustId(1), mustId(2)] }, NOW).brief;
  const withMust = extra => applyBriefChanges(base, base.version, { mustVisit: extra }, NOW).brief;
  const names = {
    'a-park': CATEGORY.scenic, 'a-park-viewing-platform': CATEGORY.scenic, 'a-park-parking': '汽车服务;停车场;停车场',
    'a-park-gate': '风景名胜;风景名胜;风景名胜相关', 'b-museum': CATEGORY.museum
  };
  const map = fakeMap({ async searchPlaces(city, keyword) {
    const matched = Object.keys(names).filter(name => name.indexOf(keyword.slice(0, 5)) >= 0);
    if (matched.length === 0) return (MAP_PLACES[city] ?? {})[keyword] ?? [];
    return matched.map(name => poi({ ...SPOT.renmin, name }, 'optional', DWELL.short, { category: names[name] }));
  } });
  // 用户说“a-park观景台”：地图上没有完全同名的地点，去掉后缀后找到 a-park，停车场不会被当成景点。
  const relaxed = await runTravelPlanning({ brief: withMust([{ name: 'a-park观景台', city: CITY.chengdu }]),
    checkpoint: emptyTravelCheckpoint() }, map, signal(), progress());
  assert.equal(relaxed.kind, 'draft');
  assert.ok(relaxed.steps.some(step => step.title === 'a-park' && step.required === true));
  assert.ok(!relaxed.steps.some(step => step.title === 'a-park-parking'));
  // 名称完全对不上时如实说明没有找到。
  const missing = await runTravelPlanning({ brief: withMust([{ name: '不存在的观景台', city: CITY.chengdu }]),
    checkpoint: emptyTravelCheckpoint() }, map, signal(), progress());
  assert.equal(missing.kind, 'waiting');
  assert.match(missing.waitingFor[0].message, /没有找到/);
});

test('optional places need a good Amap rating, and a city with too few of them is topped up with lower-rated ones', async () => {
  const bare = applyBriefChanges(plannedBrief(), plannedBrief().version, { interests: [], suggestions: [],
    removeMustVisit: [mustId(1), mustId(2)] }, NOW).brief;
  const map = fakeMap({ async searchPlaces(city, keyword) {
    return [poi({ ...SPOT.dufu, name: 'top' }, 'optional', DWELL.long, { category: CATEGORY.scenic, rating: 4.8 }),
      poi({ ...SPOT.wenshu, name: 'average' }, 'optional', DWELL.standard, { category: CATEGORY.scenic, rating: RATING.average }),
      poi({ ...SPOT.jinli, name: 'unrated' }, 'optional', DWELL.short, { category: CATEGORY.scenic, rating: undefined }),
      poi({ ...SPOT.renmin, name: 'poor' }, 'optional', DWELL.short, { category: CATEGORY.scenic, rating: RATING.low })];
  } });
  const outcome = await runTravelPlanning({ brief: bare, checkpoint: emptyTravelCheckpoint() }, map, signal(), progress());
  assert.equal(outcome.kind, 'draft');
  const titles = outcome.steps.filter(step => step.kind === 'visit').map(step => step.title);
  assert.ok(titles.indexOf('top') >= 0 && titles.indexOf('unrated') < 0 && titles.indexOf('poor') < 0, titles.join(', '));
  // 只有一个高分地点、不足 3 个：评分 4.2 的地点补了进来，并写进说明。
  assert.ok(titles.indexOf('average') >= 0);
  assert.ok(outcome.notes.some(note => note.includes('补进了')));
});

test('a long visit can cross noon and lunch follows the visit', () => {
  const museum = { ...WUHOU, priority: 'optional', dwellMinutes: 120,
    openHours: parseOpenHours('10:30-13:00') };
  const result = scheduleTrip(input([day(TRIP.start, CITY.chengdu, '10:30', '16:00')], [museum]));
  const visit = result.steps.find(step => step.kind === 'visit');
  const lunch = result.steps.find(step => step.title === '午餐');
  assert.equal(visit?.endTime, '12:30');
  assert.ok(lunch && lunch.startTime >= visit.endTime);
});

test('a real candidate that cannot fit does not produce a confirmed-bookable meal-only draft', async () => {
  const bare = applyBriefChanges(createBrief('empty-schedule', 'empty-plan', NOW), 0,
    { cities: [{ city: CITY.chongqing }], startDate: TRIP.start, durationDays: 3 }, NOW).brief;
  const place = { ...HONGYA, priority: 'optional', category: CATEGORY.scenic, openTimeText: '09:00-09:10' };
  const result = await runTravelPlanning({ brief: bare, checkpoint: emptyTravelCheckpoint() },
    fakeMap({ async searchPlaces() { return [place]; } }), signal(), progress());
  assert.equal(result.kind, 'failed');
  assert.match(result.error, /景点|活动/);
});

test('category discovery can plan without named places, ratings, or a model', async () => {
  const brief = applyBriefChanges(plannedBrief(), plannedBrief().version, { interests: [], suggestions: [],
    removeMustVisit: [mustId(1), mustId(2)] }, NOW).brief;
  const result = await runTravelPlanning({ brief, checkpoint: emptyTravelCheckpoint() }, fakeMap({
    async searchPlaces(city, keyword) {
      if (city !== CITY.chengdu || !keyword.includes('博物馆')) return [];
      return [poi(SPOT.dufu, 'optional', DWELL.standard, { category: CATEGORY.museum, rating: undefined })];
    }
  }), signal(), progress());
  assert.equal(result.kind, 'draft');
  assert.ok(result.steps.some(step => step.kind === 'visit' && step.title === SPOT.dufu.name));
});

test('opening hours and closed days are respected: a museum closed on the visit day is moved or reported', () => {
  assert.deepEqual(parseOpenHours('周一至周日 09:00-17:00'), { open: '09:00', close: '17:00', closedWeekdays: [] });
  assert.deepEqual(parseOpenHours('周二至周日 09:00-17:30；周一闭馆'), { open: '09:00', close: '17:30', closedWeekdays: [1] });
  assert.deepEqual(parseOpenHours('周一、周三 闭馆; 周二、周四至周日 08:30-18:00'), { open: '08:30', close: '18:00', closedWeekdays: [1, 3] });
  assert.equal(parseOpenHours('全天开放'), null);
  assert.equal(parseOpenHours(''), null);
  assert.equal(openHoursText(undefined, ''), '开放时间暂无记录，出发前请确认');
  assert.match(openHoursText(parseOpenHours('09:00-17:00；周一闭馆'), ''), /09:00-17:00，周一闭馆/);
  const museum = poi({ ...SPOT.wenshu, name: '闭馆的博物馆' }, 'optional', DWELL.standard,
    { category: CATEGORY.museum, openHours: parseOpenHours('周二至周日 09:00-17:00；周一闭馆') });
  // 2027-04-05 是周一：这天不排这家博物馆，改到周二。
  const days = [day('2027-04-05', CITY.chengdu), day('2027-04-06', CITY.chengdu)];
  const result = scheduleTrip(input(days, [museum]));
  assert.equal(result.steps.filter(step => step.kind === 'visit')[0].date, '2027-04-06');
  // 只开放到 15:00 的地点：游览必须在这个时间之前结束。
  const early = poi({ ...SPOT.dufu, name: '早闭园' }, 'optional', DWELL.long, { category: CATEGORY.scenic,
    openHours: parseOpenHours('09:00-15:00') });
  const closing = scheduleTrip(input([day('2027-04-06', CITY.chengdu, '13:00', '18:00')], [early]));
  assert.ok(closing.steps.filter(step => step.kind === 'visit').every(step => step.endTime <= '15:00'));
  // 必去点在能安排的日期都闭馆：报告出来并说明需要的输入。
  const closedMust = { ...museum, key: 'poi:museum', priority: 'must' };
  const blocked = scheduleTrip(input([day('2027-04-05', CITY.chengdu)], [closedMust]));
  assert.ok(blocked.issues.some(issue => issue.code === 'closed_on_day'));
  assert.match(blocked.issues.find(issue => issue.code === 'closed_on_day').neededInput, /调整行程日期/);
  // 指定了固定时间的地点不在开放时段内：同样报告出来。
  const fixed = { ...early, key: 'poi:fixed', priority: 'must', fixedDate: '2027-04-06', fixedStart: '16:00' };
  const wrongTime = scheduleTrip(input([day('2027-04-06', CITY.chengdu)], [fixed]));
  assert.ok(wrongTime.issues.some(issue => issue.code === 'outside_opening_hours'));
});

function restaurant(name, rating, costCny) {
  return poi({ ...SPOT.kuanzhai, name }, 'optional', DWELL.short, { category: CATEGORY.food, rating, costCny });
}

test('a full day with feasible visits covers both morning and afternoon', () => {
  const visit = { ...KUANZHAI, dwellMinutes: 90 };
  const result = scheduleTrip(input([day(TRIP.start, CITY.chengdu, '09:00', '19:00')], [visit, RENMIN]));
  assert.ok(result.steps.some(step => step.kind === 'visit' && step.startTime < '12:00'));
  assert.ok(result.steps.some(step => step.kind === 'visit' && step.startTime >= '13:30' && step.startTime <= '16:30'));
});

test('a leg retains the recommended mode and ordered comparison after planning', async () => {
  const options = [{ mode: 'metro', minutes: 12, costCny: 3 }, { mode: 'taxi', minutes: 15, costCny: 25 },
    { mode: 'bus', minutes: 20, costCny: 2 }, { mode: 'walk', minutes: 28, costCny: 0 }];
  const result = await runTravelPlanning({ brief: plannedBrief(), checkpoint: emptyTravelCheckpoint() },
    fakeMap({ async route() { return { mode: 'metro', minutes: 12, meters: 1900, exact: true, costCny: 3, options }; } }),
    signal(), progress());
  assert.equal(result.kind, 'draft', JSON.stringify(result));
  const leg = result.steps.find(step => step.route?.mode === 'metro')?.route;
  assert.ok(leg?.fromName?.length > 0);
  assert.deepEqual(leg.options, options);
});

test('a hanging weather provider cannot stop the itinerary from reaching a draft', async () => {
  const report = progress();
  const result = await runTravelPlanning({ brief: plannedBrief(), checkpoint: emptyTravelCheckpoint() },
    fakeMap({ forecast() { return new Promise(() => {}); } }), signal(), report);
  assert.equal(result.kind, 'draft', JSON.stringify(result));
  assert.ok(report.phases.includes('dining'));
  assert.ok(result.days.every(day => day.weather === ''));
});

test('lunch and dinner get a nearby restaurant chosen from Amap candidates', async () => {
  const restaurants = [restaurant('茶颜悦色', 4.9, 18), restaurant('老码头火锅', 4.7, 88),
    restaurant('巷子面馆', 4.4, 25), restaurant('评分一般的快餐', 3.9, 20)];
  const map = fakeMap({ async searchRestaurants(latitude, longitude, radiusMeters) {
    return radiusMeters < 3000 ? restaurants : [];
  } });
  const guide = fakeGuide();
  guide.pickMeals = async request => ({ lunch: request.lunch[0].name, dinner: '候选里没有的餐厅' });
  const outcome = await runTravelPlanning({ brief: plannedBrief(), checkpoint: emptyTravelCheckpoint() }, map, signal(), progress(), guide);
  assert.equal(outcome.kind, 'draft');
  const meals = outcome.steps.filter(step => step.kind === 'meal');
  assert.ok(meals.length > 0 && meals.every(step => step.date !== TRIP.switchDay));
  // 午餐按攻略参考选的来；晚餐的选择不在候选里，改按评分挑选，并且尽量不与午餐重复。
  assert.ok(meals.some(step => step.title.endsWith('老码头火锅')));
  assert.ok(meals.every(step => !step.title.includes('茶颜悦色')));
  assert.ok(meals.every(step => step.title.indexOf('评分一般的快餐') < 0), 'low-rated restaurants are never used');
  assert.ok(meals.every(step => step.title.indexOf('候选里没有的餐厅') < 0));
  const lunch = meals.find(step => step.title.endsWith('老码头火锅'));
  assert.equal(lunch.costState, 'rough');
  assert.equal(lunch.estimatedCny, 88);
  assert.equal(lunch.rating, 4.7);
  assert.ok(lunch.poiId !== undefined && (lunch.address ?? '').length > 0);
  assert.equal(guide.calls.length, 2, 'the place suggestions are still requested for both cities');
  // 没有模型时按评分挑选：午餐和晚餐尽量是不同的餐厅。
  const fallback = await runTravelPlanning({ brief: plannedBrief(), checkpoint: emptyTravelCheckpoint() }, map, signal(), progress());
  const selected = fallback.steps.filter(step => step.kind === 'meal' && step.poiId !== undefined);
  assert.ok(selected.length > 0);
  for (const date of TRIP.dateList) {
    const ids = selected.filter(step => step.date === date).map(step => step.poiId);
    assert.equal(new Set(ids).size, ids.length);
  }
  // 附近没有评分合格的餐厅：保留用餐时间，并在说明里告知。
  const none = fakeMap({ async searchRestaurants() { return [restaurant('评分一般的快餐', 3.9, 20)]; } });
  const empty = await runTravelPlanning({ brief: plannedBrief(), checkpoint: emptyTravelCheckpoint() }, none, signal(), progress());
  assert.ok(empty.steps.filter(step => step.kind === 'meal').every(step => step.title.endsWith('餐厅待定')));
  assert.ok(empty.notes.some(note => note.includes('没有查到评分合格的餐厅')));
  assert.equal(parseCostCny('人均:58元'), 58);
  assert.equal(parseCostCny('免费'), 0);
  assert.equal(parseCostCny(''), undefined);
});

test('meal picks must come from the candidates, and the meal request lists both candidate sets', () => {
  const pick = parseTravelMealPick('```json\n{"lunch":"甲","dinner":"乙","extra":1}\n```', ['甲', '丙'], ['乙']);
  assert.deepEqual(pick, { lunch: '甲', dinner: '乙' });
  assert.deepEqual(parseTravelMealPick('{"lunch":"不在候选","dinner":"乙"}', ['丙'], ['乙']), { lunch: '', dinner: '乙' });
  assert.deepEqual(parseTravelMealPick('无法推荐', ['甲'], ['乙']), { lunch: '', dinner: '' });
  const request = travelMealRequestText({ city: CITY.chengdu, weekday: '周六', interests: [INTEREST.food], avoid: [],
    lunch: [{ name: '甲', rating: 4.6, costCny: 58, address: '甲地址' }], dinner: [] });
  assert.deepEqual(JSON.parse(request), { city: CITY.chengdu, weekday: '周六', interests: [INTEREST.food], avoid: [],
    lunch: [{ name: '甲', rating: 4.6, costCny: 58, address: '甲地址' }], dinner: [] });
});

test('known city arrival and departure independently constrain their respective days', () => {
  const brief = readyBrief();
  brief.arrival = { clock: '10:30' };
  brief.departure = { clock: '15:30' };
  const scheduled = buildScheduleInput(brief, [], emptyTravelCheckpoint());
  assert.equal(scheduled.days[0].startTime, '10:45');
  assert.equal(scheduled.days.at(-1).endTime, '14:45');
});

test('self-drive uses driving routes and bounds both ends of the trip without station buffers', async () => {
  const brief = applyBriefChanges(createBrief('drive-trip', 'drive-plan', NOW), 0, {
    cities: [{ city: CITY.chengdu }], startDate: TRIP.start, durationDays: 2,
    arrival: { clock: '10:30', mode: 'drive' }, departure: { clock: '16:00', mode: 'drive' }
  }, NOW).brief;
  const modes = [];
  const result = await runTravelPlanning({ brief, checkpoint: emptyTravelCheckpoint() },
    fakeMap({ async route(from, to, mode) {
      modes.push(mode);
      return walkRoute(from, to);
    } }), signal(), progress());
  assert.equal(result.kind, 'draft', JSON.stringify(result));
  assert.ok(result.days.every(day => day.transport.includes('自驾')));
  assert.ok(modes.every(mode => mode === 'drive'));
  assert.match(result.days[0].arrivalNote, /10:30 自驾抵达/);
  assert.match(result.days.at(-1).departureNote, /16:00 自驾返程/);
  assert.ok(result.steps.filter(step => step.date === TRIP.start).every(step => step.startsAt.slice(11, 16) >= '10:30'));
  assert.ok(result.steps.filter(step => step.date !== TRIP.start).every(step => step.endsAt.slice(11, 16) <= '16:00'));
});

test('booked hotel anchors activities and the final departure reserves the station connection', async () => {
  const brief = applyBriefChanges(createBrief('hotel-trip', 'hotel-plan', NOW), 0, {
    cities: [{ city: CITY.chengdu }], startDate: TRIP.start, durationDays: 2,
    arrival: { clock: '10:30', station: 'arrival station' },
    departure: { clock: '16:00', station: 'return station', mode: 'train' },
    hotels: [{ city: '', name: 'Booked Hotel', checkIn: '', checkOut: '' }]
  }, NOW).brief;
  const base = fakeMap();
  const map = fakeMap({
    async searchPlaces(city, keyword) {
      if (['arrival station', 'return station', 'Booked Hotel'].includes(keyword)) return [{ ...KUANZHAI, name: keyword, poiId: keyword }];
      return base.searchPlaces(city, keyword);
    },
    async route() { return { minutes: 10, meters: 500, exact: true }; }
  });
  const result = await runTravelPlanning({ brief, checkpoint: emptyTravelCheckpoint() }, map, signal(), progress());
  assert.equal(result.kind, 'draft', JSON.stringify(result));
  assert.equal(result.days.length, 2);
  assert.ok(result.days.every(item => item.transport.includes('Booked Hotel')));
  assert.match(result.days.at(-1).transport, /15:00/);
  assert.match(result.days[0].arrivalNote, /10:30.*arrival station.*离站.*Booked Hotel.*15 分钟/);
  assert.match(result.days.at(-1).departureNote, /16:00.*45 分钟.*15:00.*Booked Hotel.*15 分钟.*15:15.*return station/);
  assert.ok(result.steps.every(step => step.date !== TRIP.start || !step.startsAt || step.startsAt.slice(11, 16) >= '11:00'));
});

test('luggage and airport connections are counted once, direct departure skips the hotel', async () => {
  const base = fakeMap();
  const map = fakeMap({
    async searchPlaces(city, keyword) {
      if (['Airport', 'Hotel'].includes(keyword)) return [{ ...KUANZHAI, name: keyword, poiId: keyword, key: keyword }];
      return base.searchPlaces(city, keyword);
    },
    async route(from, to) {
      return { minutes: to.name === 'Airport' ? 48 : 24, meters: 500, mode: 'walk', exact: true };
    }
  });
  for (const direct of [false, true]) {
    const brief = applyBriefChanges(createBrief('pickup', 'p', NOW), 0, {
      cities: [{ city: CITY.chengdu }], startDate: TRIP.start, durationDays: 2,
      arrival: { clock: '08:00', mode: 'drive' },
      departure: { clock: '16:00', station: 'Airport', mode: 'flight', direct,
        luggageMinutes: direct ? 0 : 20, bufferMinutes: direct ? 150 : 120 },
      hotels: [{ city: '', name: 'Hotel', checkIn: '', checkOut: '' }]
    }, NOW).brief;
    const result = await runTravelPlanning({ brief, checkpoint: emptyTravelCheckpoint() }, map, signal(), progress());
    assert.equal(result.kind, 'draft');
    const last = result.days.at(-1);
    if (direct) {
      assert.match(last.departureNote, /150 分钟.*13:30/);
      assert.doesNotMatch(last.departureNote, /先回|取行李/);
    } else {
      assert.match(last.departureNote, /12:10.*取行李.*20 分钟.*13:00/);
      const steps = result.steps.filter(s => s.date === last.date);
      assert.ok(steps.filter(s => s.kind === 'visit').every(s => s.endsAt.slice(11, 16) <= '12:10'));
      assert.ok(steps.every(s => s.endsAt.slice(11, 16) <= '12:10' || s.title.includes('Hotel')));
    }
  }
});

test('late arrival protects sleep and a same-day tight connection is transport only', async () => {
  for (const durationDays of [1, 2]) {
    const brief = applyBriefChanges(createBrief('night', 'p', NOW), 0, {
      cities: [{ city: CITY.chengdu }], startDate: TRIP.start, durationDays,
      arrival: { clock: durationDays === 1 ? '11:30' : '23:30', mode: 'flight' },
      departure: { clock: durationDays === 1 ? '13:00' : '18:00', mode: 'flight' }
    }, NOW).brief;
    const result = await runTravelPlanning({ brief, checkpoint: emptyTravelCheckpoint() }, fakeMap(), signal(), progress());
    assert.equal(result.kind, 'draft');
    assert.match(result.days[0].transport, /纯交通/);
    if (durationDays === 2) {
      assert.match(result.days[0].arrivalNote, /末班.*入住/);
      assert.ok(result.steps.every(s => s.startsAt.slice(11, 16) >= '09:45'));
    }
  }
});

test('hotel round trips group nearby sights together instead of crossing town and back', () => {
  const base = poi(SPOT.kuanzhai);
  const hotel = { ...base, key: 'hotel', name: 'Hotel', latitude: 30.66, longitude: 104.06 };
  const places = [
    { ...base, key: 'near-a', name: 'Near A', latitude: 30.661, longitude: 104.062, dwellMinutes: 90 },
    { ...base, key: 'near-b', name: 'Near B', latitude: 30.664, longitude: 104.064, dwellMinutes: 90 },
    { ...base, key: 'remote', name: 'Remote', latitude: 30.96, longitude: 104.06,
      recommended: true, dwellMinutes: 90, preferredPeriod: 'afternoon' }
  ];
  const anchored = { ...day(TRIP.start, CITY.chengdu), startPlace: hotel, endPlace: hotel };
  const outcome = scheduleTrip(input([anchored], places, {
    transport: 'mixed',
    route(from, to) {
      const meters = travelStraightMeters(from.latitude, from.longitude, to.latitude, to.longitude);
      return { minutes: meters < 2000 ? 5 : 40, meters, mode: 'taxi', exact: true };
    }
  }));
  assert.deepEqual(outcome.placedKeys.slice().sort(), ['near-a', 'near-b']);
  assert.equal(outcome.steps.find(step => step.kind === 'visit').routeMinutes, 20);
});

test('a 16:00 flight keeps the afternoon for the airport and exposes hotel and terminal uncertainty', async () => {
  const brief = applyBriefChanges(createBrief('air-trip', 'air-plan', NOW), 0, {
    cities: [{ city: CITY.chengdu }], startDate: TRIP.start, durationDays: 2,
    arrival: { clock: '10:30', mode: 'flight' }, departure: { clock: '16:00', mode: 'flight' }
  }, NOW).brief;
  const result = await runTravelPlanning({ brief, checkpoint: emptyTravelCheckpoint() }, fakeMap(), signal(), progress());
  assert.equal(result.kind, 'draft');
  assert.match(result.days[0].arrivalNote, /机场待确认.*酒店待确认/);
  const lastDay = result.days.at(-1);
  assert.match(lastDay.departureNote, /16:00.*120 分钟.*14:00.*机场待确认/);
  assert.match(lastDay.departureNote, /下午.*返程/);
  const plan = prepareTripPlan('air-plan', '航班攻略', brief.cities, result.steps);
  plan.days = result.days;
  assert.equal(travelPlanPageView(plan, null).days.at(-1).departureNote, lastDay.departureNote);
  assert.ok(travelPlanLines(plan).some(line => line.includes(lastDay.departureNote)));
});
