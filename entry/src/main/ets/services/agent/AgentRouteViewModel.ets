import { AgentRoutePort } from '../../ports/agent/AgentRoutePort';
import { agentRouteTargetForDomain } from '../../domain/agent/AgentRouteTarget';

export class AgentRouteViewModel {
  private readonly route: AgentRoutePort;
  constructor(route: AgentRoutePort) { this.route = route; }
  consume(request: string): string {
    if (!this.route.consumeIfMatches(request)) return '';
    return agentRouteTargetForDomain(request);
  }
}
