import { AgentModule, AgentModuleManifest, AgentService, AgentUiDescriptor } from '../../agent-core/module/AgentModule';
import { AgentPlugin } from '../../agent-core/runtime/AgentPlugin';
import { AgentScope } from '../../agent-core/runtime/AgentScope';
import { AgentRuntimeSpec, RuntimeTool, RuntimeToolResult, RuntimeToolContext } from '../../agent-core/runtime/AgentRuntimeTypes';
import { ModelToolDefinition } from '../../agent-core/ports/AgentPorts';
import { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';
import { saveTripSignal } from './TripSignalWriter';

const TRAVEL_SYSTEM_PROMPT: string =
  '你是「懂你 Life」的旅游助手，负责旅行计划、行程安排和旅途中的动态协助。\n' +
  '确定行程后必须调用 save_trip 保存。禁止预订、下单、支付，不得索要银行卡信息。用简洁中文回答。';

interface SaveTripArgs { destination?: string; start_date?: string; end_date?: string; }
interface TripProperties { destination: TripSchemaProperty; start_date: TripSchemaProperty; end_date: TripSchemaProperty; }
interface SaveTripSchema { type: string; properties: TripProperties; required: string[]; additionalProperties: boolean; }
interface TripSchemaProperty { type: string; }
interface TripResultPayload { ok: boolean; id?: string; error?: string; }

function saveTripTool(): RuntimeTool {
  let destinationProperty: TripSchemaProperty = { type: 'string' };
  let startProperty: TripSchemaProperty = { type: 'string' };
  let endProperty: TripSchemaProperty = { type: 'string' };
  let properties: TripProperties = { destination: destinationProperty,
    start_date: startProperty, end_date: endProperty };
  let schema: SaveTripSchema = { type: 'object', properties: properties,
    required: ['destination', 'start_date'], additionalProperties: false };
  return {
    definition: { name: 'save_trip', description: '保存已确定的目的地和日期行程。', parameters: schema as Object } as ModelToolDefinition,
    execute: async (_callId: string, argumentsText: string, token: CancellationToken,
      context?: RuntimeToolContext): Promise<RuntimeToolResult> => {
      token.throwIfCancelled();
      let args = parseJsonCompat<SaveTripArgs>(argumentsText.trim().length === 0 ? '{}' : argumentsText.trim());
      if (context === undefined) return { content: '缺少运行上下文', success: false, terminal: true };
      try {
        let id = await saveTripSignal(context.filesDir, args.destination === undefined ? '' : args.destination,
          args.start_date === undefined ? '' : args.start_date, args.end_date === undefined ? '' : args.end_date);
        let payload: TripResultPayload = { ok: true, id: id };
        return { content: stringifyJsonCompat(payload as Object), success: true, terminal: false };
      } catch (error) {
        let payload: TripResultPayload = { ok: false, error: (error as Error).message };
        return { content: stringifyJsonCompat(payload as Object), success: false, terminal: false };
      }
    }
  };
}

class TravelService implements AgentService {
  readonly agentId: string = 'travel';
}

const TRAVEL_MANIFEST: AgentModuleManifest = {
  id: 'travel',
  version: '1.0.0',
  displayName: '旅游助手',
  description: '制定旅行计划、安排逐日行程、旅途中动态调整建议；不执行预订、下单和支付。',
  apiVersion: 1,
  uiMode: 'hybrid',
  capabilities: ['chat', 'memory', 'travel-domain', 'calendar-signal']
};

export class TravelAgentModule implements AgentModule {
  readonly manifest: AgentModuleManifest = TRAVEL_MANIFEST;

  createSpec(_scope: AgentScope): AgentRuntimeSpec {
    return {
      systemPrompt: TRAVEL_SYSTEM_PROMPT,
      model: 'configured-planner',
      maxTokens: 4096,
      temperature: 0,
      maxIterations: 10,
      stream: false,
      tools: [saveTripTool()],
      plugins: []
    };
  }

  createPlugins(_scope: AgentScope): AgentPlugin[] {
    return [];
  }

  createService(_scope: AgentScope): AgentService {
    return new TravelService();
  }

  createUiDescriptor(): AgentUiDescriptor {
    return {
      routeName: 'agents/travel',
      iconResource: 'travel',
      entryType: 'TravelAgentPage'
    };
  }
}
