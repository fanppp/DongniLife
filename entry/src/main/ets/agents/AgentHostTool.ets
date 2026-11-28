import { parseJsonCompat, stringifyJsonCompat } from '../utils/JsonCompat';
import { ChatTool, ChatToolExecutionContext } from '../utils/ChatToolRegistry';
import { stampChatActionCardAgent } from '../domain/chat/ChatActionCard';
import { AgentTargetRegistry } from '../adapters/agent/AgentTargetRegistry';
import { AgentExecutionTarget, AgentImageAttachments, AgentParentRun, AgentRunResult, AgentTargetDescriptor } from '../adapters/agent/AgentAdapterTypes';
import { AgentToolFact } from '../domain/agent/AgentTypes';
import { mealSavedInFacts } from './health/HealthMealTools';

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
    '返回值里 ok/answer 之外还有 meal_saved 与 facts（子智能体本轮真实发生的工具事实）：记录餐食类任务以 meal_saved 为准，' +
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
    '用户消息带图片时图片会自动随转交送达，task 里说明用户诉求即可。' +
    '用户点击卡片按钮发来的消息（如"确认记录这餐…"）同样转交给对应子智能体执行，不要自己回答或再向用户确认。' +
    '子智能体已返回记录成功/分析结果后，同一话题的后续追问只转交增量诉求，不要让它重复执行已完成的操作。' +
    '转交后把子智能体的回答整理后呈现给用户；回答中的 ```card 交互卡片代码块必须原样保留。' +
    '完成与否以返回值里的事实字段为准，不以 answer 文本为准：记录餐食类任务看 meal_saved——' +
    'false 表示这餐并没有真正保存（哪怕 answer 说"已保存"），要如实告诉用户没有记下来，并保留/给出可重试的卡片，绝不宣称已保存；' +
    'true 才可以告知用户已记录。facts 里是子智能体本轮真实发生的工具调用，需要说明细节时以它为准。' +
    '子智能体失败时不要直接报错终止：向用户说明情况，能澄清的用卡片提问，或给出你能提供的替代帮助。';
}

export function createAskAgentTool(registry: AgentTargetRegistry): ChatTool {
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
        }
        let ownedTarget: AgentExecutionTarget = target;
        let parent: AgentParentRun | undefined = undefined;
        if (ctx.runId !== undefined && ctx.traceId !== undefined && ctx.userId !== undefined) {
          parent = { runId: ctx.runId, traceId: ctx.traceId, userId: ctx.userId };
        }
        let pending = ownedTarget.prompt(task, images, undefined, parent);
        let unsubscribe: () => void = (): void => {};
        if (ctx.cancellation !== undefined) unsubscribe = ctx.cancellation.onCancel((): void => ownedTarget.abort());
        let result: AgentRunResult;
        try { result = await pending; } finally { unsubscribe(); }
        if (ctx.cancellation !== undefined) ctx.cancellation.throwIfCancelled();
        // 转发层权威盖章：卡片来源在离开子智能体边界时定死，不靠主 Agent"原样保留"。
        // 同样在转发层定死"完成事实"：toolFacts 原样带出 + meal_saved 由唯一判定算出，
        // 主 Agent 不必（也不该）从 answer 文本里猜"到底保存了没有"——那正是假完成的来源。
        let toolFacts: AgentToolFact[] = result.toolFacts === undefined ? [] : result.toolFacts;
        let payload: AskAgentOkPayload = {
          ok: true,
          agent_id: agentId,
          answer: stampChatActionCardAgent(result.content, agentId),
          run_id: result.runId,
          facts: toolFacts,
          meal_saved: mealSavedInFacts(toolFacts)
        };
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
