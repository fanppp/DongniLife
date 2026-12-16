import test from 'node:test';
import assert from 'node:assert/strict';
import { applyBriefChanges } from '../entry/src/main/ets/domain/travel/PlanningBrief.ts';
import { TravelPlanningService } from '../entry/src/main/ets/domain/travel/TravelPlanningService.ts';
import { upcomingJourneyVisit } from '../entry/src/main/ets/domain/travel/TravelJourneyView.ts';
import { TravelPlanViewModel } from '../entry/src/main/ets/services/travel/TravelPlanViewModel.ets';
import { applyTravelTaskEvents, createTravelTask, travelSubmissionKey } from '../entry/src/main/ets/domain/travel/TravelTask.ts';
import { ACCOUNT, CITY, JOURNEY, KUANZHAI, MAP_PLACES, NO_WAIT_MS, NOW, SESSION, SPOT, TRIP, WUHOU, fakeMap, mustId, plannedBrief, readyBrief,
  settled, tick, travelEnvironment as environment, visitId } from './fixtures/travel-planning-fixtures.mjs';

const intent = (action, extra = {}) => ({ action, ...extra });

test('transport-only days survive the service draft, chat summary and publish paths', async () => {
  const env = environment();
  const view = await env.service.resolveTravelIntent(intent('create', { startWhenReady: true, changes: {
    cities: [{ city: CITY.chengdu }], startDate: TRIP.start, durationDays: 1,
    arrival: { clock: '12:15', mode: 'train' }, departure: { clock: '14:30', mode: 'flight' }
  } }), SESSION);
  assert.equal(view.action, 'draft', view.message);
  assert.match(view.planText.join(' '), /纯交通日/);
  assert.equal((await env.service.publishTripPlan(view.plan.id, view.plan.revision, SESSION)).plan.status, 'confirmed');
});

test('weather reviews respect date, city, expiry, cancellation and persistent per-step deduplication', async () => {
  let now = '2027-02-04T08:00:00+08:00';
  let count = 0;
  let text = '雨';
  const date = TRIP.start;
  const city = CITY.chengdu;
  const env = environment({ now: () => now, map: fakeMap({ async forecast(request) {
    count++;
    if (!text) throw new Error('timeout');
    return [{ city: request, date, text, dayWeather: text }];
  } }) });
  let state;
  env.store.loadWeatherReview = () => state;
  env.store.saveWeatherReview = next => { state = structuredClone(next); };
  const plan = { id: 'rain', status: 'confirmed', title: city, revision: 4, stays: [{ city, startDate: date, endDate: date }],
    days: [{ city, date, weather: '', transport: '', costCny: 0, pendingCosts: 0 }],
    steps: [{ city, date, id: 'garden', title: '花园', kind: 'visit', indoor: false }] };
  env.store.savePlan(plan);
  const review = (force = false) => env.service.reviewWeather(plan.id, force);
  assert.deepEqual(await review(), []);
  assert.equal(count, 0);
  now = date + 'T00:01:00+08:00';
  assert.match((await review())[0], /花园/);
  env.service = new TravelPlanningService(env.deps);
  assert.deepEqual(await review(), []);
  assert.equal(count, 1);
  assert.deepEqual(await review(true), []);
  assert.equal(count, 2);
  assert.equal(env.store.loadPlans()[0].revision, 4);
  now = date + 'T07:01:00+08:00';
  text = '';
  assert.deepEqual(await review(), []);
  assert.match(env.service.readPlan(plan.id).plan.days[0].weather, /待更新/);
  text = '晴';
  await review(true);
  text = '雨';
  assert.equal((await review(true)).length, 1);
  plan.days[0].city = plan.steps[0].city = CITY.chongqing;
  env.store.savePlan(plan);
  assert.match((await review())[0], /重庆/);
  const before = count;
  env.store.savePlan({ ...plan, status: 'cancelled' });
  assert.deepEqual(await review(true), []);
  assert.equal(count, before);
});

test('companion and travel date recover an older trip across sessions after 90 days', async () => {
  const env = environment();
  for (const who of ['父母','朋友']) {
    await env.service.resolveTravelIntent(intent('create', { changes: { cities: [{ city: CITY.chengdu }],
      companions: who, decisions: ['下午抵达'], pending: ['订酒店'], startDate: TRIP.start, durationDays: 2 } }), SESSION);
  }
  const service = new TravelPlanningService({ ...env.deps, now: () => new Date(Date.parse(NOW)+90*86400000).toISOString() });
  const open = travelDate => service.resolveTravelIntent(intent('open', { mention: CITY.chengdu, companion: '父母', travelDate }), {sessionId:'fresh'});
  const found = await open(TRIP.start);
  assert.deepEqual(found.brief?.pending, ['订酒店']);
  assert.deepEqual(found.brief.decisions, ['下午抵达']);
  assert.equal((await open('2030-01-01')).action, 'error');
});

