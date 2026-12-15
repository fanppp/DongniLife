import { AgentDirectory } from './AgentDirectory';
import { AgentAuditRecord, AgentAuditSummary, AgentChatTurn, AgentDetail, AgentOverview } from './AgentTypes';
import { AgentMemoryEntry } from './AgentMemory';
import { AgentTargetRegistry } from '../../adapters/agent/AgentTargetRegistry';
import { AgentEvent, MessageUpdateEvent, AgentExecutionTarget, AgentImageAttachments, AgentRunResult } from '../../adapters/agent/AgentAdapterTypes';
import { ChatToolRegistry } from '../../utils/ChatToolRegistry';
import { buildAgentRoutingPromptBlock, createAskAgentTool } from '../../agents/AgentHostTool';
import { CHAT_MESSAGE_KIND_CHAT } from '../../domain/chat/ChatSessionTypes';
import { ChatMessage, chatMessageImagePaths } from '../../domain/chat/ChatSessionTypes';
import { ChatSessionStorage } from '../../utils/ChatSessionStorage';
import { PhotoPickerPort } from '../../ports/platform/PhotoPickerPort';
import { AppLogger } from '../../utils/AppLogger';
import { AgentWorkspacePort } from '../../ports/agent/AgentWorkspacePort';
import { MealDraft, MealRecord } from '../../domain/health/MealModels';
import { WeightSaveInput, WeightRecord } from '../../domain/health/WeightModels';
import { HealthReport, ReportPeriodType } from '../../domain/health/HealthReport';
import { HealthMealService } from '../health/HealthMealService';
import { WeightRecordService } from '../health/WeightRecordService';
import { HealthReportService } from '../health/HealthReportService';
import { DailyNutritionAnalysisService } from '../health/DailyNutritionAnalysisService';
import type { DailyNutritionAnalysis } from '../../domain/health/DailyNutritionAnalysis';
import type { CloudModelConfig } from '../../ports/model/CloudModelConfig';
import type { MainCloudGateway } from '../../ports/model/MainCloudGateway';
import { RunCancellationToken } from '../../agent-core/runtime/CancellationToken';
import { AgentSendOutcome, AgentToolFact } from '../../domain/agent/AgentTypes';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { stringifyJsonCompat } from '../../utils/JsonCompat';

interface AgentToolFactLedgerEntry { runId: string; toolName: string; toolCallId: string; success: boolean; content: string; }
interface AgentToolFactLedger { runId: string; error: string; facts: AgentToolFactLedgerEntry[]; }

const CHAT_MESSAGE_ROLE_USER: string = 'user';
const USER_MESSAGE_OFFSET: number = 1;
const PREVIOUS_USER_MESSAGE_OFFSET: number = 2;

export interface AgentWorkspaceConfig {
  filesDir: string;
  cloudReady: () => boolean;
  modelConfig?: () => CloudModelConfig;
  gateway?: MainCloudGateway;
}

/** Application service for extensible Agent pages. ArkUI pages only bind its DTOs and commands. */
export class AgentWorkspaceService extends AgentWorkspacePort {
  private directory: AgentDirectory;
  private targets: AgentTargetRegistry;
  private config: AgentWorkspaceConfig;
  private photoPicker: PhotoPickerPort;
  private readonly dailyAnalysis: DailyNutritionAnalysisService;
  private disposed: boolean = false;
  private recordCancellation: RunCancellationToken | undefined;
  private ownedTargets: AgentExecutionTarget[] = [];
  private cleanupTargets: AgentExecutionTarget[] = [];
  private pendingSends: Promise<void>[] = [];
  private pendingByTarget: Map<AgentExecutionTarget, Promise<void>> = new Map<AgentExecutionTarget, Promise<void>>();

