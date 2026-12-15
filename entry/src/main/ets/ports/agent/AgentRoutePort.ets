export const AGENT_ROUTE_REQUEST_KEY: string = 'agentRouteRequest';
/** 打开某个子智能体并替用户发出第一条消息的请求，格式见 AgentMessageRequest。 */
export const AGENT_MESSAGE_REQUEST_KEY: string = 'agentMessageRequest';
export interface AgentRoutePort {
  consumeIfMatches(request: string): boolean;
}
