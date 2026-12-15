import { HarmonyIntelligenceRuntime } from '../../intelligence/HarmonyIntelligenceRuntime';
import { PiDomainEventPublisher } from '../../intelligence/PiDomainEventPublisher';
import { piTravelPreferenceRecord, PI_TRAVEL_PREDICATE_PREFERENCE } from '../../intelligence/domains/travel/PiTravelDomain';
import { PI_DOMAIN_TRAVEL, PI_MEMORY_PREFERENCE, PI_PURPOSE_SHARE_WITH_AGENT } from '../../intelligence/contracts/PiContractValues';
import type { PiMemoryRecord } from '../../intelligence/contracts/PiContractTypes';
import type { PiMemoryService } from '../../intelligence/memorycore/PiMemoryService';
import type { TravelPreference } from '../../domain/travel/PlanningBrief';
import type { TravelPreferencePort, TravelPreferenceStatement } from '../../domain/travel/TravelPlanningService';

// 旅行偏好复用现有记忆服务（设计 §4）：查看、纠正和忘记都经授权接口访问，
// 偏好以领域事件表达，由记忆形成规则生成用户确认的偏好记忆。

/** 一次最多读取的旅行偏好条数。 */
const PREFERENCE_QUERY_LIMIT: number = 20;
const MEMORY_UNAVAILABLE_MESSAGE: string = '个人记忆服务暂不可用，请登录后重试';
const PREFERENCE_NOT_SAVED_MESSAGE: string = '偏好没有保存成功，请稍后重试';

export class TravelMemoryAdapter implements TravelPreferencePort {
  private readonly filesDir: string;

  constructor(filesDir: string) {
    this.filesDir = filesDir;
  }

  /** 读取失败时返回空列表：规划可以继续使用本次输入和卡片上显示的默认值。 */
  async read(): Promise<TravelPreference[]> {
    const service = this.memoryService();
    if (service === null) return [];
    const preferences: TravelPreference[] = [];
    try {
      const page = await service.query({ purpose: PI_PURPOSE_SHARE_WITH_AGENT, domains: [PI_DOMAIN_TRAVEL],
        memoryTypes: [PI_MEMORY_PREFERENCE], limit: PREFERENCE_QUERY_LIMIT });
      page.items.forEach((record: PiMemoryRecord): void => {
        if (!record.predicate.startsWith(PI_TRAVEL_PREDICATE_PREFERENCE)) return;
        preferences.push({ memoryId: record.memoryId,
          key: record.predicate.substring(PI_TRAVEL_PREDICATE_PREFERENCE.length), value: record.value,
          content: record.content, revision: record.revision });
      });
    } catch (error) {
      return [];
    }
    return preferences;
  }

  /** 保存是否成功以记忆服务的实际结果为准：发布后回读确认，不凭发布调用就报告成功。 */
  async remember(statement: TravelPreferenceStatement): Promise<void> {
    if (this.memoryService() === null) throw new Error(MEMORY_UNAVAILABLE_MESSAGE);
    const now = new Date().toISOString();
    await PiDomainEventPublisher.publishRecord(this.filesDir,
      piTravelPreferenceRecord(statement.key, statement.value, statement.text, statement.corrected, now));
    const stored = (await this.read()).find((item: TravelPreference): boolean =>
      item.key === statement.key && item.value === statement.value);
    if (stored === undefined) throw new Error(PREFERENCE_NOT_SAVED_MESSAGE);
  }

  async forget(memoryId: string): Promise<void> {
    const service = this.memoryService();
    if (service === null) throw new Error(MEMORY_UNAVAILABLE_MESSAGE);
    await service.forget(memoryId);
  }

  private memoryService(): PiMemoryService | null {
    return HarmonyIntelligenceRuntime.currentIfOpen()?.memoryService ?? null;
  }
}
