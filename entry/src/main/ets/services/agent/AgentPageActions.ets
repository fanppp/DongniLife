import { AgentDetail, AgentChatTurn, AgentOverview, AgentSendOutcome } from './AgentTypes';
import { MainAgentViewModel } from './MainAgentViewModel';
import { MealDraft, MealRecord } from '../../domain/health/MealModels';
import { WeightSaveInput, WeightRecord } from '../../domain/health/WeightModels';
import { HealthReport, ReportPeriodType } from '../../domain/health/HealthReport';
import type { DailyNutritionAnalysis } from '../../domain/health/DailyNutritionAnalysis';

export class AgentPageActions {
  private readonly agent: MainAgentViewModel;
  constructor(agent: MainAgentViewModel) { this.agent = agent; }
  initialize(filesDir: string): void { this.agent.initialize(filesDir); }
  overviews(): AgentOverview[] { return this.agent.overviews(); }
  cancelActive(): void { this.agent.cancelActive(); }
  detail(agentId: string): AgentDetail { return this.agent.detail(agentId); }
  mealRecords(): Promise<MealRecord[]> { return this.agent.mealRecords(); }
  saveMeal(id: string, draft: MealDraft, images: string[]): Promise<void> { return this.agent.saveMeal(id, draft, images); }
  deleteMeal(id: string): Promise<void> { return this.agent.deleteMeal(id); }
  weightRecords(): Promise<WeightRecord[]> { return this.agent.weightRecords(); }
  saveWeight(id: string, version: number, input: WeightSaveInput): Promise<WeightRecord | null> {
    return this.agent.saveWeight(id, version, input);
  }
  deleteWeight(id: string): Promise<void> { return this.agent.deleteWeight(id); }
  healthReport(type: ReportPeriodType, anchor: string): Promise<HealthReport> { return this.agent.healthReport(type, anchor); }
  healthDailyAnalysis(date: string): Promise<DailyNutritionAnalysis | null> { return this.agent.healthDailyAnalysis(date); }
  async history(agentId: string): Promise<AgentChatTurn[]> { return await this.agent.history(agentId); }
  async clearChat(agentId: string): Promise<void> { await this.agent.clear(agentId); }
  pickImages(maxCount: number): Promise<string[]> { return this.agent.pickImages(maxCount); }
  sendChat(agentId: string, text: string, imageUris: string[], onText?: (text: string) => void): Promise<string> {
    return this.agent.send(agentId, text, imageUris, onText);
  }
  sendChatOutcome(agentId: string, text: string, imageUris: string[], onText?: (text: string) => void): Promise<AgentSendOutcome> {
    return this.agent.sendOutcome(agentId, text, imageUris, onText);
  }
  /** 来源是否为已注册智能体（不信任卡片里模型自填的 id）。 */
  hasTarget(agentId: string): boolean { return this.agent.overviews().some((item: AgentOverview): boolean => item.id === agentId); }
}
