import { common } from '@kit.AbilityKit';
import { DataManagerFacade } from '../datamanager/DataManagerFacade';
import { QueryOptions, QueryResult } from '../datamanager/DataManagerTypes';
import { ChatTool, ChatToolExecutionContext } from '../utils/ChatToolRegistry';
import { parseJsonCompat, stringifyJsonCompat } from '../utils/JsonCompat';
import { indexedIntelligenceObservations } from './IntelligenceObservationMapper';
import { HarmonyIntelligenceRuntime } from './HarmonyIntelligenceRuntime';

interface IntelligenceMemoryQueryArgs { domains?: string[]; limit?: number; cursor?: string; }

export class IntelligenceDataAdapter {
  private readonly context: () => common.Context;
  constructor(context: () => common.Context) { this.context = context; }
  async sync(facade: DataManagerFacade): Promise<void> {
    return this.syncQuery((options: QueryOptions): QueryResult => facade.queryIndexedEvents(options));
  }
  async syncQuery(query: (options: QueryOptions) => QueryResult): Promise<void> {
    if (!HarmonyIntelligenceRuntime.isConfigured()) { HarmonyIntelligenceRuntime.markUnavailable(); return; }
    const runtime = await HarmonyIntelligenceRuntime.open(this.context());
    HarmonyIntelligenceRuntime.assertLocalDataOwner(this.context());
    const options: QueryOptions = { keywords: [], domains: [], entities: [], date: '', month: '', startDate: '',
      endDate: '', workflowSceneIds: [], limit: 0 };
    const snapshot: QueryResult = query(options);
    if (snapshot.events_truncated) throw new Error('PersonalIntelligence requires a complete event snapshot');
    await runtime.memory.reconcile('indexed-events', indexedIntelligenceObservations(snapshot.events));
    await runtime.events.flush();
    await runtime.recommendations.refresh();
  }
  memoryTool(): ChatTool {
    const parameters = JSON.parse('{"type":"object","properties":{"domains":{"type":"array","items":{"type":"string"}},"limit":{"type":"integer","minimum":1,"maximum":100},"cursor":{"type":"string"}},"additionalProperties":false}') as Object;
    return { name: 'query_personal_memory', description: '查询当前账号的个人长期记忆（用户明确提供或系统推断的资料、长期偏好、习惯）。返回事实内容、领域和证据来源；服务不可用时不能推断或编造记忆。注意：餐食记录、旅行行程等由专职子智能体管理的数据不在这里——查"吃了什么/餐食记录"请用 ask_sub_agent 转交健康助手，不要用本工具查不到就回答"没有记录"。',
      parameters,
      execute: async (args: string, execution: ChatToolExecutionContext): Promise<string> => {
        if (execution.cancellation !== undefined) execution.cancellation.throwIfCancelled();
        const request = parseJsonCompat<IntelligenceMemoryQueryArgs>(args);
        if (request === null || (request.domains !== undefined && (!Array.isArray(request.domains) || request.domains.some((domain: string): boolean => typeof domain !== 'string'))) ||
          (request.cursor !== undefined && typeof request.cursor !== 'string')) throw new Error('Invalid memory query');
        const limit = request.limit ?? 20;
        if (!Number.isInteger(limit) || limit < 1 || limit > 100) throw new Error('Invalid memory query limit');
        const runtime = await HarmonyIntelligenceRuntime.open(this.context());
        const page = await runtime.memory.query(request.domains ?? [], limit, request.cursor);
        if (execution.cancellation !== undefined) execution.cancellation.throwIfCancelled();
        return stringifyJsonCompat(page);
      } };
  }
}
