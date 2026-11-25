import { AgentRouteViewModel } from './AgentRouteViewModel';

export interface AgentNavigationBindings {
  request: () => string;
  setTarget: (agentId: string) => void;
  openAgents: () => void;
}

export class AgentNavigationActions {
  private readonly route: AgentRouteViewModel;
  private readonly bindings: AgentNavigationBindings;
  constructor(route: AgentRouteViewModel, bindings: AgentNavigationBindings) {
    this.route = route;
    this.bindings = bindings;
  }
  consume(): void {
    let target = this.route.consume(this.bindings.request());
    if (target.length === 0) return;
    this.bindings.setTarget(target);
    this.bindings.openAgents();
  }
}