test('delay uses the reported location, asks before a train, and rejects drafts after a progress update', async () => {
  const date = TRIP.dateList[0];
  const at = hour => date + 'T' + hour + ':00+08:00';
  const env = environment({ now: () => at('11:00'), map: {
    async searchPlaces(city, name) { assert.equal(name, '酒店'); return [{ name, city }]; },
    async route(from, to, mode) {
      assert.equal(to.name, '公园');
      assert.equal(mode, 'mixed');
      return { mode: 'taxi', minutes: 20, meters: 2200, exact: true };
    }
  } });
  const visit = { id: 'park', title: '公园', date, city: CITY.chengdu, completed: false, kind: 'visit',
    latitude: 30, longitude: 104, startsAt: at('10:00'), endsAt: at('11:00') };
  const train = { ...visit, id: 'train', title: '火车', kind: 'transfer', startsAt: at('15:00'), endsAt: at('16:00') };
  const plan = { id: 'delay', title: '成都', status: 'confirmed', revision: 4,
    stays: [{ city: CITY.chengdu, startDate: date, endDate: date }], steps: [visit, train] };
  env.store.savePlan(plan);
  const request = (location, time = '11:05') => env.service.resolveTravelIntent(intent('revise', {
    targetId: plan.id, expectedVersion: 4, adjustment: { action: 'delay', date, time, location } }), SESSION);
  assert.match((await request()).message, /在哪里/);
  assert.match((await request('酒店', '14:10')).message, /赶不上/);
  assert.equal(env.store.loadPlanDrafts().length, 0);
  const draft = await request('酒店');
  assert.equal(draft.action, 'draft', draft.message);
  assert.equal(draft.plan.steps[0].route.minutes, 35, '20 minutes by taxi plus 15 minutes of transfer time');
  assert.equal(draft.plan.steps[0].startsAt, at('11:40'));
  assert.equal(draft.plan.steps[0].endsAt, at('12:40'));
  assert.equal(draft.plan.steps[1].startsAt, train.startsAt);
  assert.equal(env.service.setStepFlag(plan.id, 4, 'park', 'lock', true).ok, true);
  assert.equal((await env.service.publishTripPlan(plan.id, 5, SESSION)).ok, false);
  assert.equal(env.store.data.plans[0].steps[0].locked, true);
});

test('day three adjustment preserves bookings and progress, publishes once and previews undo after restart', async () => {
  const [one, two, today, four] = TRIP.dateList;
  const env = environment({ now: () => today + 'T11:00:00+08:00' });
  const visit = (date, hour, flags = {}) => ({ date, city: CITY.chengdu, id: date + hour, kind: 'visit',
    title: date + hour, startsAt: date + 'T' + hour + ':00:00+08:00', durationMinutes: 45, completed: false, ...flags });
  const steps = [visit(one, '09'), visit(two, '09'), visit(today, '08', { completed: true }),
    visit(today, '10', { skipped: true }), visit(today, '12'), visit(today, '15', { bookingState: 'confirmed' }),
    visit(today, '17', { locked: true }), visit(four, '09')];
  const plan = { id: 'on-tour', title: '成都', stays: [{ city: CITY.chengdu, startDate: one, endDate: four }],
    status: 'confirmed', revision: 8, steps };
  env.store.savePlan(plan);
  const adjust = (action, expectedVersion) => env.service.resolveTravelIntent(intent('revise',
    { targetId: plan.id, expectedVersion, adjustment: { action, date: today, time: '11:00', reason: '累了' } }), SESSION);
  const preview = await adjust('reduce', 8);
  assert.equal(preview.action, 'draft', preview.message);
  assert.deepEqual(JSON.parse(JSON.stringify(preview.plan.steps)), steps.filter(step => step !== steps[4]));
  assert.match(preview.planText.join(' '), /累了/);
  assert.deepEqual(env.store.data.plans[0], plan);
  const other = new TravelPlanningService(env.deps);
  const results = await Promise.all([env.service, other].map(service => service.publishTripPlan(plan.id, 9, SESSION)));
  assert.equal(results.filter(result => result.ok).length, 1);
  assert.equal(other.setStepCompleted(plan.id, 9, steps[5].id, true).ok, true);
  env.service = new TravelPlanningService(env.deps);
  const undo = await adjust('undo', 10);
  assert.equal(undo.action, 'draft', undo.message);
  assert.equal(undo.plan.steps[5].completed, true);
  assert.equal(undo.plan.steps[4].id, steps[4].id);
  assert.equal((await env.service.publishTripPlan(plan.id, 11, SESSION)).plan.revision, 11);
});

