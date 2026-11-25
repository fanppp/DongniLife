import { AgentDetail, AgentChatTurn } from './AgentTypes';
import { MainAgentViewModel } from './MainAgentViewModel';

export class AgentPageActions {
  private readonly agent: MainAgentViewModel;
  constructor(agent: MainAgentViewModel) { this.agent = agent; }
  detail(agentId: string): AgentDetail { return this.agent.detail(agentId); }
  async history(agentId: string): Promise<AgentChatTurn[]> { return await this.agent.history(agentId); }
  async clearChat(agentId: string): Promise<void> { await this.agent.clear(agentId); }
  pickImages(maxCount: number): Promise<string[]> { return this.agent.pickImages(maxCount); }
  sendChat(agentId: string, text: string, imageUris: string[]): Promise<string> {
    return this.agent.send(agentId, text, imageUris);
  }
}
