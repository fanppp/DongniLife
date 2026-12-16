import { parseJsonCompat, stringifyJsonCompat } from '../utils/JsonCompat';
import { ChatTool, ChatToolExecutionContext } from '../utils/ChatToolRegistry';
import { stampChatActionCardAgent } from '../domain/chat/ChatActionCard';
import { AgentTargetRegistry } from '../adapters/agent/AgentTargetRegistry';
import { AgentExecutionTarget, AgentImageAttachments, AgentParentRun, AgentRunResult, AgentTargetDescriptor } from '../adapters/agent/AgentAdapterTypes';
import { AgentToolFact } from '../domain/agent/AgentTypes';
import { mealSavedInFacts, MEAL_PENDING_PREFIX, MEAL_RECEIPT_PREFIX } from './health/HealthMealTools';
import { isInconclusiveFinishReason } from '../agent-core/runtime/AgentRuntimeTypes';

// 主 Agent 编排（设计稿 §4.5）：把 Agent 间转交注册成主 Agent 的一个 ChatTool。
// 主 Agent 在 ReAct 循环里自主决定何时调用——与 query_events 同构。
// 转发=拿到目标 adapter 实例调 prompt()（data URL 直传，零重编码）；目标 Agent 在
// 自己的沙箱/会话/记忆/审计里独立跑一轮，结果作为工具返回值回到主对话。
// §8 纪律：生产转发只走 AgentExecutionTarget 实例。

export const ASK_SUB_AGENT_TOOL_NAME = 'ask_sub_agent';

interface AskAgentArgs {
  agent_id?: string;
  task?: string;
}

interface AskAgentOkPayload {
  ok: boolean;
  agent_id: string;
  answer: string;
  run_id: string;
  /** 子智能体本轮真实发生的工具事实（不经模型转述），主 Agent 回答时以此为准。 */
  facts: AgentToolFact[];
  /** 记录类任务的完成事实：由 mealSavedInFacts（唯一判定）算出，false = 没有真正保存成功。 */
  meal_saved: boolean;
  /** 记录类任务的结论说明：直接写明本轮是否真的保存，主 Agent 必须照此告知用户。 */
  notice?: string;
}

const MEAL_RECORD_TASK_PATTERN: RegExp = /记录这餐|记录这一餐|记录.{0,6}餐|帮我记录|记一下|记下来|确认记录/;
const RECEIPT_LINE_PATTERN: RegExp = /\[系统回执\][^\n]*/g;
const SAVE_MEAL_TOOL_NAME: string = 'save_meal';
const MEAL_SAVED_NOTICE: string = '本轮 save_meal 已真实返回保存成功，可以告知用户这餐已记录，并以 facts 里的记录内容为准。';
const MEAL_NOT_SAVED_NOTICE: string = '本轮没有任何用餐记录被保存。answer 里如果出现"记录成功""已保存""系统回执"等字样，那是子智能体引用的历史内容，不是本次结果。' +
  '必须如实告诉用户这餐没有记下来，并给出可以重试的卡片；不得宣称已记录。';
const MEAL_SAVE_RETRY_INSTRUCTION: string = '上一条回复没有调用任何工具。请现在针对刚才那条记录用餐的请求调用 save_meal（食物按用户描述填写，' +
  '用餐时间遵循工具规则），并严格按工具返回说明结果：ok=true 才表示已保存；need=meal_time 或 ok=false 时按返回的 message 向用户说明需要确认的信息。' +
  '会话历史里的[系统回执]只说明以前某一餐已保存，不能代替本次调用。';
const ISOLATED_RETRY_REQUEST_LABEL: string = '\n\n刚才那条记录用餐的请求：';
const NO_TOOL_TIMEOUT_MS: number = 0;

function isMealRecordTask(task: string): boolean {
  return MEAL_RECORD_TASK_PATTERN.test(task);
}

