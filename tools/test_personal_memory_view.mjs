import test from 'node:test';
import assert from 'node:assert/strict';
import { PersonalMemoryViewModel, PERSONAL_MEMORY_FILTER_ALL, PERSONAL_MEMORY_TYPES,
  emptyPersonalMemoryState } from '../entry/src/main/ets/services/settings/PersonalMemoryViewModel.ets';

// 个人记忆页的 ViewModel 契约：分类统计、标签、筛选，以及确认、忽略、不再记住和查看依据。
const memory = (id, type, domain, extra = {}) => ({ memoryId: id, memoryType: type, domain, content: '内容' + id,
  confirmation: 'policy_confirmed', sensitivity: 'ordinary', allowedPurposes: ['store_evidence', 'derive_memory', 'manage_memory'],
  validFrom: '2026-11-26T04:00:00.000Z', validUntil: '', evidenceCount: 2, ...extra });
const pending = (id, coreType, domain) => ({ candidateId: id, memoryType: coreType, domain, content: '候选' + id, evidenceCount: 1 });
const goal = (id, domain, status) => ({ goalId: id, domain, title: '前往成都的旅行', status, startAt: '2026-12-20T00:00:00.000Z',
  targetAt: '2026-12-22T00:00:00.000Z', evidenceCount: 1 });

function fakePort(initial) {
  const calls = { confirm: [], reject: [], forget: [], evidence: [], load: 0 };
  let current = initial;
  return { calls, port: {
    async load() { calls.load += 1; return current; },
    async confirm(id) { calls.confirm.push(id); current = { ...current, pending: current.pending.filter(item => item.candidateId !== id) }; },
    async reject(id) { calls.reject.push(id); current = { ...current, pending: current.pending.filter(item => item.candidateId !== id) }; },
    async forget(id) { calls.forget.push(id); current = { ...current, memories: current.memories.filter(item => item.memoryId !== id) }; },
    async evidence(id) { calls.evidence.push(id); return [{ sourceId: 'source-1', available: true }, { sourceId: 'source-2', available: false }]; }
  } };
}

const ready = memories => ({ available: true, message: '个人记忆服务已就绪', memories, pending: [], goals: [] });

test('memories are counted per type, labelled and sorted so that the same type stays together', async () => {
  const { port } = fakePort(ready([
    memory('m-eat', 'episodic', 'eat', { allowedPurposes: ['store_evidence', 'create_event', 'derive_memory', 'personalize_recommendation',
      'share_with_agent', 'manage_memory'] }),
    memory('m-trip-new', 'goal', 'travel', { confirmation: 'user_confirmed', validFrom: '2026-11-26T05:00:00.000Z' }),
    memory('m-trip-old', 'goal', 'travel', { confirmation: 'user_confirmed', validFrom: '2026-11-25T05:00:00.000Z' }),
    memory('m-meal', 'episodic', 'health', { sensitivity: 'sensitive', validUntil: '2026-12-03T04:00:00.000Z',
      allowedPurposes: ['store_evidence', 'derive_memory', 'manage_memory'] })
  ]));
  const viewModel = new PersonalMemoryViewModel(port);
  await viewModel.load();
  const state = viewModel.state();
  assert.equal(state.loaded, true);
  assert.equal(state.available, true);
  assert.equal(state.busy, false);
  assert.equal(state.total, 4);
  assert.deepEqual(state.items.map(item => item.memoryId), ['m-trip-new', 'm-trip-old', 'm-eat', 'm-meal']);
  assert.deepEqual(state.stats.map(stat => [stat.label, stat.count]),
    [['身份', 0], ['偏好', 0], ['目标', 2], ['状态', 0], ['规律', 0], ['情景', 2]]);
  assert.deepEqual(state.filters.map(option => [option.id, option.count]), [['all', 4], ['goal', 2], ['episodic', 2]]);
  assert.equal(PERSONAL_MEMORY_TYPES.length, 6);
  const meal = state.items[3];
  assert.deepEqual([meal.typeLabel, meal.domainLabel, meal.confirmationLabel, meal.sensitivityLabel, meal.validityLabel, meal.purposeLabel],
    ['情景', '健康', '系统归纳', '敏感', '有效至 2026-12-03', '保存依据、形成记忆、管理']);
  assert.equal(state.items[2].purposeLabel, '全部用途');
  assert.deepEqual([state.items[0].domainLabel, state.items[0].confirmationLabel, state.items[0].validityLabel],
    ['旅游', '你确认的', '长期有效']);
  assert.equal(state.items[2].domainLabel, '饮食');
});

