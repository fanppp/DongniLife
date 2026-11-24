export const AGENT_ROUTE_REQUEST_KEY: string = 'agentRouteRequest';
export interface AgentRoutePort {
  consumeIfMatches(request: string): boolean;
}