  constructor(directory: AgentDirectory, targets: AgentTargetRegistry, config: AgentWorkspaceConfig,
    photoPicker: PhotoPickerPort) {
    super();
    this.directory = directory;
    this.targets = targets;
    this.config = config;
    this.photoPicker = photoPicker;
    this.dailyAnalysis = new DailyNutritionAnalysisService(config.gateway, config.modelConfig);
  }

  overviews(): AgentOverview[] { return this.directory.overviews(this.config.filesDir); }
  mealRecords(): Promise<MealRecord[]> { return HealthMealService.forDirectory(this.config.filesDir).list(); }
  async saveMeal(id: string, draft: MealDraft, imageUris: string[]): Promise<void> {
    if (this.disposed) throw new Error('页面已关闭');
    this.recordCancellation = new RunCancellationToken();
    const saved = await HealthMealService.forDirectory(this.config.filesDir).save(draft, imageUris, [], id.length === 0 ? undefined : id, this.recordCancellation);
    if (saved === null) throw new Error('已取消本次记录，原记录保持不变');
  }
  deleteMeal(id: string): Promise<void> {
    if (this.disposed) return Promise.reject(new Error('页面已关闭'));
    this.recordCancellation = new RunCancellationToken();
    return HealthMealService.forDirectory(this.config.filesDir).remove(id, this.recordCancellation);
  }
  weightRecords(): Promise<WeightRecord[]> { return WeightRecordService.forDirectory(this.config.filesDir).list(); }
  saveWeight(id: string, version: number, input: WeightSaveInput): Promise<WeightRecord | null> {
    if (this.disposed) return Promise.reject(new Error('页面已关闭'));
    this.recordCancellation = new RunCancellationToken();
    const service = WeightRecordService.forDirectory(this.config.filesDir);
    return id.length === 0 ? service.save(input, this.recordCancellation) :
      service.update(id, version, { kg: input.kg, measuredAt: input.measuredAt, note: input.note }, this.recordCancellation);
  }
  deleteWeight(id: string): Promise<void> {
    if (this.disposed) return Promise.reject(new Error('页面已关闭'));
    this.recordCancellation = new RunCancellationToken();
    return WeightRecordService.forDirectory(this.config.filesDir).remove(id, this.recordCancellation);
  }
  healthReport(type: ReportPeriodType, anchor: string): Promise<HealthReport> {
    return HealthReportService.report(this.config.filesDir, type, anchor);
  }
  async healthDailyAnalysis(date: string): Promise<DailyNutritionAnalysis | null> {
    if (this.disposed) throw new Error('Agent workspace is disposed.');
    const records = await HealthMealService.forDirectory(this.config.filesDir).list();
    if (this.disposed) throw new Error('Agent workspace is disposed.');
    return this.dailyAnalysis.analyse(records, date);
  }

  memoryEntries(agentId: string): AgentMemoryEntry[] {
    return this.directory.readMemory(agentId, this.config.filesDir);
  }

  routingPromptBlock(): string { return buildAgentRoutingPromptBlock(this.targets); }
  targetCount(): number { return this.targets.list().length; }

  registerRoutingTool(registry: ChatToolRegistry): void {
    registry.registerTool(createAskAgentTool(this.targets, (sessionId: string): string[] => this.precedingChatImages(sessionId)));
  }

  /** 主会话里最近的用户照片：本轮消息已带图时就是它，否则是它上一条用户消息里的图。 */
  private precedingChatImages(sessionId: string): string[] {
    if (sessionId.length === 0) return [];
    try {
      const record = ChatSessionStorage.loadSession(this.config.filesDir, sessionId);
      if (record === null) return [];
      const users = record.messages.filter((message: ChatMessage): boolean => message.role === CHAT_MESSAGE_ROLE_USER);
      const latest = users[users.length - USER_MESSAGE_OFFSET];
      if (latest !== undefined && chatMessageImagePaths(latest).length > 0) return chatMessageImagePaths(latest);
      const previous = users[users.length - PREVIOUS_USER_MESSAGE_OFFSET];
      return previous === undefined ? [] : chatMessageImagePaths(previous);
    } catch (error) {
      AppLogger.warnCause('Agent.Workspace', 'chat images for handoff unavailable', error as Error);
      return [];
    }
  }

