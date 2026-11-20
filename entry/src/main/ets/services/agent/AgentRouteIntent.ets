export const AGENT_ROUTE_REQUEST_KEY: string = 'agentRouteRequest';

export function agentRouteTargetForDomain(domain: string): string {
  let raw = domain.trim().toLowerCase();
  let marker = raw.indexOf('#');
  let value = marker >= 0 ? raw.substring(0, marker) : raw;
  if (value.indexOf('travel') >= 0 || value.indexOf('行程') >= 0) return 'travel';
  if (value.indexOf('health') >= 0 || value.indexOf('饮食') >= 0) return 'health';
  return value;
}

export function publishAgentRouteIntent(domain: string): void {
  AppStorage.setOrCreate(AGENT_ROUTE_REQUEST_KEY, domain + '#' + String(new Date().getTime()));
}

export function consumeAgentRouteIntent(): string {
  let value = AppStorage.get<string>(AGENT_ROUTE_REQUEST_KEY);
  AppStorage.setOrCreate(AGENT_ROUTE_REQUEST_KEY, '');
  return value === undefined ? '' : value;
}
