import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';
import test from 'node:test';

const hook = registerHooks({
  resolve(specifier, context, nextResolve) {
    if (context.parentURL?.endsWith('.ts') && specifier.startsWith('.') && !specifier.endsWith('.ts')) {
      return nextResolve(specifier + '.ts', context);
    }
    return nextResolve(specifier, context);
  }
});
const { MealRecordStore } = await import('../entry/src/main/ets/services/health/MealRecordStore.ts');
const { localMealDate, summarizeMeals, mealAdvice } = await import('../entry/src/main/ets/domain/health/MealModels.ts');
hook.deregister();

process.env.TZ = 'Asia/Shanghai';

const savedAt = '2026-11-27T09:00:00.000Z';
const draft = (sourceKey, changes = {}) => ({
  category: 'dinner',
  eatenAt: '2026-11-26T17:00:00Z',
  foods: [{ name: '米饭', portion: '一碗', calories: 150, nutritionSource: 'estimate' }],
  attachments: [],
  source: 'chat',
  sourceKey,
  ...changes
});
const yes = async () => true;
const unexpected = async () => assert.fail('Unexpected duplicate prompt');

function setup() {
  let doc = { records: [], deletedSourceKeys: [] };
  let id = 0;
  let clock = savedAt;
  const persistence = { load: () => doc, save: (value) => { doc = value; } };
  const store = new MealRecordStore(persistence, () => new Date(clock), () => `id${++id}`);
  return { store, persistence, setClock: (value) => { clock = value; } };
}

test('validation preserves explicit zero and rejects nonfinite or negative values and invalid dates', async () => {
  const { store } = setup();
  for (const calories of [-1, NaN, Infinity, '0', null]) {
    await assert.rejects(store.save(draft('v', {
      foods: [{ name: '水', portion: '', calories, nutritionSource: 'user' }]
    }), unexpected));
  }
  await assert.rejects(store.save(draft('bad-date', { eatenAt: '2026-02-30T12:00:00Z' }), unexpected));
  await assert.rejects(store.save(draft('bad-category', { category: 'brunch' }), unexpected));
  await assert.rejects(store.save(draft('bad-name', {
    foods: [{ name: ' '.repeat(500), portion: '', nutritionSource: 'unknown' }]
  }), unexpected));
  assert.deepEqual(store.list(), []);
  const zero = await store.save(draft('v', {
    foods: [{ name: '水', portion: '', calories: 0, nutritionSource: 'user' }]
  }), unexpected);
  assert.equal(zero.foods[0].calories, 0);
});

test('sums known nutrition on the local eaten day and counts missing fields independently', async () => {
  const { store } = setup();
  await store.save(draft('a', { foods: [
    ...draft('a').foods,
    { name: '豆腐', portion: '', protein: 10, nutritionSource: 'user' }
  ] }), unexpected);
  await store.save(draft('b', { eatenAt: '2026-11-26T14:00:00Z' }), unexpected);
  assert.equal(localMealDate('2026-11-26T17:00:00Z'), '2026-11-27');
  const summary = summarizeMeals(store.list(), '2026-11-27');
  assert.deepEqual(summary, {
    date: '2026-11-27', mealCount: 1, calories: 150, protein: 10, fat: 0, carbs: 0,
    missingCalories: 1, missingProtein: 1, missingFat: 2, missingCarbs: 2, estimated: true
  });
  assert.match(mealAdvice(summary), /份量/);
});

test('edits preserve identity, source and creation time, and returns independent copies', async () => {
  const { store, setClock, persistence } = setup();
  const original = await store.save(draft('a'), unexpected);
  setClock('2026-11-29T08:00:00Z');
  const edited = await store.save(draft('', { category: 'snack', source: 'edit' }), unexpected, original.id);
  assert.equal(edited.createdAt, savedAt);
  assert.equal(edited.updatedAt, '2026-11-29T08:00:00.000Z');
  assert.equal(edited.source, 'chat');
  assert.equal(edited.sourceKey, 'a');
  edited.foods[0].name = 'changed';
  assert.equal(store.get(original.id).foods[0].name, '米饭');
  assert.equal(await store.remove(original.id), true);
  const restarted = new MealRecordStore(persistence, () => new Date(savedAt), () => 'other');
  assert.equal(restarted.get(original.id), null);
  assert.equal(await restarted.save(draft('a'), unexpected), null);
});