test('mixed chat rejects conflicting and missing references without modifying the bound trip', async () => {
  const env = environment();
  const create = city => env.service.resolveTravelIntent(intent('create', { startWhenReady: true,
    changes: { cities: [{ city }], startDate: TRIP.start, durationDays: 2, ...JOURNEY } }), SESSION);
  const first = await create(CITY.chengdu);
  const second = await create(CITY.chongqing);
  const revise = hint => env.service.resolveTravelIntent(intent('revise', { ...hint, changes: { title: '家人出游' } }), SESSION);
  const before = JSON.stringify(env.store.data);
  assert.equal((await revise({ targetId: 'missing' })).action, 'error');
  assert.equal((await revise({ targetId: second.plan.id, mention: CITY.chengdu })).action, 'error');
  assert.equal((await revise({ referenced: true })).action, 'select');
  assert.equal(JSON.stringify(env.store.data), before);
  assert.equal((await revise({ mention: CITY.chengdu })).plan.id, first.plan.id);
  await create(CITY.chengdu);
  const pick = await revise({ mention: CITY.chengdu });
  assert.equal(pick.action, 'select');
  const [,token] = pick.card.actions[0].message.split(' ');
  assert.equal((await env.service.selectTravelTarget(token, 0, {sessionId:'other'})).action, 'error');
  const selected = await env.service.selectTravelTarget(token, 0, SESSION);
  assert.equal(selected.plan.id, pick.options[0].id);
  assert.equal(selected.plan.title, '家人出游');
  assert.equal((await env.service.selectTravelTarget(token, 0, SESSION)).action, 'error');
  const stale = await revise({ mention: CITY.chengdu });
  const changed = env.store.loadPlans().find(plan => plan.id === stale.options[0].id);
  env.store.savePlan({ ...changed, revision: changed.revision+1 });
  assert.equal((await env.service.selectTravelTarget(stale.card.actions[0].message.split(' ')[1], 0, SESSION)).action, 'error');
});

test('app defaults acknowledge a submitted task immediately and progress reads only newer events', async () => {
  const env = environment({ confirmWaitMs: undefined });
  const brief = plannedBrief();
  env.store.saveBrief(brief);
  const receipt = await env.service.confirmBrief(brief.id, brief.version, SESSION);
  assert.ok(['queued', 'running'].includes(receipt.task.state));
  const taskId = receipt.task.taskId;
  const numbers = receipt.events.map(event => event.seq);
  const cursor = Math.max(...numbers);
  await settled(env, taskId);
  const done = await env.service.readTravelTask(taskId, cursor, SESSION);
  assert.equal(done.task.state, 'succeeded');
  assert.equal(done.task.taskId, taskId);
  assert.ok(done.events.length > 0 && done.events.every(event => event.seq > cursor));
  assert.equal(env.harness.calls.length, 1);
});

async function plannedDraft(env) {
  const brief = plannedBrief();
  env.store.saveBrief(brief);
  const view = await env.service.confirmBrief(brief.id, brief.version, SESSION);
  return { brief, view };
}

test('deleted and superseded tasks do not report storage failure or recreate a binding', async () => {
  const env = environment();
  const {view} = await plannedDraft(env);
  const old = view.task.taskId;
  const revised = await env.service.resolveTravelIntent(intent('revise', { targetId: view.plan.id,
    changes: { budgetCny: 4000 } }), SESSION);
  assert.match((await env.service.readTravelTask(old, 0, SESSION)).message, /已更新/);
  await env.service.cancelTripPlan(revised.plan.id, revised.plan.revision, true);
  assert.equal(env.store.loadSessionBinding(SESSION.sessionId), null);
  const restarted = new TravelPlanningService(env.deps);
  assert.match((await restarted.readTravelTask(old, 0, SESSION)).message, /已删除/);
  assert.equal(env.harness.calls.length, 2);
});

test('a brief is collected one missing field at a time and text answers update the session brief', async () => {
  const env = environment();
  let view = await env.service.resolveTravelIntent(intent('create', { changes: { cities: [{ city: CITY.chengdu }, { city: CITY.chongqing }] } }), SESSION);
  assert.equal(view.action, 'ask');
  assert.match(view.message, /哪天出发/);
  assert.equal(view.card.actions[0].input, true);
  view = await env.service.resolveTravelIntent(intent('update', { changes: { startDate: TRIP.start, durationDays: TRIP.dateList.length } }), SESSION);
  assert.match(view.message, /各待几天/);
  assert.equal(view.brief.endDate, TRIP.end);
  view = await env.service.resolveTravelIntent(intent('update',
    { changes: { cities: [{ city: CITY.chengdu, days: 2 }, { city: CITY.chongqing, days: 2 }] } }), SESSION);
  assert.equal(view.action, 'ask');
  assert.match(view.message, /首日几点抵达、末日几点返程/);
  assert.equal(env.harness.calls.length, 0);
  view = await env.service.resolveTravelIntent(intent('update', { changes: JOURNEY }), SESSION);
  assert.equal(view.action, 'confirm');
  assert.equal(env.store.data.briefs.length, 1, 'the three answers belong to one brief');
  assert.equal(env.store.data.bindings[SESSION.sessionId].version, view.brief.version);
  assert.match(view.card.text, /目的地：成都、重庆/);
  assert.ok(view.card.actions[0].message.includes(view.brief.id) && view.card.actions[0].message.includes(view.brief.version.toString()));
  const invalid = await env.service.resolveTravelIntent(intent('update', { changes: { budgetCny: -5 } }), SESSION);
  assert.equal(invalid.ok, false);
  assert.equal(invalid.action, 'error');
});

