import { AgentChatTurn, AgentDetail, AgentOverview } from '../../domain/agent/AgentTypes';
import { AgentMemoryEntry } from '../../domain/agent/AgentMemoryEntry';

export abstract class AgentWorkspacePort {
  abstract overviews(): AgentOverview[];
  abstract memoryEntries(agentId: string): AgentMemoryEntry[];
  abstract routingPromptBlock(): string;
  abstract targetCount(): number;
  abstract detail(agentId: string): AgentDetail;
  abstract history(agentId: string): Promise<AgentChatTurn[]>;
  abstract clear(agentId: string): Promise<void>;
  abstract send(agentId: string, text: string, imageUris: string[], onText?: (text: string) => void): Promise<string>;
  abstract pickImages(maxCount: number): Promise<string[]>;
  abstract cancelActive(): void;
  abstract dispose(): void;
  abstract settleCleanup(): Promise<boolean>;
}
