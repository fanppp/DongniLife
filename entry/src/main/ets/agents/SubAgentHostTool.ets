import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { parseJsonCompat, stringifyJsonCompat } from '../utils/JsonCompat';
import { ChatTool, ChatToolExecutionContext } from '../utils/ChatToolRegistry';
import { CloudModelClient, CloudModelConfig } from '../utils/CloudModelClient';
import { SubAgentRegistry } from './SubAgentRegistry';
import { SubAgentRunner } from './SubAgentRunner';
import { ReactLoop, SubAgentLoop } from './SubAgentLoop';
import { SubAgentSpec } from './SubAgentTypes';

// 主→子编排（设计稿 §9 C1 的工具形态）：把「转交给子 Agent」注册成主 Agent 的一个
// ChatTool。主 Agent 在 ReAct 循环里自主决定何时调用——与 query_events 同构。
// 子 Agent 在自己的沙箱/记忆/审计里独立跑一轮，结果作为工具返回值回到主对话。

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

export function buildAskSubAgentToolDescription(registry: SubAgentRegistry): string {
  let specs: SubAgentSpec[] = registry.list();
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
export function buildSubAgentRoutingPromptBlock(registry: SubAgentRegistry): string {
  let specs = registry.list();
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

export function createAskSubAgentTool(registry: SubAgentRegistry, client: CloudModelClient,
  configProvider: () => CloudModelConfig, filesDirProvider: () => string): ChatTool {
  let properties: Record<string, Object> = {};
  let agentIdProp: AskSubAgentStringProp = {
    type: 'string',
    description: '目标子智能体 id。',
    enum: registry.list().map((spec: SubAgentSpec): string => spec.id)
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
    execute: async (argsText: string, _ctx: ChatToolExecutionContext): Promise<string> => {
      try {
        let args = parseJsonCompat<AskSubAgentArgs>(argsText.trim().length === 0 ? '{}' : argsText.trim());
        let agentId = args.agent_id === undefined ? '' : args.agent_id.trim();
        let task = args.task === undefined ? '' : args.task.trim();
        if (registry.get(agentId) === null) {
          return askSubAgentError('未知的子智能体：' + agentId);
        }
        if (task.length === 0) {
          return askSubAgentError('task 不能为空。');
        }
        let filesDir = filesDirProvider();
        if (filesDir.length === 0) {
          return askSubAgentError('存储目录未就绪，无法运行子智能体。');
        }
        let runner = new SubAgentRunner(registry,
          (toolRegistry): SubAgentLoop => new ReactLoop(client, toolRegistry),
          new DataManagerStorage());
        // 主会话本轮消息若带图片（实物照片/饮食照片），透传给子 Agent 做多模态分析。
        let result = await runner.run(agentId, task, configProvider(), filesDir, undefined, _ctx.imageDataUrls);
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