test('a new destination starts automatically without changing the previous trip', async () => {
  const env = environment();
  const first = await env.service.resolveTravelIntent(intent('create', {
    changes: { cities: [{ city: CITY.chongqing }], startDate: TRIP.start, durationDays: 2 }
  }), SESSION);
  const result = await env.service.resolveTravelIntent(intent('update', {
    startWhenReady: true, changes: { cities: [{ city: CITY.chengdu }], startDate: TRIP.start, durationDays: 2, ...JOURNEY }
  }), SESSION);
  assert.equal(result.action, 'draft');
  assert.equal(env.harness.calls.length, 1);
  assert.notEqual(env.store.data.bindings[SESSION.sessionId].briefId, first.brief.id);
  const rejected = await env.service.resolveTravelIntent(intent('update', {
    targetId: 'missing-id', changes: { budgetCny: 1000 }
  }), SESSION);
  assert.equal(rejected.ok, false);
});

test('explicitly creating the same destination and dates creates an independent trip', async () => {
  const env = environment();
  const changes = { cities: [{ city: CITY.chengdu }], startDate: TRIP.start, durationDays: 2, ...JOURNEY };
  const first = await env.service.resolveTravelIntent(intent('create', { startWhenReady: true, changes }), SESSION);
  const second = await env.service.resolveTravelIntent(intent('create', { startWhenReady: true, changes }), SESSION);
  assert.equal(first.action, 'draft');
  assert.equal(second.action, 'draft');
  assert.notEqual(first.plan.id, second.plan.id);
  assert.notEqual(first.task.taskId, second.task.taskId);
  assert.equal(env.store.data.plans.length, 2);
  const old = await env.service.readTravelTask(first.task.taskId, 0, SESSION);
  assert.equal(old.plan.id, first.plan.id);
  assert.equal(env.store.data.bindings[SESSION.sessionId].briefId, second.plan.briefId);
});

test('cancelling a published trip keeps its record and prevents publishing it again', async () => {
  const env = environment({ onPlanCancelled: async () => { throw new Error('事件存储暂不可用'); } });
  const { view } = await plannedDraft(env);
  const published = await env.service.publishTripPlan(view.plan.id, view.plan.revision, SESSION);
  const cancelled = await env.service.cancelTripPlan(view.plan.id, published.plan.revision);
  assert.equal(cancelled.ok, true);
  const saved = env.service.readPlan(view.plan.id);
  assert.equal(saved.plan.status, 'cancelled');
  assert.equal((await env.service.publishTripPlan(saved.plan.id, saved.plan.revision, SESSION)).ok, false);
  assert.equal((await env.service.listJourneys()).length, 0);
  const records = await env.service.listJourneys(true);
  assert.equal(records[0].state, 'cancelled');
  assert.equal(records[0].steps.length, saved.plan.steps.length);
  assert.equal((await env.service.cancelTripPlan(saved.plan.id, saved.plan.revision, true)).ok, true);
  assert.equal((await env.service.listJourneys(true)).length, 0);
});

test('a legacy weather failure can be dismissed and stays hidden after recovery', async () => {
  const env = environment();
  const brief = plannedBrief();
  env.store.saveBrief(brief);
  const result = await env.service.confirmBrief(brief.id, brief.version, SESSION);
  const record = env.store.data.tasks.find(task => task.taskId === result.task.taskId);
  env.store.data.plans.length = 0;
  env.store.saveTask({ ...record, state: 'failed', error: '天气查询失败' });
  assert.equal((await env.service.listJourneys())[0].state, 'failed');
  assert.equal((await env.service.dismissFailedJourney(record.taskId)).ok, true);
  const reopened = new TravelPlanningService(env.deps);
  await reopened.recover();
  assert.deepEqual(await reopened.listJourneys(), []);
  assert.equal((await reopened.retryTravelTask(record.taskId, SESSION)).ok, false);
});

test('home travel recommendations follow active visits and exclude finished and elapsed visits', async () => {
  const env = environment();
  const { view } = await plannedDraft(env);
  assert.equal(upcomingJourneyVisit((await env.service.listJourneys())[0], TRIP.start, 0), undefined);
  const published = await env.service.publishTripPlan(view.plan.id, view.plan.revision, SESSION);
  const journey = (await env.service.listJourneys())[0];
  const first = journey.activeVisits[0];
  assert.equal(upcomingJourneyVisit(journey, first.date, 0).id, first.id);
  assert.notEqual(upcomingJourneyVisit(journey, first.date, Date.parse(first.endsAt))?.id, first.id);
  assert.equal(env.service.setStepCompleted(journey.planId, published.plan.revision, first.id, true).ok, true);
  assert.notEqual(upcomingJourneyVisit((await env.service.listJourneys())[0], first.date, 0)?.id, first.id);
});