/** 健康助手上一轮因为缺少用餐时间向用户提问、还没有保存结果时，这一轮的答复要沿着那段对话继续。 */
async function awaitsClarification(target: AgentExecutionTarget): Promise<boolean> {
  try {
    let messages = await target.getSessionStore().loadHistory();
    for (let i = messages.length - 1; i >= 0; i--) {
      if (messages[i].role !== 'assistant') continue;
      if (messages[i].content.startsWith(MEAL_RECEIPT_PREFIX)) return false;
      if (messages[i].content.startsWith(MEAL_PENDING_PREFIX)) return true;
    }
  } catch (_error) {}
  return false;
}

/** 会话里的保存回执是内部记账信息，不进入主对话：它描述的是以前某一餐，容易被当成本次结果。 */
function withoutReceipts(text: string): string {
  return text.replace(RECEIPT_LINE_PATTERN, '').trim();
}

interface AskAgentErrorPayload {
  ok: boolean;
  error: string;
}

interface AskAgentToolParams {
  type: string;
  description: string;
  properties: Record<string, Object>;
  additionalProperties: boolean;
}

interface AskAgentStringProp {
  type: string;
  description: string;
  enum?: string[];
}

function listDescriptors(registry: AgentTargetRegistry): AgentTargetDescriptor[] {
  return registry.list().map((h): AgentTargetDescriptor => h.getDescriptor());
}

export function buildAskAgentToolDescription(registry: AgentTargetRegistry): string {
  let specs = listDescriptors(registry);
  let lines: string[] = [];
  for (let i = 0; i < specs.length; i++) {
    lines.push(specs[i].id + '（' + specs[i].displayName + '：' + specs[i].description + '）');
  }
  return '把与某个专职助手领域相关的任务转交给对应子智能体执行，并返回它的回答。' +
    '可用子智能体：' + lines.join('；') + '。' +
    '仅当用户任务明确落在某个子智能体领域内时才调用；闲聊、日程查询等常规任务不要转交。' +
    'task 参数传用户的原始诉求（可补充必要上下文），不要传你自己的猜测。' +
    '返回值里 ok/answer 之外还有 meal_saved、notice 与 facts（子智能体本轮真实发生的工具事实）：记录餐食类任务以 meal_saved 和 notice 为准，' +
    'false 就如实说没记下来并给重试卡片，不要凭 answer 文本宣称已保存。';
}

/**
 * 主聊天 system prompt 的路由指引块（registry 驱动，新增 Agent 自动生效）。
 * 没有扩展 Agent 注册时返回空串。
 */
export function buildAgentRoutingPromptBlock(registry: AgentTargetRegistry): string {
  let specs = listDescriptors(registry);
  if (specs.length === 0) {
    return '';
  }
  let lines: string[] = [];
  for (let i = 0; i < specs.length; i++) {
    lines.push('- ' + specs[i].displayName + '（id=' + specs[i].id + '）：' + specs[i].description);
  }
  return '# 领域 Agent 路由\nApp 内置了以下可复用领域 Agent，用 ask_sub_agent 工具转交任务：\n' +
    lines.join('\n') + '\n' +
    '路由规则：用户消息（包括图片内容）落在某个子智能体领域时，优先转交给它执行，不要自己直接回答该领域的问题。' +
    '典型场景：用户发食物/餐食照片或说吃了什么 → 转交健康助手记录并分析；用户问"今天/中午/某天吃了什么"、"查看餐食记录"、查询热量或营养汇总、要求"补全/重新计算历史记录的营养" → 同样转交健康助手（餐食记录由它保存和查询，补全也由它的工具执行，不在个人记忆里）；用户讨论旅行计划或行程 → 转交旅游助手。' +
    '用户发食物/餐食照片或描述自己吃了什么时，带上图片直接转交健康助手记录：不需要用户先确认，也不要输出"记录这餐"之类的确认卡片，记录后有出入由用户自己发消息调整。' +
    '转交记录用餐的请求时，task 以"记录用餐："开头，后面写用户的原话（食物、份量，以及用户说出的时间）。' +
    '用户消息带图片时，消息开头有系统读取的照片拍摄时间（[系统读取的照片拍摄时间：…]），分析时以它为准；图片会自动随转交送达，task 里说明用户诉求即可。' +
    '用户点击卡片按钮发来的消息（例如对份量或用餐时间的答复）同样转交给对应子智能体执行，不要自己回答或再向用户确认。' +
    '子智能体已返回记录成功/分析结果后，同一话题的后续追问只转交增量诉求，不要让它重复执行已完成的操作。' +
    '转交后把子智能体的回答整理后呈现给用户；回答中的 ```card 交互卡片代码块必须原样保留。' +
    '完成与否以返回值里的事实字段为准，不以 answer 文本为准：记录餐食类任务看 meal_saved 和 notice——' +
    'false 表示这餐并没有真正保存（哪怕 answer 说"已保存"，或出现"系统回执"字样），要如实告诉用户没有记下来，并保留/给出可重试的卡片，绝不宣称已保存；' +
    'true 才可以告知用户已记录。facts 里是子智能体本轮真实发生的工具调用，需要说明细节时以它为准。' +
    '用餐时间不要由你推断或填写：用户明确说了时间就原样写进 task；没有说时由健康助手的保存工具采用照片的拍摄时间，连拍摄时间也没有时健康助手会询问用户。' +
    '子智能体失败时不要直接报错终止：向用户说明情况，能澄清的用卡片提问，或给出你能提供的替代帮助。';
}

