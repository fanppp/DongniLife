import { AGENT_ROUTE_REQUEST_KEY, AgentRoutePort } from '../../ports/agent/AgentRoutePort';

export class AgentRouteAdapter implements AgentRoutePort {
  consumeIfMatches(request: string): boolean {
    if (request.length === 0 || AppStorage.get<string>(AGENT_ROUTE_REQUEST_KEY) !== request) return false;
    AppStorage.setOrCreate(AGENT_ROUTE_REQUEST_KEY, '');
    return true;
  }
}