test('confirming a brief runs the planning task once and produces a draft', async () => {
  const env = environment();
  const { brief, view } = await plannedDraft(env);
  assert.equal(view.action, 'draft');
  assert.equal(env.harness.calls.length, 1);
  assert.match(env.harness.calls[0].goal, /规划攻略：成都、重庆 4 日游/);
  assert.equal(env.store.data.plans.length, 1);
  assert.equal(view.plan.status, 'draft');
  assert.equal(view.plan.briefVersion, brief.version);
  assert.ok(view.plan.steps.some(step => step.id === visitId('must:' + mustId(1))));
  assert.ok(view.planText.some(line => line.includes('待确认车次')), 'the cross-city step without a time is listed as pending');
  // 重复确认同一版本返回同一任务，不再提交。
  const again = await env.service.confirmBrief(brief.id, brief.version, SESSION);
  assert.equal(again.task.taskId, view.task.taskId);
  assert.equal(env.harness.calls.length, 1);
  const progress = await env.service.resolveTravelIntent(intent('progress', { referenced: true }), SESSION);
  assert.equal(progress.task.state, 'succeeded');
  assert.ok(progress.events.some(event => event.type === 'succeeded'));
});

test('a stale confirmation returns the latest confirm card instead of starting a task', async () => {
  const env = environment();
  const brief = plannedBrief();
  env.store.saveBrief(brief);
  const newer = applyBriefChanges(brief, brief.version, { budgetCny: 3000 }, NOW).brief;
  env.store.saveBrief(newer);
  const view = await env.service.confirmBrief(brief.id, brief.version, SESSION);
  assert.equal(view.action, 'confirm');
  assert.match(view.message, /需求已更新/);
  assert.equal(view.brief.version, newer.version);
  assert.equal(env.harness.calls.length, 0);
});

test('a task that needs input waits, and confirming a new brief version requeues the same task', async () => {
  const sameNameElsewhere = { ...KUANZHAI, key: 'poi:elsewhere', poiId: 'poi:elsewhere', name: SPOT.wuhou.name };
  const map = fakeMap({ async searchPlaces(city, keyword) {
    return keyword === SPOT.wuhou.name ? [WUHOU, sameNameElsewhere] : (MAP_PLACES[city] ?? {})[keyword] ?? [];
  } });
  const env = environment({ map });
  const brief = plannedBrief();
  env.store.saveBrief(brief);
  const waiting = await env.service.confirmBrief(brief.id, brief.version, SESSION);
  assert.equal(waiting.action, 'ask');
  assert.equal(waiting.task.state, 'waiting_input');
  assert.equal(waiting.task.waitingFor[0].field, 'places');
  assert.match(waiting.message, /同名/);
  const changed = applyBriefChanges(brief, brief.version,
    { mustVisit: [{ id: mustId(1), name: SPOT.kuanzhai.name, city: CITY.chengdu }] }, NOW).brief;
  env.store.saveBrief(changed);
  const done = await env.service.confirmBrief(changed.id, changed.version, SESSION);
  assert.equal(done.action, 'draft');
  assert.equal(env.store.data.tasks.length, 1, 'the waiting task is reused');
  assert.equal(done.task.attempt, 2);
  assert.ok(env.store.data.events[done.task.taskId].some(event => event.type === 'requeued'));
});

test('cancelling a running task stops it and its late result is discarded', async () => {
  let release = () => {};
  const gate = new Promise(resolve => { release = resolve; });
  const map = fakeMap({ async searchPlaces(city, keyword) { await gate; return (MAP_PLACES[city] ?? {})[keyword] ?? []; } });
  const env = environment({ map, confirmWaitMs: NO_WAIT_MS });
  const brief = plannedBrief();
  env.store.saveBrief(brief);
  const running = await env.service.confirmBrief(brief.id, brief.version, SESSION);
  assert.equal(running.action, 'progress');
  assert.equal(running.task.state, 'running');
  const cancelled = await env.service.cancelTravelTask(running.task.taskId, SESSION);
  assert.equal(cancelled.action, 'result');
  assert.equal(cancelled.task.state, 'cancelled');
  assert.ok(env.harness.calls.some(call => call.cancel === running.task.taskId));
  release();
  await tick();
  assert.equal(env.store.data.plans.length, 0, 'a cancelled task never saves a draft');
  const settled = await env.service.readTravelTask(running.task.taskId, 0, SESSION);
  assert.equal(settled.task.state, 'cancelled', 'cancelling again returns the existing terminal state');
});