test('same-day food overlap and identical image hashes prompt, cancel preserves existing records', async () => {
  const { store } = setup();
  const attachment = { path: '/a', hash: 'hash' };
  const first = await store.save(draft('a', { attachments: [attachment] }), unexpected);
  assert.equal((await store.save(draft('a'), unexpected)).id, first.id);
  const cancelled = await store.save(draft('b'), async (matches) => {
    assert.deepEqual(matches.map(({ record }) => record.id), [first.id]);
    assert.match(matches[0].reason, /食物/);
    return false;
  });
  assert.equal(cancelled, null);
  const yesterday = '2026-11-26T15:30:00Z';
  await store.save(draft('c', { eatenAt: yesterday }), unexpected);
  await store.save(draft('d', {
    eatenAt: yesterday, category: 'lunch', attachments: [{ ...attachment, path: '/b' }]
  }), async (matches) => {
    assert.deepEqual(matches.map(({ record }) => record.id), [first.id]);
    assert.match(matches[0].reason, /图片/);
    return true;
  });
  assert.equal(store.list().length, 3);
});

test('a new candidate during confirmation requires fresh approval and confirmation does not hold writes', async () => {
  const { store } = setup();
  await store.save(draft('a'), yes);
  const snapshots = [];
  const current = await store.save(draft('b'), async (matches) => {
    snapshots.push(matches.length);
    if (snapshots.length === 1) {
      await store.save(draft('c'), yes);
      return true;
    }
    return false;
  });
  assert.equal(current, null);
  assert.deepEqual(snapshots, [1, 2]);
  assert.equal(store.list().length, 2);
});

test('a failed persistence leaves the previous document intact and does not poison the write queue', async () => {
  const { store, persistence } = setup();
  const original = await store.save(draft('a'), unexpected);
  const save = persistence.save;
  persistence.save = async () => { throw new Error('write failed'); };
  await assert.rejects(store.remove(original.id), /write failed/);
  assert.deepEqual(store.get(original.id), original);
  persistence.save = save;
  assert.equal(await store.remove(original.id), true);
});

test('approval of an edit cannot overwrite an intervening edit to the target', async () => {
  const { store } = setup();
  const original = await store.save(draft('a', { category: 'lunch' }), unexpected);
  const duplicate = await store.save(draft('b'), unexpected);
  await assert.rejects(store.save(draft('a'), async (matches) => {
    assert.deepEqual(matches.map(({ record }) => record.id), [duplicate.id]);
    await store.save(draft('a', { category: 'snack' }), unexpected, original.id);
    return true;
  }, original.id), /已变化/);
  assert.equal(store.get(original.id).category, 'snack');
});

test('parallel retries with one source key share a committed record', async () => {
  const { store } = setup();
  const input = draft('same');
  const records = await Promise.all([
    store.save(input, unexpected),
    store.save(input, unexpected),
    store.save(input, unexpected)
  ]);
  assert.deepEqual(records, [records[0], records[0], records[0]]);
  assert.equal(store.list().length, 1);
});

test('a duplicate confirmation cannot commit after account access changes', async () => {
  const { persistence } = setup();
  let signedIn = true;
  let nextId = 0;
  const store = new MealRecordStore(persistence, () => new Date(savedAt), () => String(++nextId), () => {
    if (!signedIn) throw new Error('stale account');
  });
  await store.save(draft('a'), unexpected);
  await assert.rejects(store.save(draft('b'), async () => {
    signedIn = false;
    return true;
  }), /stale account/);
  assert.equal(persistence.load().records.length, 1);
});

test('a cancelled task cannot commit after waiting for an earlier write', async () => {
  const { store, persistence } = setup();
  const save = persistence.save;
  let release;
  const wait = new Promise((resolve) => { release = resolve; });
  persistence.save = async (value) => {
    await wait;
    save(value);
  };
  const first = store.save(draft('a'), unexpected);
  let cancelled = false;
  const second = store.save(draft('b', { category: 'lunch' }), unexpected, undefined, () => {
    if (cancelled) throw new Error('cancelled');
  });
  cancelled = true;
  release();
  await first;
  await assert.rejects(second, /cancelled/);
  assert.equal(store.list().length, 1);
});

