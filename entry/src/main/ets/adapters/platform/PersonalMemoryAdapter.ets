// 个人记忆页面的平台适配：经运行时的 Memory Service 读取和管理记忆。页面与 ViewModel 不接触 HAR。
// 未登录或服务未启动时返回"不可用"及原因，不抛出异常。

import { common } from '@kit.AbilityKit';
import { HarmonyIntelligenceRuntime, INTELLIGENCE_STATUS_KEY } from '../../intelligence/HarmonyIntelligenceRuntime';
import { PI_PURPOSE_MANAGE_MEMORY } from '../../intelligence/contracts/PiContractValues';
import type { PersonalMemoryEvidenceItem, PersonalMemoryGoalItem, PersonalMemoryItem, PersonalMemoryPendingItem,
  PersonalMemoryPort, PersonalMemorySnapshot } from '../../ports/settings/PersonalMemoryPort';
import type { PiGoal, PiMemoryQuery, PiMemoryRecord, PiPendingMemory } from '../../intelligence/contracts/PiContractTypes';
import type { PiMemoryService } from '../../intelligence/memorycore/PiMemoryService';

const PERSONAL_MEMORY_PAGE_SIZE: number = 100;
const PERSONAL_MEMORY_MAX_PAGES: number = 20;
const PERSONAL_MEMORY_GOAL_DOMAINS: string[] = ['travel', 'health'];
const PERSONAL_MEMORY_UNAVAILABLE: string = '记忆服务没有启动，请退出应用后重试。';

export class PersonalMemoryAdapter implements PersonalMemoryPort {
  private readonly context: () => common.Context;

  constructor(context: () => common.Context) {
    this.context = context;
  }

  async load(): Promise<PersonalMemorySnapshot> {
    try {
      const runtime = await HarmonyIntelligenceRuntime.open(this.context());
      const service = runtime.memoryService;
      if (service === undefined) return PersonalMemoryAdapter.snapshot(false, PERSONAL_MEMORY_UNAVAILABLE, [], [], []);
      const records: PiMemoryRecord[] = [];
      let cursor: string | undefined = undefined;
      for (let page = 0; page < PERSONAL_MEMORY_MAX_PAGES; page++) {
        const query: PiMemoryQuery = { purpose: PI_PURPOSE_MANAGE_MEMORY, domains: [], memoryTypes: [],
          limit: PERSONAL_MEMORY_PAGE_SIZE };
        if (cursor !== undefined) query.cursor = cursor;
        const result = await service.query(query);
        for (let i = 0; i < result.items.length; i++) records.push(result.items[i]);
        if (result.nextCursor === undefined) break;
        cursor = result.nextCursor;
      }
      const memories: PersonalMemoryItem[] = [];
      for (let i = 0; i < records.length; i++) memories.push(PersonalMemoryAdapter.itemOf(records[i]));
      const candidates = await service.pendingCandidates();
      const pending: PersonalMemoryPendingItem[] = [];
      for (let i = 0; i < candidates.length; i++) pending.push(PersonalMemoryAdapter.pendingOf(candidates[i]));
      const goals: PersonalMemoryGoalItem[] = [];
      const tracker = runtime.goals;
      if (tracker !== undefined) {
        for (let i = 0; i < PERSONAL_MEMORY_GOAL_DOMAINS.length; i++) {
          const found = await tracker.goals(PERSONAL_MEMORY_GOAL_DOMAINS[i]);
          for (let j = 0; j < found.length; j++) goals.push(PersonalMemoryAdapter.goalOf(found[j]));
        }
      }
      const status = AppStorage.get<string>(INTELLIGENCE_STATUS_KEY) ?? '';
      return PersonalMemoryAdapter.snapshot(true, status.length > 0 ? status : '记忆服务已就绪', memories, pending, goals);
    } catch (error) {
      return PersonalMemoryAdapter.snapshot(false, (error as Error).message, [], [], []);
    }
  }

  async confirm(candidateId: string): Promise<void> {
    await (await this.service()).confirmCandidate(candidateId);
  }

  async reject(candidateId: string): Promise<void> {
    await (await this.service()).rejectCandidate(candidateId);
  }

  async forget(memoryId: string): Promise<void> {
    await (await this.service()).forget(memoryId);
  }

  async evidence(memoryId: string): Promise<PersonalMemoryEvidenceItem[]> {
    const items = await (await this.service()).evidence(memoryId);
    const mapped: PersonalMemoryEvidenceItem[] = [];
    for (let i = 0; i < items.length; i++) mapped.push({ sourceId: items[i].sourceId, available: items[i].available });
    return mapped;
  }

  private async service(): Promise<PiMemoryService> {
    const runtime = await HarmonyIntelligenceRuntime.open(this.context());
    if (runtime.memoryService === undefined) throw new Error(PERSONAL_MEMORY_UNAVAILABLE);
    return runtime.memoryService;
  }

  private static itemOf(record: PiMemoryRecord): PersonalMemoryItem {
    return { memoryId: record.memoryId, memoryType: record.memoryType, domain: record.domain, content: record.content,
      confirmation: record.confirmation, sensitivity: record.sensitivity, allowedPurposes: record.allowedPurposes.slice(),
      validFrom: record.validFrom, validUntil: record.validUntil ?? '', evidenceCount: record.evidenceIds.length };
  }

  private static pendingOf(candidate: PiPendingMemory): PersonalMemoryPendingItem {
    return { candidateId: candidate.candidateId, memoryType: candidate.memoryType, domain: candidate.domain,
      content: candidate.content, evidenceCount: candidate.evidenceIds.length };
  }

  private static goalOf(goal: PiGoal): PersonalMemoryGoalItem {
    return { goalId: goal.goalId, domain: goal.domain, title: goal.title, status: goal.status,
      startAt: goal.startAt ?? '', targetAt: goal.targetAt ?? '', evidenceCount: goal.evidenceIds.length };
  }

  private static snapshot(available: boolean, message: string, memories: PersonalMemoryItem[],
    pending: PersonalMemoryPendingItem[], goals: PersonalMemoryGoalItem[]): PersonalMemorySnapshot {
    return { available: available, message: message, memories: memories, pending: pending, goals: goals };
  }
}
