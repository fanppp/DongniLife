// 打开子智能体并代发第一条消息的请求格式（设计 §7：攻略页和首页的操作回到旅游助手继续）。
// 请求是一个字符串，放在应用级状态里由主页面转给子智能体页：
//   智能体编号 # 请求时间 # 消息原文
// 带上请求时间是为了让连续两次相同的请求也能各触发一次；消息里可以出现分隔符，解析时只切前两段。

export interface AgentMessageRequest {
  agentId: string;
  message: string;
}

const SEPARATOR: string = '#';

export function buildAgentMessageRequest(agentId: string, message: string, requestTime: number): string {
  return agentId.trim() + SEPARATOR + String(requestTime) + SEPARATOR + message.trim();
}

export function parseAgentMessageRequest(value: string): AgentMessageRequest | null {
  const agentEnd = value.indexOf(SEPARATOR);
  if (agentEnd <= 0) return null;
  const timeEnd = value.indexOf(SEPARATOR, agentEnd + SEPARATOR.length);
  if (timeEnd < 0) return null;
  const request: AgentMessageRequest = { agentId: value.substring(0, agentEnd).trim(),
    message: value.substring(timeEnd + SEPARATOR.length).trim() };
  if (request.message.length === 0) return null;
  return request;
}
