import { AgentChatTurn } from '../../domain/agent/AgentTypes';
import { ChatMessage } from '../../domain/chat/ChatSessionTypes';

export function subAgentChatMessages(agentId: string, turns: AgentChatTurn[], streaming: boolean = false): ChatMessage[] {
  return turns.map((turn: AgentChatTurn, index: number): ChatMessage => ({
    id: agentId + '-turn-' + index.toString(), role: turn.role === 'user' ? 'user' : 'assistant',
    kind: 'chat', content: turn.text, thinkingContent: '', thinkingCollapsed: true,
    trace: [], collapsed: true, createdAt: 0, imagePaths: turn.imagePaths?.slice(),
    streamingActive: streaming && turn.role === 'assistant' && index === turns.length - 1,
    streamingVersion: streaming ? turn.text.length : 0
  }));
}
