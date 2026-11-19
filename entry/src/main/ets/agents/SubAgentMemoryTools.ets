import { ChatTool, ChatToolExecutionContext } from '../utils/ChatToolRegistry';
import { parseJsonCompat, stringifyJsonCompat } from '../utils/JsonCompat';
import { SubAgentMemory, SubAgentMemoryEntry } from './SubAgentMemory';

// 子 Agent 框架内置记忆工具（save_memory / recall_memory）的单一实现。
// Runner（评测路径）与 harness spec 工厂（生产路径）都调本模块，杜绝双实现漂移
// （设计稿 D1/§4.3：记忆隔离在各 agent 自己的 SubAgentMemory 实例，工具逻辑共用）。

export const SAVE_MEMORY_TOOL_NAME = 'save_memory';
export const RECALL_MEMORY_TOOL_NAME = 'recall_memory';

interface SaveMemoryArgs {
  text?: string;
}
interface RecallMemoryArgs {
  limit?: number;
}
interface SchemaStringProp {
  type: string;
  description: string;
}
interface SchemaNumberProp {
  type: string;
  description: number | string;
}
interface MemoryToolParams {
  type: string;
  description: string;
  properties: Record<string, Object>;
  additionalProperties: boolean;
}
interface ToolOkPayload {
  ok: boolean;
}
interface SaveMemoryOkPayload extends ToolOkPayload {
  id: string;
}
interface RecallMemoryOkPayload extends ToolOkPayload {
  entries: SubAgentMemoryEntry[];
}
interface ToolErrorPayload {
  ok: boolean;
  error: string;
}

function saveMemoryParams(): Object {
  let textProp: SchemaStringProp = { type: 'string', description: '要记住的一条事实文本。' };
  let properties: Record<string, Object> = { 'text': textProp as Object };
  let params: MemoryToolParams = {
    type: 'object', description: '保存一条记忆。', properties: properties, additionalProperties: false
  };
  return params as Object;
}

function recallMemoryParams(): Object {
  let limitProp: SchemaNumberProp = { type: 'number', description: '最多返回多少条记忆，省略默认 20。' };
  let properties: Record<string, Object> = { 'limit': limitProp as Object };
  let params: MemoryToolParams = {
    type: 'object', description: '检索已保存的记忆。', properties: properties, additionalProperties: false
  };
  return params as Object;
}

function errorPayload(message: string): string {
  let payload: ToolErrorPayload = { ok: false, error: message };
  return stringifyJsonCompat(payload as Object);
}

export function createMemoryTools(memory: SubAgentMemory): ChatTool[] {
  let saveTool: ChatTool = {
    name: SAVE_MEMORY_TOOL_NAME,
    description: '把一条值得长期记住的事实写入本助手自己的记忆库。只存与本助手领域相关的稳定事实。',
    parameters: saveMemoryParams(),
    strict: false,
    execute: async (argsText: string, _ctx: ChatToolExecutionContext): Promise<string> => {
      try {
        let args = parseJsonCompat<SaveMemoryArgs>(argsText.trim().length === 0 ? '{}' : argsText.trim());
        let text = args.text === undefined ? '' : args.text;
        if (text.trim().length === 0) {
          return errorPayload('text 不能为空');
        }
        let entry = await memory.add(text, 'tool');
        let payload: SaveMemoryOkPayload = { ok: true, id: entry.id };
        return stringifyJsonCompat(payload as Object);
      } catch (e) {
        return errorPayload((e as Error).message);
      }
    }
  };
  let recallTool: ChatTool = {
    name: RECALL_MEMORY_TOOL_NAME,
    description: '检索本助手已保存的记忆条目。返回最近若干条记忆文本。',
    parameters: recallMemoryParams(),
    strict: false,
    execute: async (argsText: string, _ctx: ChatToolExecutionContext): Promise<string> => {
      try {
        let args = parseJsonCompat<RecallMemoryArgs>(argsText.trim().length === 0 ? '{}' : argsText.trim());
        let entries = memory.list();
        let limit = args.limit === undefined ? 20 : args.limit;
        if (limit > 0 && entries.length > limit) {
          entries = entries.slice(entries.length - limit);
        }
        let payload: RecallMemoryOkPayload = { ok: true, entries: entries };
        return stringifyJsonCompat(payload as Object);
      } catch (e) {
        return errorPayload((e as Error).message);
      }
    }
  };
  return [saveTool, recallTool];
}