/** 主会话里紧挨着本轮之前的用户照片：点卡片确认的那一轮本身没有图片，需要把发卡片时那张照片一并转交。 */
export type AskAgentRecentImages = (sessionId: string) => string[];

export function createAskAgentTool(registry: AgentTargetRegistry, recentImages?: AskAgentRecentImages): ChatTool {
  let properties: Record<string, Object> = {};
  let agentIdProp: AskAgentStringProp = {
    type: 'string',
    description: '目标子智能体 id。',
    enum: listDescriptors(registry).map((descriptor: AgentTargetDescriptor): string => descriptor.id)
  };
  properties['agent_id'] = agentIdProp as Object;
  let taskProp: AskAgentStringProp = {
    type: 'string',
    description: '要转交给子智能体执行的任务描述（用户原始诉求）。'
  };
  properties['task'] = taskProp as Object;
  let params: AskAgentToolParams = {
    type: 'object',
    description: '转交任务给子智能体。',
    properties: properties,
    additionalProperties: false
  };

  let tool: ChatTool = {
    name: ASK_SUB_AGENT_TOOL_NAME,
    description: buildAskAgentToolDescription(registry),
    parameters: params as Object,
    strict: false,
    // 子智能体的一轮包含模型推理和工具执行，还可能补发一轮；只受本轮对话的总时限约束。
    timeoutMs: NO_TOOL_TIMEOUT_MS,
    execute: async (argsText: string, ctx: ChatToolExecutionContext): Promise<string> => {
      try {
        if (ctx.cancellation !== undefined) ctx.cancellation.throwIfCancelled();
        let args = parseJsonCompat<AskAgentArgs>(argsText.trim().length === 0 ? '{}' : argsText.trim());
        let agentId = args.agent_id === undefined ? '' : args.agent_id.trim();
        let task = args.task === undefined ? '' : args.task.trim();
        let target = registry.get(agentId);
        if (target === null) {
          return askAgentError('未知的子智能体：' + agentId);
        }
        if (task.length === 0) {
          return askAgentError('task 不能为空。');
        }
        if (target.isBusy) {
          return askAgentError('该子智能体正在处理其他任务，请稍候。');
        }
        // 主会话本轮消息若带图片（已编码 data URL），随转发直传，零重编码（§4.4）。
        let dataUrls = ctx.imageDataUrls === undefined ? [] : ctx.imageDataUrls;
        let images: AgentImageAttachments | undefined = undefined;
        if (dataUrls.length > 0) {
          let attachments: AgentImageAttachments = { dataUrls: dataUrls };
          if (ctx.imagePaths !== undefined && ctx.imagePaths.length > 0) attachments.originalPaths = ctx.imagePaths.slice();
          images = attachments;
        } else if (isMealRecordTask(task) && recentImages !== undefined) {
          // 记录用餐的后续消息（例如对份量或用餐时间的答复）这一轮没有新图片：把主会话里上一条用户消息的照片一并转交，
          // 健康助手才能读到拍摄时间并归档；没有照片时什么也不附加。
          let earlier: string[] = recentImages(ctx.sessionId);
          if (earlier.length > 0) images = { uris: earlier.slice() };
        }
        let ownedTarget: AgentExecutionTarget = target;
        let parent: AgentParentRun | undefined = undefined;
        if (ctx.runId !== undefined && ctx.traceId !== undefined && ctx.userId !== undefined) {
          parent = { runId: ctx.runId, traceId: ctx.traceId, userId: ctx.userId };
        }
        let recordTask = isMealRecordTask(task);
        // 全新的记录请求自带全部信息（用户原话和照片），不带会话历史：历史里"记录成功"的旧回答会让模型照着说已记录，却不调用保存工具。
        let selfContained = recordTask && !await awaitsClarification(ownedTarget);
        let run = async (instruction: string, attachments: AgentImageAttachments | undefined,
          withoutHistory: boolean): Promise<AgentRunResult> => {
          let pending = ownedTarget.prompt(instruction, attachments, undefined, parent, { withoutHistory: withoutHistory });
          let unsubscribe: () => void = (): void => {};
          if (ctx.cancellation !== undefined) unsubscribe = ctx.cancellation.onCancel((): void => ownedTarget.abort());
          let outcome: AgentRunResult;
          try { outcome = await pending; } finally { unsubscribe(); }
          if (ctx.cancellation !== undefined) ctx.cancellation.throwIfCancelled();
          return outcome;
        };
        let result: AgentRunResult = await run(task, images, selfContained);
        let toolFacts: AgentToolFact[] = result.toolFacts === undefined ? [] : result.toolFacts;
        if (recordTask && toolFacts.length === 0) {
          // 记录类请求却一次工具都没调用：补一轮明确指令，保证这次请求真的走到保存工具，完成事实仍只按真实工具返回判定。
          // 补发时带上同一份照片；不带历史的那一轮还要把原请求一并写进指令。
          let retry = selfContained ? MEAL_SAVE_RETRY_INSTRUCTION + ISOLATED_RETRY_REQUEST_LABEL + task : MEAL_SAVE_RETRY_INSTRUCTION;
          result = await run(retry, images, selfContained);
          toolFacts = result.toolFacts === undefined ? [] : result.toolFacts;
        }
        // 转发层权威盖章：卡片来源在离开子智能体边界时定死，不靠主 Agent"原样保留"。
        // 同样在转发层定死"完成事实"：toolFacts 原样带出 + meal_saved 由唯一判定算出，
        // 主 Agent 不必（也不该）从 answer 文本里猜"到底保存了没有"——那正是假完成的来源。
        if (result.reachedLimit || isInconclusiveFinishReason(result.finishReason)) {
          return askAgentError('子智能体未能在限定轮数内完成任务，本轮没有产生可用的结果。');
        }
        let mealSaved = mealSavedInFacts(toolFacts);
        let answer = result.content.trim().length > 0 ? withoutReceipts(result.content) : '子智能体本轮没有返回文字内容，请以 facts 为准。';
        let payload: AskAgentOkPayload = {
          ok: true,
          agent_id: agentId,
          answer: stampChatActionCardAgent(answer, agentId),
          run_id: result.runId,
          facts: toolFacts,
          meal_saved: mealSaved
        };
        if (recordTask) payload.notice = mealSaved ? MEAL_SAVED_NOTICE : MEAL_NOT_SAVED_NOTICE;
        return stringifyJsonCompat(payload as Object);
      } catch (e) {
        if (ctx.cancellation !== undefined) ctx.cancellation.throwIfCancelled();
        let err = e as Error;
        return askAgentError(err.message);
      }
    }
  };
  return tool;
}

function askAgentError(message: string): string {
  let payload: AskAgentErrorPayload = { ok: false,
    error: message + '（子智能体本轮未成功。不要直接向用户报错终止：可澄清的用交互卡片提问，或给出替代帮助。）' };
  return stringifyJsonCompat(payload as Object);
}
