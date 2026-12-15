// 主助手"口头转交"的判定（纯函数，无依赖）。
// 主助手有时只在文字里说"已转交健康助手，等待返回"，却没有真正调用 ask_sub_agent 工具，
// 子助手因此从未启动。这里识别这种"已经宣布转交"的回答，返回应当转交的子助手；
// 疑问、否定、假设以及已经调用过转发工具的情况都不算。

export const CHAT_HANDOFF_TOOL_NAME = 'ask_sub_agent';

export interface ChatHandoffAgent {
  id: string;
  displayName: string;
}

const HANDOFF_VERB: RegExp = /(转交给|转交|转发给|发给|提交给|交给|转给)/;
const HANDOFF_WAITING: RegExp = /等待[^。\n]{0,16}(助手|智能体)[^。\n]{0,8}(返回|结果|处理)/;
const NOT_A_HANDOFF: RegExp = /(无法|不能|没能|没有|未|不曾|暂不|不需要|不必|要不要|是否|可以吗|吗\s*\**\s*$)/;
const MEAL_RECORD_REQUEST: RegExp = /记录这餐|记录这一餐|帮我记录|记一下|记下来|记录.{0,6}餐/;
const NOT_A_RECORD_REQUEST: RegExp = /(不要|不用|不需要|无需|不必|别|怎么|如何|为什么|是不是|要不要|有没有)/;
const MEAL_RECORD_AGENT_ID: string = 'health';

/**
 * 返回应当转交的子助手 id；不需要补救时返回空串。
 * @param content 主助手本轮的回答正文
 * @param toolNames 主助手本轮真实调用过的工具名
 * @param agents 可转交的子助手（id 与显示名称）
 */
export function announcedHandoffAgent(content: string, toolNames: string[],
  agents: ChatHandoffAgent[]): string {
  if (content.trim().length === 0 || agents.length === 0) return '';
  for (let i = 0; i < toolNames.length; i++) {
    if (toolNames[i] === CHAT_HANDOFF_TOOL_NAME) return '';
  }
  const sentences = content.split(/[\n。；;！!？?]/);
  for (let i = 0; i < sentences.length; i++) {
    const sentence = sentences[i];
    const verb = HANDOFF_VERB.exec(sentence);
    const waiting = verb === null && HANDOFF_WAITING.test(sentence);
    if (verb === null && !waiting) continue;
    if (NOT_A_HANDOFF.test(sentence)) continue;
    for (let j = 0; j < agents.length; j++) {
      if (agents[j].id.trim().length === 0 || agents[j].displayName.trim().length === 0) continue;
      if (sentence.indexOf(agents[j].displayName) >= 0) return agents[j].id;
    }
  }
  return '';
}

/**
 * 用户明确要求记录用餐、主助手却没有转交（例如只回了一张确认卡片）时，返回应当接手的健康助手 id；
 * 不需要补救时返回空串。否定句和询问做法的句子不算记录请求。
 * @param requestText 用户本轮的原话
 * @param toolNames 主助手本轮真实调用过的工具名
 * @param agents 可转交的子助手（id 与显示名称）
 */
export function unhandledMealRecordAgent(requestText: string, toolNames: string[],
  agents: ChatHandoffAgent[]): string {
  if (!MEAL_RECORD_REQUEST.test(requestText) || NOT_A_RECORD_REQUEST.test(requestText)) return '';
  for (let i = 0; i < toolNames.length; i++) {
    if (toolNames[i] === CHAT_HANDOFF_TOOL_NAME) return '';
  }
  for (let i = 0; i < agents.length; i++) {
    if (agents[i].id === MEAL_RECORD_AGENT_ID) return agents[i].id;
  }
  return '';
}
