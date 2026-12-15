import test from 'node:test';
import assert from 'node:assert/strict';
import { announcedHandoffAgent, unhandledMealRecordAgent } from '../entry/src/main/ets/domain/chat/ChatHandoffPolicy.ts';
import { MainChatExecutionAdapter } from '../entry/src/main/ets/adapters/chat/MainChatExecutionAdapter.ets';

// 主助手"口头转交"的补救：模型只在文字里说已转交健康助手、却没有调用 ask_sub_agent 时，
// 由执行适配器按它宣布的目标真实转交，再让模型基于子助手的返回作答。
const agents = [{ id: 'health', displayName: '健康助手' }, { id: 'travel', displayName: '旅游助手' }];
const policy = (content, tools = []) => announcedHandoffAgent(content, tools, agents);
const recordPolicy = (text, tools = []) => unhandledMealRecordAgent(text, tools, agents);

test('an explicit meal record request that was not forwarded goes to the health agent; negations, how-to questions and real handoffs do not', () => {
  assert.equal(recordPolicy('帮我记录这一餐'), 'health');
  assert.equal(recordPolicy('记录用餐：中午吃了一碗牛肉面'), 'health');
  assert.equal(recordPolicy('这一餐记一下'), 'health');
  assert.equal(recordPolicy('不要记录这一餐'), '');
  assert.equal(recordPolicy('记录这一餐要不要确认'), '');
  assert.equal(recordPolicy('记录这一餐是怎么操作的'), '');
  assert.equal(recordPolicy('包子多少热量'), '');
  assert.equal(recordPolicy('帮我记录这一餐', ['ask_sub_agent']), '', 'a real handoff needs no remedy');
  assert.equal(unhandledMealRecordAgent('帮我记录这一餐', [], [{ id: 'travel', displayName: '旅游助手' }]), '',
    'only a registered health agent takes over');
});

test('an answer that only announces a handoff is detected, with the agent it names', () => {
  assert.equal(policy('**餐食记录任务已转交健康助手** ✅ 正在为您记录这餐饮食信息\n\n**等待健康助手返回结果...**'), 'health');
  assert.equal(policy('已为您转交给健康助手处理。'), 'health');
  assert.equal(policy('好的，我现在把这项任务发给旅游助手。'), 'travel');
  assert.equal(policy('正在查询这餐的营养分析结果。\n\n**等待健康助手返回结果...**'), 'health');
});

test('real tool calls, questions, refusals and unnamed agents never trigger a forced handoff', () => {
  assert.equal(policy('已转交健康助手，结果如下…', ['ask_sub_agent']), '');
  assert.equal(policy('需要我把这餐转交给健康助手吗？'), '');
  assert.equal(policy('是否转交给健康助手处理？'), '');
  assert.equal(policy('我无法转交给健康助手，因为服务不可用。'), '');
  assert.equal(policy('这一步不需要转交给子智能体。'), '');
  assert.equal(policy('已转交给子智能体处理。'), '');
  assert.equal(policy('', []), '');
  assert.equal(announcedHandoffAgent('已转交健康助手', [], []), '');
});

function harness(firstResult, toolContent) {
  const runs = [];
  const executed = [];
  const events = [];
  const runner = { async run(options) { runs.push(options); return runs.length === 1 ? firstResult : { content: '这是基于子助手结果的最终回答', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] }; } };
  const registry = {
    listTools: () => [{ name: 'ask_sub_agent' }, { name: 'query_events' }],
    async executeToolCall(call, context) { executed.push({ call, context }); if (state.cancelDuringTool) cancelled = true; return { toolName: call.function.name, toolCallId: call.id, argumentsText: call.function.arguments, content: toolContent, traceLine: '工具：ask_sub_agent', success: true, terminal: false, terminalMessage: '' }; }
  };
  let cancelled = false;
  const state = { cancelDuringTool: false };
  const unsubscribe = () => {};
  const request = { sessionId: 'session-1', operationId: 'operation-1',
    cancellation: { get cancelled() { return cancelled; }, subscribe: () => unsubscribe },
    messages: [{ role: 'system', content: '系统提示' }, { role: 'user', content: '帮我记录这一餐' }],
    requestText: '帮我记录这一餐', imageDataUrls: ['data:image/jpeg;base64,AAAA'], imagePaths: ['/tmp/meal.jpg'],
    onPluginError: () => {}, onEvent: (event) => events.push(event) };
  const adapter = new MainChatExecutionAdapter(runner, {}, () => ({}), () => registry, () => '/tmp', () => agents);
  return { adapter, request, runs, executed, events, state, cancel: () => { cancelled = true; } };
}

