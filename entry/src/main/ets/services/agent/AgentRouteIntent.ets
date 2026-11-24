import { AGENT_ROUTE_REQUEST_KEY } from '../../ports/agent/AgentRoutePort';
export { AGENT_ROUTE_REQUEST_KEY } from '../../ports/agent/AgentRoutePort';
export { agentRouteTargetForDomain } from '../../domain/agent/AgentRouteTarget';

export function publishAgentRouteIntent(domain: string): void {
  AppStorage.setOrCreate(AGENT_ROUTE_REQUEST_KEY, domain + '#' + String(new Date().getTime()));
}

export function consumeAgentRouteIntent(): string {
  let value = AppStorage.get<string>(AGENT_ROUTE_REQUEST_KEY);
  AppStorage.setOrCreate(AGENT_ROUTE_REQUEST_KEY, '');
  return value === undefined ? '' : value;
}
