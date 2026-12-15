import assert from 'node:assert/strict';
import test from 'node:test';
import { registerHooks, stripTypeScriptTypes } from 'node:module';
import { readFileSync } from 'node:fs';

const hook = registerHooks({ load(url, context, next) {
  if (url.endsWith('.ets')) return { format: 'module', shortCircuit: true, source: stripTypeScriptTypes(readFileSync(new URL(url), 'utf8'), { mode: 'transform' }) };
  return next(url, context);
} });
const { findFeedbackCard } = await import('../entry/src/main/ets/intelligence/FeedbackCardLookup.ets');
hook.deregister();

const card = (id, key, state = '') => ({ id: id, proposal: { key: key }, state: state });
const CARD_ID = '["user","meal","meal","topic-a"]';
const KEY = 'topic-a';

test('feedback lookup accepts the card id and the proposal key that home cards pass back', () => {
  const cards = [card(CARD_ID, KEY), card('["user","meal","meal","topic-b"]', 'topic-b')];
  assert.equal(findFeedbackCard(cards, CARD_ID).proposal.key, KEY);
  assert.equal(findFeedbackCard(cards, KEY).id, CARD_ID, 'the proposal key resolves to the card the feedback is stored under');
  assert.equal(findFeedbackCard(cards, 'missing'), undefined);
});

test('feedback lookup prefers the card that has no feedback yet when a key has several cards', () => {
  const done = card('card-done', KEY, 'completed');
  const open = card('card-open', KEY);
  assert.equal(findFeedbackCard([done, open], KEY), open);
  assert.equal(findFeedbackCard([done], KEY), done, 'history entries still resolve so undo can find them');
});
