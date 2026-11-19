import { parseJsonCompat, stringifyJsonCompat } from '../utils/JsonCompat';
import { ChatTool, ChatToolExecutionContext } from '../utils/ChatToolRegistry';
import { AgentHarnessRegistry } from '../harness/AgentHarnessRegistry';
import { AgentImageAttachments, AgentSpec } from '../harness/AgentHarnessTypes';

// 主→子编排（设计稿 §4.5）：把「转交给子 Agent」注册成主 Agent 的一个 ChatTool。
// 主 Agent 在 ReAct 循环里自主决定何时调用——与 query_events 同构。
// 转发=拿到目标 harness 实例调 prompt()（data URL 直传，零重编码）；子 Agent 在
// 自己的沙箱/会话/记忆/审计里独立跑一轮，结果作为工具返回值回到主对话。
// §8 纪律：本文件不 import SubAgentRunner，生产转发只走 harness 实例。

export const ASK_SUB_AGENT_TOOL_NAME = 'ask_sub_agent';

interface AskSubAgentArgs {
  agent_id?: string;
  task?: string;
}

interface AskSubAgentOkPayload {
  ok: boolean;
  agent_id: string;
  answer: string;
  run_id: string;
}

interface AskSubAgentErrorPayload {
  ok: boolean;
  error: string;
}

interface AskSubAgentToolParams {
  type: string;
  description: string;
  properties: Record<string, Object>;
  additionalProperties: boolean;
}

interface AskSubAgentStringProp {
  type: string;
  description: string;
  enum?: string[];
}

function listSpecs(registry: AgentHarnessRegistry): AgentSpec[] {
  return registry.list().map((h): AgentSpec => h.getSpec());
}

export function buildAskSubAgentToolDescription(registry: AgentHarnessRegistry): string {
  let specs = listSpecs(registry);
  let lines: string[] = [];
  for (let i = 0; i < specs.length; i++) {
    lines.push(specs[i].id + '（' + specs[i].displayName + '：' + specs[i].description + '）');
  }
  return '把与某个专职助手领域相关的任务转交给对应子智能体执行，并返回它的回答。' +
    '可用子智能体：' + lines.join('；') + '。' +
    '仅当用户任务明确落在某个子智能体领域内时才调用；闲聊、日程查询等常规任务不要转交。' +
    'task 参数传用户的原始诉求（可补充必要上下文），不要传你自己的猜测。';
}

/**
 * 主聊天 system prompt 的路由指引块（registry 驱动，新增子 Agent 自动生效）。
 * 没有子 Agent 注册时返回空串。
 */
export function buildSubAgentRoutingPromptBlock(registry: AgentHarnessRegistry): string {
  let specs = listSpecs(registry);
  if (specs.length === 0) {
    return '';
  }
  let lines: string[] = [];
  for (let i = 0; i < specs.length; i++) {
    lines.push('- ' + specs[i].displayName + '（id=' + specs[i].id + '）：' + specs[i].description);
  }
  return '# 子智能体路由\nApp 内置了以下专职子智能体，用 ask_sub_agent 工具转交任务：\n' +
    lines.join('\n') + '\n' +
    '路由规则：用户消息（包括图片内容）落在某个子智能体领域时，优先转交给它执行，不要自己直接回答该领域的问题。' +
    '典型场景：用户发食物/餐食照片或说吃了什么 → 转交健康助手记录并分析；用户讨论旅行计划或行程 → 转交旅游助手。' +
    '用户消息带图片时图片会自动随转交送达，task 里说明用户诉求即可。' +
    '转交后把子智能体的回答整理后呈现给用户；子智能体失败时如实告知并给出你能提供的帮助。';
}

export function createAskSubAgentTool(registry: AgentHarnessRegistry): ChatTool {
  let properties: Record<string, Object> = {};
  let agentIdProp: AskSubAgentStringProp = {
    type: 'string',
    description: '目标子智能体 id。',
    enum: listSpecs(registry).map((spec: AgentSpec): string => spec.id)
  };
  properties['agent_id'] = agentIdProp as Object;
  let taskProp: AskSubAgentStringProp = {
    type: 'string',
    description: '要转交给子智能体执行的任务描述（用户原始诉求）。'
  };
  properties['task'] = taskProp as Object;
  let params: AskSubAgentToolParams = {
    type: 'object',
    description: '转交任务给子智能体。',
    properties: properties,
    additionalProperties: false
  };

  let tool: ChatTool = {
    name: ASK_SUB_AGENT_TOOL_NAME,
    description: buildAskSubAgentToolDescription(registry),
    parameters: params as Object,
    strict: false,
    execute: async (argsText: string, ctx: ChatToolExecutionContext): Promise<string> => {
      try {
        let args = parseJsonCompat<AskSubAgentArgs>(argsText.trim().length === 0 ? '{}' : argsText.trim());
        let agentId = args.agent_id === undefined ? '' : args.agent_id.trim();
        let task = args.task === undefined ? '' : args.task.trim();
        let target = registry.get(agentId);
        if (target === null) {
          return askSubAgentError('未知的子智能体：' + agentId);
        }
        if (task.length === 0) {
          return askSubAgentError('task 不能为空。');
        }
        if (target.isBusy) {
          return askSubAgentError('该子智能体正在处理其他任务，请稍候。');
        }
        // 主会话本轮消息若带图片（已编码 data URL），随转发直传，零重编码（§4.4）。
        let dataUrls = ctx.imageDataUrls === undefined ? [] : ctx.imageDataUrls;
        let images: AgentImageAttachments | undefined = undefined;
        if (dataUrls.length > 0) {
          let attachments: AgentImageAttachments = { dataUrls: dataUrls };
          images = attachments;
        }
        let result = await target.prompt(task, images);
        let payload: AskSubAgentOkPayload = {
          ok: true,
          agent_id: agentId,
          answer: result.content,
          run_id: result.runId
        };
        return stringifyJsonCompat(payload as Object);
      } catch (e) {
        let err = e as Error;
        return askSubAgentError(err.message);
      }
    }
  };
  return tool;
}

function askSubAgentError(message: string): string {
  let payload: AskSubAgentErrorPayload = { ok: false, error: message };
  return stringifyJsonCompat(payload as Object);
}
