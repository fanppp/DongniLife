import { AgentAuditSummary, AgentChatTurn, AgentDetail, AgentOverview, AgentSendOutcome, AgentToolCallRecord } from '../../domain/agent/AgentTypes';
import { AgentMemoryEntry } from '../../domain/agent/AgentMemoryEntry';
import { AgentWorkspacePort } from '../../ports/agent/AgentWorkspacePort';
import { AgentOperationCancelledError } from '../../domain/agent/AgentOperationCancelledError';
import { MealDraft, MealRecord, copyMeal } from '../../domain/health/MealModels';
import { WeightSaveInput, WeightRecord, copyWeight } from '../../domain/health/WeightModels';
import { HealthReport, ReportPeriodType } from '../../domain/health/HealthReport';
import type { DailyNutritionAnalysis } from '../../domain/health/DailyNutritionAnalysis';

function copyMemory(value: AgentMemoryEntry): AgentMemoryEntry {
  return { id: value.id, text: value.text, createdAt: value.createdAt, source: value.source };
}
function copyToolCall(value: AgentToolCallRecord): AgentToolCallRecord {
  return { toolName: value.toolName, argumentsText: value.argumentsText, success: value.success,
    terminal: value.terminal, contentPreview: value.contentPreview };
}
function copyAudit(value: AgentAuditSummary): AgentAuditSummary {
  return { runId: value.runId, startedAt: value.startedAt, finishReason: value.finishReason,
    userMessage: value.userMessage, content: value.content, toolCalls: value.toolCalls.map(copyToolCall) };
}
function copyTurn(value: AgentChatTurn): AgentChatTurn {
  let result: AgentChatTurn = { role: value.role, text: value.text };
  if (value.imagePaths !== undefined) result.imagePaths = value.imagePaths.slice();
  return result;
}

export class MainAgentViewModel {
  private workspace: AgentWorkspacePort | null = null;
  private retired: AgentWorkspacePort[] = [];
  private generation: number = 0;
  private disposed: boolean = false;
  private readonly createWorkspace: (filesDir: string) => AgentWorkspacePort;

  constructor(createWorkspace: (filesDir: string) => AgentWorkspacePort) { this.createWorkspace = createWorkspace; }