test('a failed attempt can be retried as a new attempt that keeps the history', async () => {
  let offline = true;
  const map = fakeMap({ async searchPlaces(city, keyword) {
    if (offline) throw new Error('未配置高德 Web 服务 Key');
    return (MAP_PLACES[city] ?? {})[keyword] ?? [];
  } });
  const env = environment({ map });
  const brief = plannedBrief();
  env.store.saveBrief(brief);
  const failed = await env.service.confirmBrief(brief.id, brief.version, SESSION);
  assert.equal(failed.action, 'progress');
  assert.equal(failed.task.state, 'failed');
  assert.match(failed.task.error, /高德/);
  assert.equal(failed.card.actions[0].label, '重试');
  offline = false;
  const retried = await env.service.retryTravelTask(failed.task.taskId, SESSION);
  assert.equal(retried.action, 'draft');
  assert.equal(retried.task.attempt, 2);
  const lifecycle = env.store.data.events[failed.task.taskId].filter(event => event.type !== 'phase').map(event => event.type);
  assert.deepEqual(lifecycle, ['queued', 'attempt_started', 'failed', 'queued', 'attempt_started', 'succeeded']);
  assert.deepEqual(env.store.data.events[failed.task.taskId].filter(event => event.type === 'attempt_started').map(event => event.attempt),
    [1, 2]);
});

test('a result that arrives after the brief changed is not saved over the new version', async () => {
  let release = () => {};
  const gate = new Promise(resolve => { release = resolve; });
  const map = fakeMap({ async searchPlaces(city, keyword) { await gate; return (MAP_PLACES[city] ?? {})[keyword] ?? []; } });
  const env = environment({ map, confirmWaitMs: NO_WAIT_MS });
  const brief = plannedBrief();
  env.store.saveBrief(brief);
  const running = await env.service.confirmBrief(brief.id, brief.version, SESSION);
  const newer = applyBriefChanges(brief, brief.version, { budgetCny: 3000 }, NOW).brief;
  env.store.saveBrief(newer);
  release();
  await settled(env, running.task.taskId);
  const view = await env.service.readTravelTask(running.task.taskId, 0, SESSION);
  assert.equal(view.task.state, 'failed');
  assert.match(view.task.error, /需求已更新/);
  assert.equal(env.store.data.plans.length, 0);
});

test('revising a confirmed plan keeps the active version until the revision is published', async () => {
  const env = environment();
  const { view } = await plannedDraft(env);
  const published = await env.service.publishTripPlan(view.plan.id, view.plan.revision, SESSION);
  assert.equal(published.action, 'result');
  const active = published.plan;
  assert.equal(active.status, 'confirmed');
  const keptStep = active.steps.find(step => step.id === visitId('must:' + mustId(1)));
  keptStep.completed = true;
  env.store.savePlan(active);
  const revision = await env.service.resolveTravelIntent(intent('revise', { targetId: active.id, expectedVersion: active.revision,
    changes: { dayWindows: [{ dayIndex: 2, startTime: '10:00', endTime: '20:00' }] } }), SESSION);
  assert.equal(revision.action, 'draft');
  assert.equal(env.store.data.drafts.length, 1);
  assert.equal(env.store.data.plans[0].revision, active.revision, 'the active version is untouched during preview');
  assert.equal(revision.plan.revision, active.revision + 1);
  assert.equal(revision.plan.steps.find(step => step.id === keptStep.id).completed, true, 'untouched steps keep their state');
  const secondDayVisits = revision.plan.steps.filter(step => step.date === TRIP.dateList[1] && step.kind === 'visit');
  assert.ok(secondDayVisits.every(step => step.startsAt.slice(11) >= '10:00'));
  const stale = await env.service.publishTripPlan(active.id, active.revision, SESSION);
  assert.equal(stale.plan.revision, revision.plan.revision, 'a stale revision is refused with the latest state shown');
  const confirmed = await env.service.publishTripPlan(active.id, revision.plan.revision, SESSION);
  assert.equal(confirmed.action, 'result');
  assert.equal(env.store.data.plans[0].revision, revision.plan.revision);
  assert.equal(env.store.data.drafts.length, 0);
});

test('changing to rail collects new times for the same itinerary and creates a revision', async () => {
  const env = environment();
  const { view } = await plannedDraft(env);
  const plan = (await env.service.publishTripPlan(view.plan.id, view.plan.revision, SESSION)).plan;
  const ask = await env.service.resolveTravelIntent(intent('revise', { targetId: plan.id, changes: {
    arrival: null, departure: null, pendingJourneyMode: 'train', transport: 'mixed'
  } }), SESSION);
  assert.equal(ask.action, 'ask');
  const revised = await env.service.resolveTravelIntent(intent('update', { targetId: ask.brief.id, startWhenReady: true,
    changes: { arrival: { clock: '09:00' }, departure: { clock: '20:00' } } }), SESSION);
  assert.equal(revised.action, 'draft', revised.message);
  assert.equal(revised.plan.id, plan.id);
  assert.equal(revised.task.mode, 'revision');
  assert.equal(env.store.data.briefs[0].arrival.mode, 'train');
  assert.equal(env.store.data.plans[0].revision, plan.revision);
  const removed = await env.service.cancelTripPlan(plan.id, revised.plan.revision, true);
  assert.equal(removed.ok, true);
  assert.equal(env.service.readPlan(plan.id), null);
  assert.equal(env.store.data.plans[0].steps.length, 0);
});