test('a verbal handoff is turned into a real ask_sub_agent call and the answer is rebuilt from its result', async () => {
  const toolContent = JSON.stringify({ ok: true, agent_id: 'health', answer: '已记录这一餐', facts: [], meal_saved: true });
  const h = harness({ content: '餐食记录任务已转交健康助手，正在等待健康助手返回结果', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] }, toolContent);
  const result = await h.adapter.run(h.request);
  assert.equal(h.runs.length, 2, 'the model runs again with the real tool result');
  assert.equal(h.executed.length, 1);
  assert.equal(h.executed[0].call.function.name, 'ask_sub_agent');
  assert.deepEqual(JSON.parse(h.executed[0].call.function.arguments), { agent_id: 'health', task: '帮我记录这一餐' });
  assert.deepEqual(h.executed[0].context.imageDataUrls, ['data:image/jpeg;base64,AAAA'], 'the photo travels with the handoff');
  const second = h.runs[1].messages;
  assert.equal(second.length, h.request.messages.length + 2);
  assert.deepEqual(second[second.length - 2].tool_calls.map(call => call.function.name), ['ask_sub_agent']);
  assert.equal(second[second.length - 1].role, 'tool');
  assert.equal(second[second.length - 1].tool_call_id, h.executed[0].call.id);
  assert.equal(second[second.length - 1].content, toolContent);
  assert.deepEqual(h.events.map(event => event.kind), ['message_reset', 'tool_end']);
  assert.equal(result.content, '这是基于子助手结果的最终回答');
  assert.deepEqual(result.toolFacts.map(fact => fact.toolName), ['ask_sub_agent']);
  assert.equal(result.toolCallCount, 1);
});

test('a failed handoff still reaches the model as a tool result instead of being silently dropped', async () => {
  const h = harness({ content: '已转交给健康助手处理。', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] },
    JSON.stringify({ ok: false, error: '该子智能体正在处理其他任务，请稍候。' }));
  await h.adapter.run(h.request);
  assert.equal(h.runs.length, 2);
  assert.ok(h.runs[1].messages[h.runs[1].messages.length - 1].content.indexOf('正在处理其他任务') >= 0);
});

test('answers that already forwarded, asked a question or named no agent run only once', async () => {
  const already = harness({ content: '已转交健康助手，结果如下', finishReason: 'stop', iterations: 2, toolCallCount: 1,
    toolFacts: [{ toolName: 'ask_sub_agent', toolCallId: 'call-1', success: true, content: '{}' }] }, '{}');
  const kept = await already.adapter.run(already.request);
  assert.equal(already.runs.length, 1);
  assert.equal(already.executed.length, 0);
  assert.equal(kept.content, '已转交健康助手，结果如下');
  const question = harness({ content: '需要我把这餐转交给健康助手吗？', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] }, '{}');
  question.request.requestText = '这碗面看起来怎么样';
  await question.adapter.run(question.request);
  assert.equal(question.runs.length, 1);
  assert.equal(question.executed.length, 0);
});

test('cancelling the reply stops the handoff: before it starts the sub-agent, or before the second model run', async () => {
  const before = harness({ content: '已转交健康助手。', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] }, '{}');
  const unsubscribe = () => {};
  before.request.cancellation = { get cancelled() { return true; }, subscribe: unsubscribe };
  await assert.rejects(before.adapter.run(before.request), /已取消本次回复/);
  assert.equal(before.executed.length, 0, 'the sub-agent never starts');
  assert.equal(before.runs.length, 1);
  const during = harness({ content: '已转交健康助手。', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] }, '{}');
  during.state.cancelDuringTool = true;
  await assert.rejects(during.adapter.run(during.request), /已取消本次回复/);
  assert.equal(during.runs.length, 1, 'the second model run is skipped');
  assert.deepEqual(during.events.map(event => event.kind), ['message_reset'], 'the misleading narration is removed before the handoff starts, and no tool result is reported');
});

test('a confirmation card for an explicit record request is replaced by a real handoff that carries the photo', async () => {
  const h = harness({ content: '餐食图片分析完成\n\n```card\n{"label":"记录这餐","message":"确认记录这餐，食物：米饭"}\n```',
    finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] },
    JSON.stringify({ ok: true, agent_id: 'health', answer: '已记录这一餐', facts: [], meal_saved: true }));
  await h.adapter.run(h.request);
  assert.equal(h.executed.length, 1, 'the meal is recorded in the same turn instead of waiting for a card tap');
  assert.deepEqual(JSON.parse(h.executed[0].call.function.arguments), { agent_id: 'health', task: '帮我记录这一餐' });
  assert.deepEqual(h.executed[0].context.imagePaths, ['/tmp/meal.jpg'], 'the photo of the request travels with the handoff');
  assert.deepEqual(h.events.map(event => event.kind), ['message_reset', 'tool_end'], 'the confirmation card is removed from the reply');
  assert.equal(h.runs.length, 2, 'the final answer is rebuilt from the real save result');
});

test('a request that is not a meal record never triggers the record handoff, even when the answer contains a card', async () => {
  const h = harness({ content: '```card\n{"label":"了解更多","message":"再讲讲"}\n```', finishReason: 'stop', iterations: 1, toolCallCount: 0, toolFacts: [] }, '{}');
  h.request.requestText = '不要记录这一餐';
  await h.adapter.run(h.request);
  assert.equal(h.executed.length, 0);
  assert.equal(h.runs.length, 1);
  assert.deepEqual(h.events, []);
});