test('pending candidates and goals are shown with readable labels', async () => {
  const { port } = fakePort({ ...ready([]), pending: [pending('p1', 'behavior_pattern', 'health'), pending('p2', 'fact', 'health')],
    goals: [goal('g1', 'travel', 'confirmed'), goal('g2', 'health', 'expired')] });
  const viewModel = new PersonalMemoryViewModel(port);
  await viewModel.load();
  const state = viewModel.state();
  assert.deepEqual(state.pending.map(item => [item.typeLabel, item.domainLabel]), [['规律', '健康'], ['情景', '健康']]);
  assert.deepEqual(state.goals.map(item => [item.statusLabel, item.domainLabel, item.dateLabel]),
    [['已确认', '旅游', '2026-12-20 至 2026-12-22'], ['已过期', '健康', '2026-12-20 至 2026-12-22']]);
});

test('an unavailable service or a failed load is reported without memories and without staying busy', async () => {
  const offline = fakePort({ available: false, message: '个人记忆服务暂不可用：尚未取得已验证的账号身份。', memories: [], pending: [], goals: [] });
  const viewModel = new PersonalMemoryViewModel(offline.port);
  await viewModel.load();
  assert.deepEqual([viewModel.state().available, viewModel.state().message.indexOf('账号身份') >= 0, viewModel.state().busy, viewModel.state().total],
    [false, true, false, 0]);
  const failing = new PersonalMemoryViewModel({ async load() { throw new Error('读取失败'); },
    async confirm() {}, async reject() {}, async forget() {}, async evidence() { return []; } });
  await failing.load();
  assert.deepEqual([failing.state().available, failing.state().message, failing.state().busy], [false, '读取失败', false]);
});

test('the filter narrows the list to one type and back to everything', async () => {
  const { port } = fakePort(ready([memory('a', 'goal', 'travel'), memory('b', 'episodic', 'health'), memory('c', 'preference', 'health')]));
  const viewModel = new PersonalMemoryViewModel(port);
  await viewModel.load();
  viewModel.setFilter('preference');
  assert.deepEqual(viewModel.state().items.map(item => item.memoryId), ['c']);
  viewModel.setFilter('goal');
  assert.deepEqual(viewModel.state().items.map(item => item.memoryId), ['a']);
  viewModel.setFilter(PERSONAL_MEMORY_FILTER_ALL);
  assert.equal(viewModel.state().items.length, 3);
  viewModel.setFilter('identity');
  assert.equal(viewModel.state().items.length, 0);
});

test('confirming, rejecting and forgetting go through the port and then reload the list', async () => {
  const { port, calls } = fakePort({ ...ready([memory('a', 'goal', 'travel'), memory('b', 'episodic', 'health')]),
    pending: [pending('p1', 'fact', 'health')] });
  const viewModel = new PersonalMemoryViewModel(port);
  await viewModel.load();
  await viewModel.confirm('p1');
  assert.deepEqual(calls.confirm, ['p1']);
  assert.equal(viewModel.state().pending.length, 0);
  assert.equal(calls.load, 2);
  await viewModel.reject('p1');
  assert.deepEqual(calls.reject, ['p1']);
  // "不再记住"需要两次点击：第一次只是选中，不调用端口。
  assert.equal(viewModel.armForget('a'), false);
  assert.equal(viewModel.state().armedForgetId, 'a');
  assert.deepEqual(calls.forget, []);
  assert.equal(viewModel.armForget('a'), true);
  await viewModel.forget('a');
  assert.deepEqual(calls.forget, ['a']);
  assert.deepEqual(viewModel.state().items.map(item => item.memoryId), ['b']);
  assert.equal(viewModel.state().armedForgetId, '');
  assert.equal(viewModel.state().busy, false);
});

test('evidence is loaded for one memory at a time and cleared when toggled again', async () => {
  const { port, calls } = fakePort(ready([memory('a', 'goal', 'travel')]));
  const viewModel = new PersonalMemoryViewModel(port);
  await viewModel.load();
  await viewModel.toggleEvidence('a');
  assert.deepEqual(calls.evidence, ['a']);
  assert.deepEqual(viewModel.state().evidence.map(item => item.available), [true, false]);
  await viewModel.toggleEvidence('a');
  assert.deepEqual([viewModel.state().evidenceMemoryId, viewModel.state().evidence.length], ['', 0]);
  viewModel.setFilter('goal');
  assert.deepEqual(emptyPersonalMemoryState().stats.map(stat => stat.count), [0, 0, 0, 0, 0, 0]);
});