test('a title change is saved directly without a planning task', async () => {
  const env = environment();
  const { view } = await plannedDraft(env);
  const renamed = await env.service.resolveTravelIntent(intent('revise', { targetId: view.plan.id,
    changes: { title: '川渝慢慢走' } }), SESSION);
  assert.equal(renamed.plan.title, '川渝慢慢走');
  assert.equal(renamed.plan.revision, view.plan.revision + 1);
  assert.equal(env.harness.calls.length, 1);
});

/** 一条已经进入运行状态的任务记录：按真实状态机由 queued、attempt_started 两个事件归约得到。 */
function runningTask(taskId, brief) {
  const record = createTravelTask(taskId, ACCOUNT, SESSION.sessionId, brief.id, brief.planId, brief.version, 'f', NOW);
  return applyTravelTaskEvents(record, [
    { taskId, seq: 1, type: 'queued', at: NOW, attempt: 1 },
    { taskId, seq: 2, type: 'attempt_started', at: NOW, attempt: 1 }
  ]);
}

test('recovery records a result that was saved before the process stopped, and requeues an interrupted task', async () => {
  const brief = readyBrief();
  const key = travelSubmissionKey(ACCOUNT, brief.id, brief.version);
  const saved = environment();
  saved.store.saveBrief(brief);
  saved.store.saveTask(runningTask('task-saved', brief));
  saved.store.savePlan({ id: brief.planId, title: '已保存的草稿', revision: 1, status: 'draft', stays: [], steps: [], resultKey: key });
  await saved.service.recover();
  assert.equal(saved.store.data.tasks[0].state, 'succeeded', 'the saved result is acknowledged');
  assert.equal(saved.harness.calls.length, 0);
  const interrupted = environment();
  const planned = plannedBrief();
  interrupted.store.saveBrief(planned);
  interrupted.store.saveTask(runningTask('task-interrupted', planned));
  await interrupted.service.recover();
  const resumed = await settled(interrupted, 'task-interrupted');
  assert.equal(resumed.state, 'succeeded', 'the task is resumed from its checkpoint');
  assert.equal(interrupted.store.data.plans.length, 1);
});

test('commands are refused while the account is unavailable', async () => {
  const env = environment({ accountKey: () => { throw new Error('identity required'); } });
  const view = await env.service.resolveTravelIntent(intent('create', { changes: { cities: [{ city: CITY.chengdu }] } }), SESSION);
  assert.equal(view.action, 'error');
  assert.match(view.message, /登录/);
  assert.equal(env.harness.calls.length, 0);
  assert.equal(env.store.data.briefs.length, 0);
});

test('confirmed preferences fill the brief and a same-trip override is explained on the card', async () => {
  const env = environment();
  env.preferences.list = [{ memoryId: 'm-early', key: 'activity_start', value: '08:00', content: '喜欢 08:00 出发' }];
  await env.service.resolveTravelIntent(intent('create', { changes: { cities: [{ city: CITY.chengdu }], startDate: TRIP.start,
    endDate: TRIP.end } }), SESSION);
  let view = await env.service.resolveTravelIntent(intent('open', { referenced: true }), SESSION);
  assert.equal(view.brief.window.startTime, '08:00');
  assert.match(view.card.text, /按你的旅行偏好安排出发时间 08:00/);
  view = await env.service.resolveTravelIntent(intent('update', { changes: { windowStart: '10:00' } }), SESSION);
  assert.equal(view.brief.window.startTime, '10:00');
  assert.match(view.card.text, /平时偏好出发时间 08:00，这次按你的要求安排/);
});

test('remembering, reading and forgetting a travel preference go through the preference port', async () => {
  const env = environment();
  env.preferences.list = [{ memoryId: 'm-pace', key: 'pace', value: 'relaxed', content: '喜欢宽松的节奏' }];
  const remembered = await env.service.rememberPreference({ key: 'pace', value: 'packed', text: '这次想紧凑一些', corrected: true }, SESSION);
  assert.equal(remembered.message, '已更新你的旅行偏好');
  assert.equal(env.preferences.remembered[0].corrected, true);
  const read = await env.service.readPreferences(SESSION);
  assert.deepEqual(read.card.text.split('\n'), ['喜欢宽松的节奏']);
  const forgotten = await env.service.forgetPreference('m-pace', SESSION);
  assert.deepEqual(env.preferences.forgotten, ['m-pace']);
  assert.equal(forgotten.ok, true);
});

