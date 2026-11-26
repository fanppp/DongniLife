import { AgentChatTurn, AgentDetail, AgentOverview } from '../../domain/agent/AgentTypes';
import { AgentMemoryEntry } from '../../domain/agent/AgentMemoryEntry';
import { MealDraft, MealRecord } from '../../domain/health/MealModels';

export abstract class AgentWorkspacePort {
  mealRecords(): Promise<MealRecord[]> { return Promise.resolve([]); }
  saveMeal(_id: string, _draft: MealDraft, _imageUris: string[]): Promise<void> { return Promise.reject(new Error('用餐记录服务未就绪')); }
  deleteMeal(_id: string): Promise<void> { return Promise.reject(new Error('用餐记录服务未就绪')); }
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