test('migration uses stable legacy keys, keeps original timestamps and skips deleted entries', async () => {
  const { store, persistence } = setup();
  const entry = {
    id: 'memo-1',
    draft: draft('', { foods: [{ name: '粥', portion: '', nutritionSource: 'unknown' }], notes: '原文' }),
    createdAt: '2026-11-26T18:00:00Z'
  };
  assert.equal(await store.migrate([entry, entry]), 1);
  assert.equal(await store.migrate([entry]), 0);
  const record = store.list()[0];
  assert.equal(record.createdAt, '2026-11-26T18:00:00.000Z');
  assert.equal(record.notes, '原文');
  assert.equal(record.foods[0].calories, undefined);
  await store.remove(record.id);
  const restarted = new MealRecordStore(persistence, () => new Date(savedAt), () => 'newId');
  assert.equal(await restarted.migrate([entry]), 0);
  assert.deepEqual(restarted.list(), []);
});

test('an empty migration seals the legacy snapshot across restarts and later meal writes', async () => {
  const { store, persistence } = setup();
  await store.migrate([]);
  await store.save(draft('new'), unexpected);
  const restarted = new MealRecordStore(persistence, () => new Date(savedAt), () => 'next');
  assert.equal(persistence.load().legacyMigrationComplete, true);
  assert.equal(await restarted.migrate([{ id: 'later', draft: draft('') }]), 0);
  assert.equal(restarted.list().length, 1);
});

test('a failed migration commit can be retried', async () => {
  const { store, persistence } = setup();
  const save = persistence.save;
  persistence.save = () => { throw new Error('write failed'); };
  const entries = [{ id: 'legacy', draft: draft('') }];
  await assert.rejects(store.migrate(entries), /write failed/);
  assert.equal(persistence.load().legacyMigrationComplete, undefined);
  persistence.save = save;
  assert.equal(await store.migrate(entries), 1);
});

test('persistence can enforce cancellation at the end of an asynchronous write', async () => {
  const { store, persistence } = setup();
  const save = persistence.save;
  let cancelled = false;
  persistence.save = async (value, assertOperation) => {
    await Promise.resolve();
    cancelled = true;
    assertOperation?.();
    save(value);
  };
  await assert.rejects(store.save(draft('pending'), unexpected, undefined, () => {
    if (cancelled) throw new Error('cancelled at commit');
  }), /cancelled at commit/);
  assert.deepEqual(store.list(), []);
});

test('complete nutrition produces advice about the recorded macro energy shares', async () => {
  const { store } = setup();
  const adviceFor = async (name, protein, fat, carbs) => {
    const record = await store.save(draft(name, {
      foods: [{ name, portion: '', calories: 100, protein, fat, carbs, nutritionSource: 'user' }]
    }), unexpected);
    return mealAdvice(summarizeMeals([record], '2026-11-27'));
  };
  assert.match(await adviceFor('低蛋白', 1, 3, 20), /已记录食物中.*鸡蛋.*豆腐/);
  assert.match(await adviceFor('高脂肪', 20, 30, 10), /已记录食物中.*少选油炸/);
  assert.match(await adviceFor('高碳水', 20, 5, 100), /已记录食物中.*主食.*蛋白质/);
  assert.doesNotMatch(await adviceFor('零供能', 0, 0, 0), /偏高|偏低/);
});

test('cancellation at asynchronous deletion publish preserves the record', async () => {
  const { store, persistence } = setup();
  const record = await store.save(draft('a'), unexpected);
  const save = persistence.save;
  let cancelled = false;
  persistence.save = async (value, guard) => {
    await Promise.resolve();
    cancelled = true;
    guard?.();
    save(value);
  };
  await assert.rejects(store.remove(record.id, () => {
    if (cancelled) throw new Error('delete cancelled');
  }), /delete cancelled/);
  assert.deepEqual(store.get(record.id), record);
});