test('the home list merges briefs, planning progress and plans, and is empty without an account', async () => {
  const env = environment();
  const brief = plannedBrief();
  env.store.saveBrief(brief);
  let journeys = await env.service.listJourneys();
  assert.deepEqual(journeys.map(item => [item.id, item.state, item.detail]), [[brief.id, 'collecting', '需求已齐全，确认后开始规划']]);
  await env.service.confirmBrief(brief.id, brief.version, SESSION);
  journeys = await env.service.listJourneys();
  assert.equal(journeys[0].state, 'draft');
  assert.equal(journeys[0].planId, journeys[0].planId);
  assert.ok(journeys[0].steps.length > 0, 'the home card carries the full list of steps');
  const anonymous = environment({ accountKey: () => { throw new Error('identity required'); } });
  anonymous.store.saveBrief(plannedBrief());
  assert.deepEqual(await anonymous.service.listJourneys(), []);
});

test('the plan page shows a pending revision, marks steps complete on confirmed plans and renames directly', async () => {
  const env = environment();
  const { view } = await plannedDraft(env);
  assert.equal(env.service.readPlan(view.plan.id).pendingRevision, false);
  const confirmed = await env.service.publishTripPlan(view.plan.id, view.plan.revision, SESSION);
  const visit = confirmed.plan.steps.find(step => step.kind === 'visit');
  const done = env.service.setStepCompleted(confirmed.plan.id, confirmed.plan.revision, visit.id, true);
  assert.equal(done.ok, true);
  assert.equal(done.plan.steps.find(step => step.id === visit.id).completed, true);
  assert.equal(done.plan.revision, confirmed.plan.revision + 1);
  const stale = env.service.setStepCompleted(confirmed.plan.id, confirmed.plan.revision, visit.id, false);
  assert.equal(stale.ok, false, 'a stale revision is refused');
  const revised = await env.service.resolveTravelIntent(intent('revise', { targetId: confirmed.plan.id,
    changes: { dayWindows: [{ dayIndex: 2, startTime: '10:00', endTime: '20:00' }] } }), SESSION);
  const page = env.service.readPlan(confirmed.plan.id);
  assert.equal(page.pendingRevision, true);
  assert.equal(page.plan.revision, revised.plan.revision, 'the page shows the revision draft');
  assert.equal(page.plan.steps.find(step => step.id === visit.id).completed, true, 'untouched steps keep their state');
  const renamed = env.service.renamePlan(confirmed.plan.id, done.plan.revision, '  慢慢走  ');
  assert.equal(renamed.plan.title, '慢慢走');
  assert.equal(env.service.readPlan(confirmed.plan.id).pendingRevision, true, 'renaming does not discard the revision');
  assert.equal(env.service.renamePlan(confirmed.plan.id, renamed.plan.revision, '   ').ok, false);
  assert.equal(env.service.readPlan('missing'), null);
});
test('the plan page view model loads the plan, keeps the reason of a refused change and forwards every action to the port', async () => {
  const calls = []; const opened = [];
  const page = { planId: 'plan-1', title: '川渝', revision: 3, status: 'confirmed', statusLabel: '已生效', dateText: '', cities: [], costText: '',
    notes: [], days: [], pendingRevision: false };
  const step = { id: 'step-1', title: '景点', kind: 'visit', clock: '09:00-10:00', required: true, completed: false, lines: [], canOpenMap: true,
    mapKeyword: '景点', mapCity: '' };
  const port = {
    load: planId => planId === 'plan-1' ? page : null,
    confirm: async () => '攻略已更新，请按最新版本确认',
    setStepCompleted: (...args) => { calls.push(['step', ...args]); return ''; },
    rename: (...args) => { calls.push(['rename', ...args]); return '标题不能为空'; },
    requestAdjustment: planId => { calls.push(['adjust', planId]); }
  };
  const viewModel = new TravelPlanViewModel(port, async (keyword, city) => { opened.push([keyword, city]); });
  await viewModel.load('plan-1');
  assert.equal(viewModel.state().loaded, true);
  assert.equal(viewModel.state().page, page);
  assert.equal(viewModel.state().message, '');
  // 确认被拒绝：保留服务给出的原因，页面内容不变。
  await viewModel.confirm();
  assert.equal(viewModel.state().message, '确认攻略失败：攻略已更新，请按最新版本确认');
  assert.equal(viewModel.state().busy, false);
  assert.equal(viewModel.state().page, page);
  await viewModel.setStepCompleted('step-1', true);
  assert.deepEqual(calls[0], ['step', 'plan-1', 3, 'step-1', true]);
  await viewModel.rename('  新标题  ');
  assert.deepEqual(calls[1], ['rename', 'plan-1', 3, '  新标题  ']);
  assert.equal(viewModel.state().message, '修改标题失败：标题不能为空');
  viewModel.requestAdjustment();
  assert.deepEqual(calls[2], ['adjust', 'plan-1']);
  await viewModel.openMap(step);
  assert.deepEqual(opened, [['景点', '']]);
  await viewModel.load('missing');
  assert.equal(viewModel.state().page, null);
  assert.match(viewModel.state().message, /找不到这份攻略/);
});
