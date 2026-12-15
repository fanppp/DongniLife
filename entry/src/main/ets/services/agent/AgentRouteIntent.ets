import { AGENT_MESSAGE_REQUEST_KEY, AGENT_ROUTE_REQUEST_KEY } from '../../ports/agent/AgentRoutePort';
import { buildAgentMessageRequest } from '../../domain/agent/AgentMessageRequest';
export { AGENT_MESSAGE_REQUEST_KEY } from '../../ports/agent/AgentRoutePort';
export { AGENT_ROUTE_REQUEST_KEY } from '../../ports/agent/AgentRoutePort';
export { agentRouteTargetForDomain } from '../../domain/agent/AgentRouteTarget';

export function publishAgentRouteIntent(domain: string): void {
  AppStorage.setOrCreate(AGENT_ROUTE_REQUEST_KEY, domain + '#' + String(new Date().getTime()));
}

/** 请求主页面打开某个子智能体，并把一条消息作为用户的第一句发给它。 */
export function publishAgentMessageIntent(agentId: string, message: string): void {
  AppStorage.setOrCreate(AGENT_MESSAGE_REQUEST_KEY, buildAgentMessageRequest(agentId, message, new Date().getTime()));
}

export function consumeAgentRouteIntent(): string {
  let value = AppStorage.get<string>(AGENT_ROUTE_REQUEST_KEY);
  AppStorage.setOrCreate(AGENT_ROUTE_REQUEST_KEY, '');
  return value === undefined ? '' : value;
}