  detail(agentId: string): AgentDetail {
    let manifest = this.directory.get(agentId);
    if (manifest === null) return { id: agentId, displayName: '', description: '', memoryEntries: [], audits: [] };
    let audits: AgentAuditSummary[] = [];
    let files = this.directory.listAuditFiles(agentId, this.config.filesDir)
      .filter((name: string): boolean => name.endsWith('.json') && !name.startsWith('eval-')).sort().reverse();
    for (let i = 0; i < files.length && audits.length < 50; i++) {
      let runId = files[i].substring(0, files[i].length - 5);
      let record: AgentAuditRecord | null = this.directory.readAuditRecord(agentId, this.config.filesDir, runId);
      if (record === null || record.finishReason === 'running') continue;
      audits.push({ runId: record.runId, startedAt: record.startedAt, finishReason: record.finishReason,
        userMessage: record.userMessage, content: record.content, toolCalls: record.toolCalls });
    }
    return { id: manifest.id, displayName: manifest.displayName, description: manifest.description,
      memoryEntries: this.directory.readMemory(agentId, this.config.filesDir), audits: audits };
  }

  async history(agentId: string): Promise<AgentChatTurn[]> {
    let target = this.targets.get(agentId);
    if (target === null) return [];
    let pending = this.pendingByTarget.get(target);
    if (pending !== undefined) await pending;
    let result: AgentChatTurn[] = [];
    let messages = await target.getSessionStore().loadHistory();
    for (let i = 0; i < messages.length; i++) {
      let message = messages[i];
      if (message.kind !== CHAT_MESSAGE_KIND_CHAT || message.content.trim().length === 0) continue;
      if (message.role !== 'user' && message.role !== 'assistant') continue;
      let turn: AgentChatTurn = { role: message.role, text: message.content };
      if (message.role === 'user' && message.imagePaths !== undefined && message.imagePaths.length > 0) {
        turn.imagePaths = message.imagePaths.slice();
      }
      result.push(turn);
    }
    return result;
  }

  async clear(agentId: string): Promise<void> {
    let target = this.targets.get(agentId);
    if (target !== null && target.isBusy) throw new Error('该智能体正在处理其他任务，请稍候。');
    if (target !== null && target.getSessionStore().clear !== undefined) await target.getSessionStore().clear!();
  }

