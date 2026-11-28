import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';

// 回复内嵌交互卡片：assistant 正文里可带 ```card 代码块，UI 渲染成信息+按钮，
// 点击按钮把 action.message 作为用户消息发回模型，形成"呈现→交互→回传"闭环。

export interface ChatCardAction {
  label: string;
  message: string;
  /** 输入型动作：渲染输入框，用户填写的内容替换 message 里的 {input} 后回传。 */
  input?: boolean;
  placeholder?: string;
}

export interface ChatActionCard {
  title: string;
  text: string;
  actions: ChatCardAction[];
  /**
   * 卡片来源子智能体 id。由转发层（ask_sub_agent）在子智能体结果回主 Agent 前写入，
   * 不信任模型自填。点击此类卡片直接送达该智能体，不再让主 Agent 用 LLM 猜路由。
   */
  agentId?: string;
}

export interface ChatActionCardParseResult {
  text: string;
  cards: ChatActionCard[];
}

interface ChatCardActionProbe { label?: string; message?: string; input?: boolean; placeholder?: string; }
interface ChatCardProbe { title?: string; text?: string; actions?: ChatCardActionProbe[]; agent_id?: string; }

const CARD_BLOCK_PATTERN = /```card[ \t]*\r?\n([\s\S]*?)```/g;
export const CHAT_CARD_MAX_ACTIONS: number = 4;
// 卡片块里的来源字段名（转发层写入，解析时读出）。
const CARD_AGENT_FIELD: string = 'agent_id';

export const CHAT_ACTION_CARD_PROTOCOL_PROMPT: string =
  '# 交互卡片协议\n' +
  '当你需要用户确认、选择或补充信息时，不要只用纯文本提问，而是在回复末尾附加一个卡片代码块，格式：\n' +
  '```card\n{"title":"简短标题","text":"补充说明（可省略）","actions":[{"label":"按钮文字","message":"点击后以用户身份发给你的完整指令"}]}\n```\n' +
  '规则：actions 最多 ' + String(CHAT_CARD_MAX_ACTIONS) + ' 个；label 是用户看到的按钮文字（不超过8个字）；' +
  'message 必须是一句完整、可直接执行的用户指令（例如"确认记录这餐早餐"或"份量按一碗米饭算，请记录"）。' +
  '需要用户主动输入时（份量/时间/备注等自由信息），用输入型动作：{"label":"自己填写","input":true,"placeholder":"输入提示","message":"…{input}…"}，' +
  '用户填写的内容会替换 message 中的 {input} 占位符后发给你。' +
  '卡片之外仍要有正常的文字说明。不需要用户操作时不要输出卡片。' +
  '子智能体的回答里如果带有 ```card 块，转述时必须原样保留该代码块，不得改写或删除。';

function parseCardBlock(raw: string): ChatActionCard | null {
  let probe: ChatCardProbe;
  try { probe = parseJsonCompat<ChatCardProbe>(raw.trim()); } catch (_) { return null; }
  if (probe === null || typeof probe !== 'object' || !Array.isArray(probe.actions)) return null;
  let actions: ChatCardAction[] = [];
  for (let i = 0; i < probe.actions.length && actions.length < CHAT_CARD_MAX_ACTIONS; i++) {
    let item = probe.actions[i];
    if (item === null || typeof item !== 'object') continue;
    let label = typeof item.label === 'string' ? item.label.trim() : '';
    let message = typeof item.message === 'string' ? item.message.trim() : '';
    if (label.length === 0 || message.length === 0) continue;
    let action: ChatCardAction = { label: label, message: message };
    // 输入型动作必须带 {input} 占位符，否则用户输入无处安放 → 按普通按钮降级。
    if (item.input === true && message.indexOf('{input}') >= 0) {
      action.input = true;
      action.placeholder = typeof item.placeholder === 'string' ? item.placeholder.trim() : '';
    } else if (message.indexOf('{input}') >= 0) {
      // 降级为普通按钮时，message 里的 {input} 是模板语法不是用户意图，必须剔除：
      // 否则点按钮会把"食物：{input}"原样发给子智能体（真机账本实锤）。
      action.message = message.split('{input}').join('').trim();
    }
    actions.push(action);
  }
  if (actions.length === 0) return null;
  let card: ChatActionCard = {
    title: typeof probe.title === 'string' ? probe.title.trim() : '',
    text: typeof probe.text === 'string' ? probe.text.trim() : '',
    actions: actions
  };
  if (typeof probe.agent_id === 'string' && probe.agent_id.trim().length > 0) card.agentId = probe.agent_id.trim();
  return card;
}

/**
 * 转发层权威盖章：给一段子智能体回答里的每个 ```card 块写入 agent_id。
 * 主 Agent 转述卡片时可能改写/漏字段，所以来源在结果离开 Agent 边界时就定死，
 * 不依赖"请原样保留"的 prompt，也不信任模型自填的值（一律覆盖）。
 */
export function stampChatActionCardAgent(content: string, agentId: string): string {
  return content.replace(CARD_BLOCK_PATTERN, (match: string, raw: string): string => {
    let probe: ChatCardProbe;
    try { probe = parseJsonCompat<ChatCardProbe>(raw.trim()); } catch (_) { return match; }
    if (probe === null || typeof probe !== 'object' || !Array.isArray(probe.actions)) return match;
    probe.agent_id = agentId;
    return '```card\n' + stringifyJsonCompat(probe as Object) + '\n```';
  });
}

/**
 * 手打文本的确定性兜底：取最近一条 assistant 正文里最后一个带来源的卡片所属智能体。
 * 卡片本就在会话历史里，不需要额外持久化；没有来源卡片返回 ''（走原 LLM 路由）。
 */
export function latestChatActionCardAgent(content: string): string {
  let latest = '';
  let found: RegExpExecArray | null;
  const pattern = new RegExp(CARD_BLOCK_PATTERN.source, 'g');
  while ((found = pattern.exec(content)) !== null) {
    let probe: ChatCardProbe;
    try { probe = parseJsonCompat<ChatCardProbe>(found[1].trim()); } catch (_) { continue; }
    if (probe !== null && typeof probe === 'object' && Array.isArray(probe.actions) &&
      typeof probe.agent_id === 'string' && probe.agent_id.trim().length > 0) latest = probe.agent_id.trim();
  }
  return latest;
}

/** 从 assistant 正文中拆出卡片；解析失败的块按原文留在正文里。 */
export function parseChatActionCards(content: string): ChatActionCardParseResult {
  let cards: ChatActionCard[] = [];
  let text = content.replace(CARD_BLOCK_PATTERN, (match: string, raw: string): string => {
    let card = parseCardBlock(raw);
    if (card === null) return match;
    cards.push(card);
    return '';
  });
  let result: ChatActionCardParseResult = { text: text.trim(), cards: cards };
  return result;
}

/** 渲染正文时去掉卡片块（流式输出中仍显示原文）。 */
export function stripChatActionCardBlocks(content: string): string {
  return parseChatActionCards(content).text;
}

/** 由代码生成一个卡片块（用于错误重试等固定场景）。 */
export function buildChatActionCardBlock(title: string, actions: ChatCardAction[]): string {
  let probe: ChatCardProbe = { title: title, actions: actions };
  return '```card\n' + stringifyJsonCompat(probe as Object) + '\n```';
}