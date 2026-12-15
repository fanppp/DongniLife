import { AgentChatTurn, AgentDetail, AgentOverview, AgentSendOutcome } from '../../domain/agent/AgentTypes';
import { AgentMemoryEntry } from '../../domain/agent/AgentMemoryEntry';
import { MealDraft, MealRecord } from '../../domain/health/MealModels';
import { WeightSaveInput, WeightRecord } from '../../domain/health/WeightModels';
import { HealthReport, ReportPeriodType } from '../../domain/health/HealthReport';
import type { DailyNutritionAnalysis } from '../../domain/health/DailyNutritionAnalysis';

export abstract class AgentWorkspacePort {
  mealRecords(): Promise<MealRecord[]> { return Promise.resolve([]); }
  saveMeal(_id: string, _draft: MealDraft, _imageUris: string[]): Promise<void> { return Promise.reject(new Error('用餐记录服务未就绪')); }
  deleteMeal(_id: string): Promise<void> { return Promise.reject(new Error('用餐记录服务未就绪')); }
  weightRecords(): Promise<WeightRecord[]> { return Promise.resolve([]); }
  saveWeight(_id: string, _version: number, _input: WeightSaveInput): Promise<WeightRecord | null> {
    return Promise.reject(new Error('体重记录服务未就绪'));
  }
  deleteWeight(_id: string): Promise<void> { return Promise.reject(new Error('体重记录服务未就绪')); }
  healthReport(_type: ReportPeriodType, _anchor: string): Promise<HealthReport> { return Promise.reject(new Error('健康报告服务未就绪')); }
  healthDailyAnalysis(_date: string): Promise<DailyNutritionAnalysis | null> { return Promise.resolve(null); }
  abstract overviews(): AgentOverview[];
  abstract memoryEntries(agentId: string): AgentMemoryEntry[];
  abstract routingPromptBlock(): string;
  abstract targetCount(): number;
  abstract detail(agentId: string): AgentDetail;
  abstract history(agentId: string): Promise<AgentChatTurn[]>;
  abstract clear(agentId: string): Promise<void>;
  abstract send(agentId: string, text: string, imageUris: string[], onText?: (text: string) => void): Promise<string>;
  /** 直达一轮并返回结构化结果（recordedMeal 由 save_meal 真实返回决定）。 */
  abstract sendOutcome(agentId: string, text: string, imageUris: string[], onText?: (text: string) => void): Promise<AgentSendOutcome>;
  abstract pickImages(maxCount: number): Promise<string[]>;
  abstract cancelActive(): void;
  abstract dispose(): void;
  abstract settleCleanup(): Promise<boolean>;
}