  initialize(filesDir: string): void {
    if (this.disposed) return;
    let generation = ++this.generation;
    let workspace = this.createWorkspace(filesDir);
    if (this.workspace === workspace) return;
    if (this.disposed || generation !== this.generation) {
      this.retired.push(workspace);
      workspace.dispose();
      return;
    }
    let previous = this.workspace;
    this.workspace = workspace;
    if (previous !== null) {
      this.retired.push(previous);
      previous.dispose();
    }
  }
  routingPromptBlock(): string { return this.disposed || this.workspace === null ? '' : this.workspace.routingPromptBlock(); }
  async mealRecords(): Promise<MealRecord[]> {
    const workspace = this.workspace;
    if (this.disposed || workspace === null) return [];
    const records = await workspace.mealRecords();
    if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
    return records.map(copyMeal);
  }
  async saveMeal(id: string, draft: MealDraft, images: string[]): Promise<void> {
    if (this.disposed || this.workspace === null) throw new AgentOperationCancelledError();
    await this.workspace.saveMeal(id, draft, images.slice());
  }
  async deleteMeal(id: string): Promise<void> {
    if (this.disposed || this.workspace === null) throw new AgentOperationCancelledError();
    await this.workspace.deleteMeal(id);
  }
  async weightRecords(): Promise<WeightRecord[]> {
    const workspace = this.workspace;
    if (this.disposed || workspace === null) return [];
    const records = await workspace.weightRecords();
    if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
    return records.map(copyWeight);
  }
  async saveWeight(id: string, version: number, input: WeightSaveInput): Promise<WeightRecord | null> {
    if (this.disposed || this.workspace === null) throw new AgentOperationCancelledError();
    return await this.workspace.saveWeight(id, version, input);
  }
  async deleteWeight(id: string): Promise<void> {
    if (this.disposed || this.workspace === null) throw new AgentOperationCancelledError();
    await this.workspace.deleteWeight(id);
  }
  async healthReport(type: ReportPeriodType, anchor: string): Promise<HealthReport> {
    const workspace = this.workspace;
    if (this.disposed || workspace === null) throw new AgentOperationCancelledError();
    const report = await workspace.healthReport(type, anchor);
    if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
    return report;
  }
  async healthDailyAnalysis(date: string): Promise<DailyNutritionAnalysis | null> {
    const workspace = this.workspace;
    if (this.disposed || workspace === null) return null;
    const analysis = await workspace.healthDailyAnalysis(date);
    if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
    return analysis;
  }
  targetCount(): number { return this.disposed || this.workspace === null ? 0 : this.workspace.targetCount(); }
  overviews(): AgentOverview[] {
    return this.disposed || this.workspace === null ? [] : this.workspace.overviews().map((value: AgentOverview): AgentOverview =>
      ({ id: value.id, displayName: value.displayName, description: value.description,
        memoryCount: value.memoryCount, auditCount: value.auditCount }));
  }
  memoryEntries(agentId: string): AgentMemoryEntry[] {
    return this.disposed || this.workspace === null ? [] : this.workspace.memoryEntries(agentId).map(copyMemory);
  }
  detail(agentId: string): AgentDetail {
    if (this.disposed || this.workspace === null) return { id: agentId, displayName: '', description: '', memoryEntries: [], audits: [] };
    let value = this.workspace.detail(agentId);
    return { id: value.id, displayName: value.displayName, description: value.description,
      memoryEntries: value.memoryEntries.map(copyMemory), audits: value.audits.map(copyAudit) };
  }
  async history(agentId: string): Promise<AgentChatTurn[]> {
    let workspace = this.workspace;
    if (this.disposed || workspace === null) return [];
    try {
      let turns = await workspace.history(agentId);
      if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
      return turns.map(copyTurn);
    } catch (error) {
      if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
      throw error as Error;
    }
  }
  async clear(agentId: string): Promise<void> {
    let workspace = this.workspace;
    if (this.disposed || workspace === null) return;
    try {
      await workspace.clear(agentId);
      if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
    } catch (error) {
      if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
      throw error as Error;
    }
  }
  async pickImages(maxCount: number): Promise<string[]> {
    let workspace = this.workspace;
    if (this.disposed || workspace === null) return [];
    try {
      let images = await workspace.pickImages(maxCount);
      return this.disposed || this.workspace !== workspace ? [] : images.slice();
    } catch (error) {
      if (this.disposed || this.workspace !== workspace) return [];
      throw error as Error;
    }
  }
  async send(agentId: string, text: string, imageUris: string[], onText?: (text: string) => void): Promise<string> {
    // 直接走 workspace.send：不借道 sendOutcome，避免只实现了 send 的 workspace 实现被打破。
    let workspace = this.workspace;
    if (this.disposed || workspace === null) throw new Error('Agent workspace is not initialized.');
    try {
      let reply = await workspace.send(agentId, text, imageUris.slice(), (content: string): void => {
        if (!this.disposed && this.workspace === workspace && onText !== undefined) onText(content);
      });
      if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
      return reply;
    } catch (error) {
      if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
      throw error as Error;
    }
  }
  async sendOutcome(agentId: string, text: string, imageUris: string[], onText?: (text: string) => void): Promise<AgentSendOutcome> {
    let workspace = this.workspace;
    if (this.disposed || workspace === null) throw new Error('Agent workspace is not initialized.');
    try {
      let reply = await workspace.sendOutcome(agentId, text, imageUris.slice(), (content: string): void => {
        if (!this.disposed && this.workspace === workspace && onText !== undefined) onText(content);
      });
      if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
      return reply;
    } catch (error) {
      if (this.disposed || this.workspace !== workspace) throw new AgentOperationCancelledError();
      throw error as Error;
    }
  }
  cancelActive(): void { if (!this.disposed && this.workspace !== null) this.workspace.cancelActive(); }
  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.generation++;
    if (this.workspace !== null) this.workspace.dispose();
  }
  private async settleOne(item: AgentWorkspacePort): Promise<boolean> {
    try { return await item.settleCleanup(); } catch (_error) { return false; }
  }
  async settleCleanup(): Promise<boolean> {
    let retired = this.retired.slice();
    let all = retired.slice();
    if (this.workspace !== null) all.push(this.workspace);
    let results = await Promise.all(all.map((item: AgentWorkspacePort): Promise<boolean> => this.settleOne(item)));
    for (let i = 0; i < retired.length; i++) {
      if (results[i]) {
        let completed = retired[i];
        this.retired = this.retired.filter((item: AgentWorkspacePort): boolean => item !== completed);
      }
    }
    return this.retired.length === 0 && results.every((result: boolean): boolean => result);
  }
}