  async send(agentId: string, text: string, imageUris: string[], onText?: (text: string) => void): Promise<string> {
    return (await this.sendOutcome(agentId, text, imageUris, onText)).content;
  }
  /**
   * 直达子智能体一轮。toolFacts 由 Runtime 从工具真实返回采集，业务"已记录"以它为准，
   * 模型文本里的"已成功保存"不作数。
   */
  async sendOutcome(agentId: string, text: string, imageUris: string[], onText?: (text: string) => void): Promise<AgentSendOutcome> {
    if (this.disposed) throw new Error('Agent workspace is disposed.');
    let target = this.targets.get(agentId);
    if (target === null) throw new Error('智能体未注册：' + agentId);
    if (target.isBusy) throw new Error('该智能体正在处理其他任务，请稍候。');
    if (this.config.filesDir.length === 0) throw new Error('存储目录未就绪。');
    if (!this.config.cloudReady()) throw new Error('请先在设置中配置模型服务。');
    let images: AgentImageAttachments | undefined = imageUris.length === 0 ? undefined : { uris: imageUris };
    this.ownedTargets.push(target);
    if (this.cleanupTargets.indexOf(target) < 0) this.cleanupTargets.push(target);
    let work: Promise<AgentRunResult>;
    let content = '';
    const unsubscribe = onText === undefined || target.subscribe === undefined ? (): void => {} : target.subscribe((event: AgentEvent): void => {
      if (this.disposed) return;
      if (event.kind === 'turn_start') { content = ''; onText(''); }
      if (event.kind === 'message_update') { content += (event as MessageUpdateEvent).delta; onText(content); }
    });
    try { work = images === undefined ? target.prompt(text) : target.prompt(text, images); }
    catch (error) {
      unsubscribe();
      this.ownedTargets = this.ownedTargets.filter((item: AgentExecutionTarget): boolean => item !== target);
      throw error as Error;
    }
    let tracked = work.then((): void => {}, (_error: Error): void => {});
    this.pendingSends.push(tracked);
    this.pendingByTarget.set(target, tracked);
    try {
      let result = await work;
      // 任务事实账本：本轮工具真实返回落盘（未脱敏），供"是否真完成"对账与事后排查。
      await this.recordToolFacts(agentId, result.runId, result.toolFacts, '');
      return { content: result.content, toolFacts: result.toolFacts ?? [] };
    } catch (error) {
      // 失败也入账：记录错误原文，UI 静默时仍有据可查。
      await this.recordToolFacts(agentId, 'failed-' + new Date().getTime().toString(), [], (error as Error).message);
      throw error as Error;
    }
    finally {
      unsubscribe();
      this.ownedTargets = this.ownedTargets.filter((item: AgentExecutionTarget): boolean => item !== target);
      this.pendingSends = this.pendingSends.filter((item: Promise<void>): boolean => item !== tracked);
      if (this.pendingByTarget.get(target) === tracked) this.pendingByTarget.delete(target);
    }
  }

  private async recordToolFacts(agentId: string, runId: string, facts: AgentToolFact[], error: string): Promise<void> {
    const items = facts ?? [];
    const failure = error ?? '';
    if (this.config.filesDir.length === 0 || (items.length === 0 && failure.length === 0)) return;
    try {
      const storage = new DataManagerStorage();
      const path = this.config.filesDir + '/agents/' + agentId + '/observability/facts/' + runId + '.json';
      const entries = items.map((fact: AgentToolFact): AgentToolFactLedgerEntry => ({ runId: runId, toolName: fact.toolName,
        toolCallId: fact.toolCallId, success: fact.success, content: fact.content }));
      const ledger: AgentToolFactLedger = { runId: runId, error: failure, facts: entries };
      storage.writeText(path, stringifyJsonCompat(ledger as Object, 0));
    } catch (error) {
      // 账本写失败不反杀业务（同审计旁路原则）。
      AppLogger.warnCause('Agent.Workspace', 'tool facts ledger write failed', error as Error);
    }
  }

  cancelActive(): void {
    this.recordCancellation?.cancel();
    let targets = this.ownedTargets.slice();
    for (let i = 0; i < targets.length; i++) {
      try { targets[i].abort(); } catch (error) { AppLogger.warnCause('Agent.Workspace', 'cancel failed', error as Error); }
    }
  }

  dispose(): void { this.disposed = true; this.cancelActive(); }

  async settleCleanup(): Promise<boolean> {
    await Promise.all(this.pendingSends.slice());
    let targets = this.cleanupTargets.slice();
    for (let i = 0; i < targets.length; i++) {
      let clean = false;
      try { clean = await targets[i].settleCleanup(); } catch (_error) {}
      if (clean) this.cleanupTargets = this.cleanupTargets.filter((item: AgentExecutionTarget): boolean => item !== targets[i]);
    }
    return this.pendingSends.length === 0 && this.cleanupTargets.length === 0;
  }

  async pickImages(maxCount: number): Promise<string[]> {
    try { return await this.photoPicker.selectImageUris(maxCount); }
    catch (error) {
      AppLogger.warnCause('Agent.Attachment', 'pick image failed', error as Error);
      return [];
    }
  }
}
