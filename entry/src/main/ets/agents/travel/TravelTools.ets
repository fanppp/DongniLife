import { RuntimeTool, RuntimeToolContext, RuntimeToolResult } from '../../agent-core/runtime/AgentRuntimeTypes';
import { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import { ModelToolDefinition } from '../../agent-core/ports/AgentPorts';
import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';
import { TravelPlanningBridge } from '../../adapters/agent/TravelPlanningBridge';
import type { BookingState } from '../../domain/travel/TravelPlaceFacts';
import type { TravelAction, TravelCardActionView, TravelCardView, TravelIntent, TravelPlanningService,
  TravelPreferenceStatement, TravelSession, TravelView } from '../../domain/travel/TravelPlanningService';
import type { BriefHotel, BriefJourneyTime, BriefChanges, BriefCityInput, BriefDayWindow, BriefFixedItem, BriefPlaceSuggestion, BriefTransfer } from '../../domain/travel/PlanningBrief';
// 旅游 Agent 的工具（设计 §2、§3）：模型只负责理解意图、给出目标和字段变更，
// 账号、对象归属、版本与任务状态都由规划服务核验。工具把服务返回的视图压缩成模型易读的结果，
// 确认卡由服务生成，模型原样输出即可。

const SERVICE_UNAVAILABLE_MESSAGE: string = '旅游规划服务尚未初始化，请稍后重试';
const CARD_BLOCK_PREFIX: string = '```card\n';
const CARD_BLOCK_SUFFIX: string = '\n```';

/** 参数的 JSON Schema 片段。 */
interface TravelSchema {
  type: string;
  description?: string;
  properties?: Record<string, TravelSchema>;
  required?: string[];
  items?: TravelSchema;
  enum?: string[];
  additionalProperties?: boolean;
}

// —— 模型给出的参数（下划线风格）——

interface TravelHotelArgs { city?: string; name?: string; address?: string; check_in?: string; check_out?: string; }
interface TravelCityArgs { city?: string; days?: number; start_date?: string; end_date?: string; }
interface TravelMustVisitArgs { id?: string; name?: string; city?: string; day_index?: number; start_time?: string;
  duration_minutes?: number; kind?: string; booking_state?: BookingState; }
interface TravelRestArgs { start_time: string; end_time: string; }
interface TravelDayWindowArgs { day_index?: number; start_time?: string; end_time?: string; }
interface TravelSuggestionArgs { name?: string; city?: string; topic?: string; duration_minutes?: number; }
interface TravelTransferArgs { from_city?: string; to_city?: string; day_index?: number; start_time?: string;
  duration_minutes?: number; mode?: string; }
/** 需求的字段变更：省略表示不变，写 null 表示清除，其余表示设置。 */
interface TravelBriefArgs {
  referenced?: boolean;
  mention?: string;
  travel_date?: string;
  companion?: string;
  decisions?: string[];
  pending?: string[];
  adjustment?: 'delay' | 'reduce' | 'undo';
  reported_date?: string;
  reported_time?: string;
  current_location?: string;
  reason?: string;
  step_id?: string;
  arrival?: BriefJourneyTime | null;
  departure?: BriefJourneyTime | null;
  hotels?: TravelHotelArgs[] | null;
  create_new?: boolean;
  start_when_ready?: boolean;
  brief_id?: string;
  plan_id?: string;
  expected_version?: number;
  title?: string | null;
  cities?: TravelCityArgs[] | null;
  start_date?: string | null;
  end_date?: string | null;
  duration_days?: number | null;
  budget_cny?: number | null;
  daily_walk_limit_meters?: number | null;
  rest_window?: TravelRestArgs | null;
  interests?: string[] | null;
  must_visit?: TravelMustVisitArgs[] | null;
  remove_must_visit?: string[] | null;
  avoid?: string[] | null;
  pace?: string | null;
  transport?: string | null;
  window_start?: string | null;
  window_end?: string | null;
  day_windows?: TravelDayWindowArgs[] | null;
  companions?: string | null;
  suggestions?: TravelSuggestionArgs[] | null;
  transfers?: TravelTransferArgs[] | null;
}
interface TravelTargetArgs { travel_date?: string; companion?: string; target_id?: string; referenced?: boolean; mention?: string; expected_version?: number; }
interface TravelProgressArgs { travel_date?: string; companion?: string; task_id?: string; referenced?: boolean; mention?: string; after_sequence?: number; }
interface TravelConfirmArgs { brief_id?: string; expected_version?: number; }
interface TravelPlaceArgs { city?: string; keyword?: string; }
interface TravelRememberArgs { key?: string; value?: string; text?: string; corrected?: boolean;
  expected_memory_id?: string; expected_revision?: number; }
interface TravelForgetArgs { memory_id?: string; }

// —— 返回给模型的结果 ——

interface TravelMustVisitPayload {
  id: string;
  name: string;
  city: string;
  day_index?: number;
}

interface TravelToolPayload {
  ok: boolean;
  action: string;
  message: string;
  brief_id?: string;
  version?: number;
  /** 需求里已有的必去地点；修改或删除其中一条时带上它的编号。 */
  must_visit?: TravelMustVisitPayload[];
  task_id?: string;
  task_state?: string;
  task_phase?: string;
  task_attempt?: number;
  waiting_for?: string[];
  plan_id?: string;
  plan_revision?: number;
  plan_status?: string;
  card_block?: string;
  plan_text?: string[];
  options?: string[];
  places?: string[];
  weather?: string[];
}

// —— Schema 构造 ——

function textSchema(description: string): TravelSchema {
  const schema: TravelSchema = { type: 'string', description: description };
  return schema;
}

function numberSchema(description: string): TravelSchema {
  const schema: TravelSchema = { type: 'number', description: description };
  return schema;
}

function booleanSchema(description: string): TravelSchema {
  const schema: TravelSchema = { type: 'boolean', description: description };
  return schema;
}

function listSchema(description: string, items: TravelSchema): TravelSchema {
  const schema: TravelSchema = { type: 'array', description: description, items: items };
  return schema;
}

function objectSchema(description: string, properties: Record<string, TravelSchema>, required: string[]): TravelSchema {
  const schema: TravelSchema = { type: 'object', description: description, properties: properties, required: required,
    additionalProperties: false };
  return schema;
}

function stringListSchema(description: string): TravelSchema {
  return listSchema(description, textSchema(''));
}

function citySchema(): TravelSchema {
  const properties: Record<string, TravelSchema> = {};
  properties['city'] = textSchema('城市名称');
  properties['days'] = numberSchema('在该城市停留的天数');
  properties['start_date'] = textSchema('直接给出该城市的日期时填写，YYYY-MM-DD');
  properties['end_date'] = textSchema('直接给出该城市的日期时填写，YYYY-MM-DD');
  return objectSchema('行程中的一段城市停留', properties, ['city']);
}

function mustVisitSchema(): TravelSchema {
  const properties: Record<string, TravelSchema> = {};
  properties['id'] = textSchema('已有必去点的编号；修改已有地点时带上');
  properties['name'] = textSchema('地点名称');
  properties['city'] = textSchema('所在城市');
  properties['day_index'] = numberSchema('第几天去，从 1 开始；不限日期时省略');
  properties['start_time'] = textSchema('必须在几点开始，HH:mm；不限时间时省略');
  properties['duration_minutes'] = numberSchema('预计停留分钟数');
  properties['kind'] = textSchema('visit 或 reservation');
  properties['booking_state'] = { type: 'string', enum: ['unknown', 'required', 'confirmed', 'unavailable'],
    description: '预约状态，未知、需预约、用户明确说已预订、已知不可用。不得推测已预订' };
  return objectSchema('必去点', properties, ['name']);
}

function dayWindowSchema(): TravelSchema {
  const properties: Record<string, TravelSchema> = {};
  properties['day_index'] = numberSchema('第几天，从 1 开始');
  properties['start_time'] = textSchema('这天几点出门，HH:mm');
  properties['end_time'] = textSchema('这天几点结束，HH:mm');
  return objectSchema('某一天的活动时间', properties, ['day_index', 'start_time', 'end_time']);
}

function suggestionSchema(): TravelSchema {
  const properties: Record<string, TravelSchema> = {};
  properties['name'] = textSchema('地点名称');
  properties['city'] = textSchema('所在城市');
  properties['topic'] = textSchema('主题，例如美食、博物馆');
  properties['duration_minutes'] = numberSchema('建议停留分钟数');
  return objectSchema('建议地点', properties, ['name', 'city']);
}

function transferSchema(): TravelSchema {
  const properties: Record<string, TravelSchema> = {};
  properties['from_city'] = textSchema('出发城市');
  properties['to_city'] = textSchema('到达城市');
  properties['day_index'] = numberSchema('第几天换城，从 1 开始');
  properties['start_time'] = textSchema('出发时间，HH:mm；用户没有说明时省略');
  properties['duration_minutes'] = numberSchema('路上耗时分钟数');
  properties['mode'] = textSchema('交通方式，例如高铁、飞机');
  return objectSchema('用户确定的跨城交通', properties, ['from_city', 'to_city', 'day_index']);
}

function addTravelHints(properties: Record<string, TravelSchema>): void {
  properties['referenced'] = booleanSchema('是否指代之前的旅行。模糊指代也填 true');
  properties['mention'] = textSchema('明确提到的原目的地城市或原攻略名称，不填新目的地');
  properties['travel_date'] = textSchema('指代原行程中的日期 YYYY-MM-DD，不填调整后的日期');
  properties['companion'] = textSchema('用于查找原行程的同行人，例如父母');
}

function briefChangeProperties(): Record<string, TravelSchema> {
  const properties: Record<string, TravelSchema> = {};
  addTravelHints(properties);
  properties['decisions'] = stringListSchema('本次旅行已确定的事项或预订，传完整列表');
  properties['pending'] = stringListSchema('本次旅行尚未完成的待办，传完整列表，完成全部传空数组');
  properties['title'] = textSchema('这次行程的名称');
  const journey: Record<string, TravelSchema> = {};
  journey['clock'] = textSchema('当地时间 HH:mm');
  journey['station'] = textSchema('已知车站或机场名称');
  journey['direct'] = booleanSchema('明确直接前往景点或返程站点，不途经酒店时填 true');
  journey['luggageMinutes'] = numberSchema('用户指定在酒店寄存（抵达）或取回（返程）行李的分钟数');
  journey['bufferMinutes'] = numberSchema('用户指定出站或候乘的分钟数，至少保留默认时长');
  journey['mode'] = textSchema('train 火车、flight 飞机或 drive 自驾');
  properties['arrival'] = objectSchema('首日抵达目的城市的时刻', journey, ['clock']);
  properties['departure'] = objectSchema('末日返程出发时刻', journey, ['clock']);
  const hotel: Record<string, TravelSchema> = {};
  hotel['city'] = textSchema('城市');
  hotel['name'] = textSchema('用户给出的酒店、民宿或住宿地点名');
  hotel['address'] = textSchema('用户给出的住宿地址');
  hotel['check_in'] = textSchema('入住日期 YYYY-MM-DD');
  hotel['check_out'] = textSchema('退房日期 YYYY-MM-DD');
  properties['hotels'] = listSchema('住宿列表，提供时替换原列表。只知道名称或地址也可填写。单城且只有一处住宿时，省略日期按行程覆盖',
    objectSchema('住宿', hotel, []));
  properties['cities'] = listSchema('要去的城市，按先后顺序', citySchema());
  properties['start_date'] = textSchema('出发日期，YYYY-MM-DD；写 null 表示清除');
  properties['end_date'] = textSchema('返程日期，YYYY-MM-DD；写 null 表示清除');
  properties['duration_days'] = numberSchema('行程总天数；只知道玩几天时用它推算返程日');
  properties['budget_cny'] = numberSchema('预算，单位元；写 null 表示清除');
  properties['daily_walk_limit_meters'] = numberSchema('用户指定每天景点间步行上限（米），不含景区内部');
  const rest: Record<string, TravelSchema> = {};
  rest['start_time'] = textSchema('休息开始 HH:mm');
  rest['end_time'] = textSchema('休息结束 HH:mm');
  properties['rest_window'] = objectSchema('每天固定休息时段', rest, ['start_time', 'end_time']);
  properties['interests'] = stringListSchema('兴趣主题');
  properties['must_visit'] = listSchema('必去地点；按编号匹配已有地点并整体替换', mustVisitSchema());
  properties['remove_must_visit'] = stringListSchema('要删除的必去点编号');
  properties['avoid'] = stringListSchema('不想去的地方或类型');
  properties['pace'] = textSchema('节奏：relaxed、balanced 或 packed');
  properties['transport'] = textSchema('市内交通：walk、public、taxi、drive 或 mixed');
  properties['window_start'] = textSchema('每天几点出门，HH:mm');
  properties['window_end'] = textSchema('每天几点结束，HH:mm');
  properties['day_windows'] = listSchema('某几天不同的活动时间', dayWindowSchema());
  properties['companions'] = textSchema('同行人');
  properties['suggestions'] = listSchema('建议加入的地点，排得下才会安排', suggestionSchema());
  properties['transfers'] = listSchema('用户已经确定的跨城交通', transferSchema());
  return properties;
}

// —— 参数到领域变更的转换 ——

function optionalText(value: string | null | undefined): string | null | undefined {
  if (value === undefined) return undefined;
  return value === null ? null : value;
}

function optionalNumber(value: number | null | undefined): number | null | undefined {
  if (value === undefined) return undefined;
  return value === null ? null : value;
}

function citiesOf(cities: TravelCityArgs[] | null | undefined): BriefCityInput[] | null | undefined {
  if (cities === undefined) return undefined;
  if (cities === null) return null;
  const inputs: BriefCityInput[] = [];
  cities.forEach((item: TravelCityArgs): void => {
    const input: BriefCityInput = { city: item.city ?? '' };
    if (item.days !== undefined) input.days = item.days;
    if (item.start_date !== undefined && item.end_date !== undefined) {
      input.startDate = item.start_date;
      input.endDate = item.end_date;
    }
    inputs.push(input);
  });
  return inputs;
}

function mustVisitOf(items: TravelMustVisitArgs[] | null | undefined): BriefFixedItem[] | null | undefined {
  if (items === undefined) return undefined;
  if (items === null) return null;
  const fixed: BriefFixedItem[] = [];
  items.forEach((item: TravelMustVisitArgs): void => {
    const entry: BriefFixedItem = { id: item.id ?? '', kind: item.kind ?? 'visit', name: item.name ?? '', city: item.city ?? '' };
    if (item.day_index !== undefined) entry.dayIndex = item.day_index;
    if (item.start_time !== undefined) entry.startTime = item.start_time;
    if (item.duration_minutes !== undefined) entry.durationMinutes = item.duration_minutes;
    if (item.booking_state !== undefined) entry.bookingState = item.booking_state;
    fixed.push(entry);
  });
  return fixed;
}

function dayWindowsOf(items: TravelDayWindowArgs[] | null | undefined): BriefDayWindow[] | null | undefined {
  if (items === undefined) return undefined;
  if (items === null) return null;
  const windows: BriefDayWindow[] = [];
  items.forEach((item: TravelDayWindowArgs): void => {
    windows.push({ dayIndex: item.day_index ?? 0, startTime: item.start_time ?? '', endTime: item.end_time ?? '' });
  });
  return windows;
}

function suggestionsOf(items: TravelSuggestionArgs[] | null | undefined): BriefPlaceSuggestion[] | null | undefined {
  if (items === undefined) return undefined;
  if (items === null) return null;
  const suggestions: BriefPlaceSuggestion[] = [];
  items.forEach((item: TravelSuggestionArgs): void => {
    const suggestion: BriefPlaceSuggestion = { name: item.name ?? '', city: item.city ?? '' };
    if (item.topic !== undefined) suggestion.topic = item.topic;
    if (item.duration_minutes !== undefined) suggestion.durationMinutes = item.duration_minutes;
    suggestions.push(suggestion);
  });
  return suggestions;
}

function transfersOf(items: TravelTransferArgs[] | null | undefined): BriefTransfer[] | null | undefined {
  if (items === undefined) return undefined;
  if (items === null) return null;
  const transfers: BriefTransfer[] = [];
  items.forEach((item: TravelTransferArgs): void => {
    const transfer: BriefTransfer = { fromCity: item.from_city ?? '', toCity: item.to_city ?? '', dayIndex: item.day_index ?? 0 };
    if (item.start_time !== undefined) transfer.startTime = item.start_time;
    if (item.duration_minutes !== undefined) transfer.durationMinutes = item.duration_minutes;
    if (item.mode !== undefined) transfer.mode = item.mode;
    transfers.push(transfer);
  });
  return transfers;
}

function changesOf(args: TravelBriefArgs): BriefChanges {
  const changes: BriefChanges = {};
  if (args.arrival !== undefined) changes.arrival = args.arrival;
  if (args.departure !== undefined) changes.departure = args.departure;
  if (args.hotels !== undefined) {
    changes.hotels = args.hotels === null ? null : args.hotels.map((hotel: TravelHotelArgs): BriefHotel => ({
      city: hotel.city ?? '', name: hotel.name ?? '', address: hotel.address,
      checkIn: hotel.check_in ?? '', checkOut: hotel.check_out ?? '' }));
  }
  if (args.title !== undefined) changes.title = args.title;
  if (args.cities !== undefined) changes.cities = citiesOf(args.cities);
  if (args.start_date !== undefined) changes.startDate = args.start_date;
  if (args.end_date !== undefined) changes.endDate = args.end_date;
  if (args.duration_days !== undefined) changes.durationDays = args.duration_days;
  if (args.budget_cny !== undefined) changes.budgetCny = args.budget_cny;
  if (args.daily_walk_limit_meters !== undefined) changes.dailyWalkLimitMeters = args.daily_walk_limit_meters;
  if (args.rest_window !== undefined) changes.restWindow = args.rest_window === null ? null :
    { startTime: args.rest_window.start_time, endTime: args.rest_window.end_time };
  if (args.decisions !== undefined) changes.decisions = args.decisions;
  if (args.pending !== undefined) changes.pending = args.pending;
  if (args.interests !== undefined) changes.interests = args.interests;
  if (args.must_visit !== undefined) changes.mustVisit = mustVisitOf(args.must_visit);
  if (args.remove_must_visit !== undefined) changes.removeMustVisit = args.remove_must_visit;
  if (args.avoid !== undefined) changes.avoid = args.avoid;
  if (args.pace !== undefined) changes.pace = args.pace;
  if (args.transport !== undefined) changes.transport = args.transport;
  if (args.window_start !== undefined) changes.windowStart = args.window_start;
  if (args.window_end !== undefined) changes.windowEnd = args.window_end;
  if (args.day_windows !== undefined) changes.dayWindows = dayWindowsOf(args.day_windows);
  if (args.companions !== undefined) changes.companions = args.companions;
  if (args.suggestions !== undefined) changes.suggestions = suggestionsOf(args.suggestions);
  if (args.transfers !== undefined) changes.transfers = transfersOf(args.transfers);
  return changes;
}

// —— 视图到结果的转换 ——

interface TravelCardProbe { title: string; text: string; actions: TravelCardActionView[]; }

export function cardBlockOf(card: TravelCardView): string {
  const probe: TravelCardProbe = { title: card.title, text: card.text, actions: card.actions };
  return CARD_BLOCK_PREFIX + stringifyJsonCompat(probe as Object) + CARD_BLOCK_SUFFIX;
}

function payloadOf(view: TravelView): TravelToolPayload {
  const payload: TravelToolPayload = { ok: view.ok, action: view.action, message: view.message };
  if (view.brief !== undefined) {
    payload.brief_id = view.brief.id;
    payload.version = view.brief.version;
    if ((view.brief.mustVisit?.length ?? 0) > 0) {
      payload.must_visit = view.brief.mustVisit.map((item: BriefFixedItem): TravelMustVisitPayload => {
        const entry: TravelMustVisitPayload = { id: item.id, name: item.name, city: item.city };
        if (item.dayIndex !== undefined) entry.day_index = item.dayIndex;
        return entry;
      });
    }
  }
  if (view.task !== undefined) {
    payload.task_id = view.task.taskId;
    payload.task_state = view.task.state;
    payload.task_phase = view.task.phase;
    payload.task_attempt = view.task.attempt;
    if (view.task.waitingFor.length > 0) {
      payload.waiting_for = view.task.waitingFor.map((item): string => item.message);
    }
  }
  if (view.plan !== undefined) {
    payload.plan_id = view.plan.id;
    payload.plan_revision = view.plan.revision;
    payload.plan_status = view.plan.status;
  }
  if (view.planText !== undefined) payload.plan_text = view.planText;
  if (view.card !== undefined && view.card.actions.length > 0) payload.card_block = cardBlockOf(view.card);
  if (view.options !== undefined) {
    payload.options = view.options.map((item): string => item.kind + ' ' + item.id + '：' + item.title);
  }
  if (view.places !== undefined) {
    payload.places = view.places.map((item): string => item.name + '，' + item.address);
  }
  if (view.weather !== undefined) {
    payload.weather = view.weather.map((item): string => item.date + ' ' + item.text);
  }
  return payload;
}

function failure(message: string): RuntimeToolResult {
  const payload: TravelToolPayload = { ok: false, action: 'error', message: message };
  return { content: stringifyJsonCompat(payload as Object), success: false, terminal: false };
}

function resultOf(view: TravelView): RuntimeToolResult {
  return { content: stringifyJsonCompat(payloadOf(view) as Object), success: view.ok, terminal: false };
}

/** 组合根注入的规划服务；没有注入时退回到进程内登记的那一份。 */
let injectedService: TravelPlanningService | undefined = undefined;

/** 所有工具共用的执行外壳：取得规划服务、恢复遗留任务，并把异常转成可读的失败结果。 */
async function runTravelTool(context: RuntimeToolContext | undefined,
  work: (service: TravelPlanningService, session: TravelSession) => Promise<TravelView>): Promise<RuntimeToolResult> {
  const service = injectedService ?? TravelPlanningBridge.current();
  if (service === null || service === undefined) return failure(SERVICE_UNAVAILABLE_MESSAGE);
  TravelPlanningBridge.ensureRecovered();
  try {
    return resultOf(await work(service, { sessionId: context?.sessionId ?? '' }));
  } catch (error) {
    return failure((error as Error).message);
  }
}

function toolDefinition(name: string, description: string, properties: Record<string, TravelSchema>,
  required: string[]): ModelToolDefinition {
  const definition: ModelToolDefinition = { name: name, description: description,
    parameters: objectSchema(description, properties, required) as Object };
  return definition;
}

function toolOf(definition: ModelToolDefinition,
  work: (service: TravelPlanningService, session: TravelSession, argumentsText: string) => Promise<TravelView>): RuntimeTool {
  const tool: RuntimeTool = {
    definition: definition,
    execute: async (_callId: string, argumentsText: string, token: CancellationToken,
      context?: RuntimeToolContext): Promise<RuntimeToolResult> => {
      token.throwIfCancelled();
      const text = argumentsText.trim().length === 0 ? '{}' : argumentsText.trim();
      return runTravelTool(context, (service: TravelPlanningService, session: TravelSession): Promise<TravelView> =>
        work(service, session, text));
    }
  };
  return tool;
}

function targetProperties(): Record<string, TravelSchema> {
  const properties: Record<string, TravelSchema> = {};
  properties['target_id'] = textSchema('用户明确提到的需求、攻略或任务编号；没有时省略');
  addTravelHints(properties);
  properties['expected_version'] = numberSchema('用户看到的版本号；不知道时省略');
  return properties;
}

function intentOf(args: TravelTargetArgs, action: TravelAction): TravelIntent {
  return { action: action, targetId: args.target_id, travelDate: args.travel_date, companion: args.companion, referenced: args.referenced, mention: args.mention,
    expectedVersion: args.expected_version };
}

// —— 工具 ——

function saveTravelBriefTool(): RuntimeTool {
  const properties = briefChangeProperties();
  properties['start_when_ready'] = booleanSchema('用户请求做攻略时设为 true，关键信息齐全就直接开始');
  properties['create_new'] = booleanSchema('用户说新建、再做一份、另一个攻略或发起独立旅行时为 true，即使城市和日期相同。补充当前行程才省略');
  properties['brief_id'] = textSchema('要更新的需求编号；省略时更新本会话最近的需求');
  properties['expected_version'] = numberSchema('要更新的需求版本号；省略时使用最新版本');
  const tool = toolOf(toolDefinition('save_travel_brief',
    '新建或更新旅行需求（目的地、日期、城市停留、预算、必去点、活动时间、节奏等）。用户提出或修改旅行计划时调用；' +
    '一次可同时提交多项相关修改。返回 ask 时只追问 missing 的一项，返回 confirm 时需求已齐全。',
    properties, []), async (service: TravelPlanningService, session: TravelSession, text: string): Promise<TravelView> => {
    const args = parseJsonCompat<TravelBriefArgs>(text);
    const changes = changesOf(args);
    let action: TravelAction = 'update';
    if (args.create_new === true) action = 'create';
    const intent: TravelIntent = { action: action, targetId: args.brief_id,
      expectedVersion: args.expected_version, changes: changes };
    if (args.travel_date) intent.travelDate = args.travel_date;
    if (args.companion) intent.companion = args.companion;
    if (args.referenced !== undefined) intent.referenced = args.referenced;
    if (args.mention) intent.mention = args.mention;
    if (args.start_when_ready === true) intent.startWhenReady = true;
    return service.resolveTravelIntent(intent, session);
  });
  return tool;
}

function confirmTravelBriefTool(): RuntimeTool {
  const properties: Record<string, TravelSchema> = {};
  properties['brief_id'] = textSchema('确认卡上的需求编号；用户直接说“确认”“开始规划”时省略');
  properties['expected_version'] = numberSchema('确认卡上的版本号；省略时使用本会话最近展示的版本');
  const tool = toolOf(toolDefinition('confirm_travel_brief',
    '确认旅行需求并开始规划攻略。用户点击“开始规划”或明确说确认、开始规划时调用；重复调用返回同一个规划任务。',
    properties, []), async (service: TravelPlanningService, session: TravelSession, text: string): Promise<TravelView> => {
    const args = parseJsonCompat<TravelConfirmArgs>(text);
    return service.confirmBrief(args.brief_id ?? '', args.expected_version ?? null, session);
  });
  return tool;
}

function readTravelTaskTool(): RuntimeTool {
  const properties: Record<string, TravelSchema> = {};
  properties['task_id'] = textSchema('规划任务编号；省略时查看最近的任务');
  addTravelHints(properties);
  properties['after_sequence'] = numberSchema('只返回这个序号之后的事件；省略时返回全部');
  const tool = toolOf(toolDefinition('read_travel_task',
    '查看攻略规划的进度和结果（排队、查地点与天气、估算路线、排程、检查、完成或失败）。用户问“到哪了”“好了吗”时调用。',
    properties, []), async (service: TravelPlanningService, session: TravelSession, text: string): Promise<TravelView> => {
    const args = parseJsonCompat<TravelProgressArgs>(text);
    if ((args.task_id ?? '').length > 0) {
      return service.readTravelTask(args.task_id ?? '', args.after_sequence ?? 0, session);
    }
    const intent: TravelIntent = { action: 'progress', targetId: args.task_id, referenced: args.referenced, mention: args.mention };
    if (args.travel_date) intent.travelDate = args.travel_date;
    if (args.companion) intent.companion = args.companion;
    return service.resolveTravelIntent(intent, session);
  });
  return tool;
}

function cancelTravelTaskTool(): RuntimeTool {
  const tool = toolOf(toolDefinition('cancel_travel_task', '取消一次正在进行的攻略规划。用户说取消规划、不规划了时调用。',
    targetProperties(), []), async (service: TravelPlanningService, session: TravelSession, text: string): Promise<TravelView> =>
    service.resolveTravelIntent(intentOf(parseJsonCompat<TravelTargetArgs>(text), 'cancel'), session));
  return tool;
}

function retryTravelTaskTool(): RuntimeTool {
  const tool = toolOf(toolDefinition('retry_travel_task', '重试一次失败的攻略规划，会创建新的尝试并保留之前的记录。',
    targetProperties(), []), async (service: TravelPlanningService, session: TravelSession, text: string): Promise<TravelView> =>
    service.resolveTravelIntent(intentOf(parseJsonCompat<TravelTargetArgs>(text), 'retry'), session));
  return tool;
}

function openTravelTargetTool(): RuntimeTool {
  const tool = toolOf(toolDefinition('open_travel_target',
    '打开一份已有的旅行需求、攻略或规划任务。用户说“打开我的攻略”“刚才那份”“我的成都攻略”时调用；' +
    '有多份符合时会返回 options 让用户选择。', targetProperties(), []),
    async (service: TravelPlanningService, session: TravelSession, text: string): Promise<TravelView> =>
      service.resolveTravelIntent(intentOf(parseJsonCompat<TravelTargetArgs>(text), 'open'), session));
  return tool;
}

function reviseTripPlanTool(): RuntimeTool {
  const properties = briefChangeProperties();
  properties['adjustment'] = textSchema('行中少去一站用 reduce，迟到重排用 delay，撤回上一版用 undo。仅生成预览');
  properties['reported_date'] = textSchema('用户报告日期 YYYY-MM-DD，默认今天');
  properties['reported_time'] = textSchema('用户报告的当前时间 HH:mm，默认现在');
  properties['current_location'] = textSchema('用户明确告知的当前位置，不推测');
  properties['reason'] = textSchema('用户说明的调整原因');
  properties['step_id'] = textSchema('指定要删减的活动编号');
  properties['plan_id'] = textSchema('要调整的攻略编号；省略时调整本会话最近的攻略');
  properties['expected_version'] = numberSchema('用户看到的攻略版本号');
  const tool = toolOf(toolDefinition('revise_trip_plan',
    '调整一份已经生成的攻略：修改日期、城市、预算、固定时间或某一天的安排，会生成修订草稿供用户确认，原版本在确认前继续可用；' +
    '只修改标题时直接保存。攻略生成后用户提出的修改用它，而不是 save_travel_brief。', properties, []),
    async (service: TravelPlanningService, session: TravelSession, text: string): Promise<TravelView> => {
      const args = parseJsonCompat<TravelBriefArgs>(text);
      const intent: TravelIntent = { action: 'revise', targetId: args.plan_id,
        travelDate: args.travel_date, companion: args.companion, referenced: args.referenced, mention: args.mention, expectedVersion: args.expected_version,
        changes: changesOf(args) };
      if (args.adjustment) intent.adjustment = { action: args.adjustment, date: args.reported_date,
        time: args.reported_time, location: args.current_location, stepId: args.step_id, reason: args.reason };
      return service.resolveTravelIntent(intent, session);
    });
  return tool;
}

function publishTripPlanTool(): RuntimeTool {
  const tool = toolOf(toolDefinition('publish_trip_plan', '确认攻略草稿或修订草稿生效。用户点击“确认攻略”或说这份攻略可以时调用。',
    targetProperties(), []), async (service: TravelPlanningService, session: TravelSession, text: string): Promise<TravelView> =>
    service.resolveTravelIntent(intentOf(parseJsonCompat<TravelTargetArgs>(text), 'publish'), session));
  return tool;
}

function searchTravelPlacesTool(): RuntimeTool {
  const properties: Record<string, TravelSchema> = {};
  properties['city'] = textSchema('城市名称');
  properties['keyword'] = textSchema('地点名称或主题');
  const tool = toolOf(toolDefinition('search_travel_places', '按城市在高德地图上核实地点是否存在、叫什么名字、在哪里。',
    properties, ['city', 'keyword']), async (service: TravelPlanningService, _session: TravelSession, text: string): Promise<TravelView> => {
    const args = parseJsonCompat<TravelPlaceArgs>(text);
    return service.lookupPlaces(args.city ?? '', args.keyword ?? '');
  });
  return tool;
}

function travelWeatherTool(): RuntimeTool {
  const properties: Record<string, TravelSchema> = {};
  properties['city'] = textSchema('城市名称');
  const tool = toolOf(toolDefinition('travel_weather', '查询某个城市未来几天的天气预报。', properties, ['city']),
    async (service: TravelPlanningService, _session: TravelSession, text: string): Promise<TravelView> =>
      service.lookupWeather(parseJsonCompat<TravelPlaceArgs>(text).city ?? ''));
  return tool;
}

function readTravelPreferencesTool(): RuntimeTool {
  const properties: Record<string, TravelSchema> = {};
  const tool = toolOf(toolDefinition('read_travel_preferences', '查看用户已确认的长期旅行偏好。', properties, []),
    async (service: TravelPlanningService, session: TravelSession, _text: string): Promise<TravelView> =>
      service.readPreferences(session));
  return tool;
}

function rememberTravelPreferenceTool(): RuntimeTool {
  const properties: Record<string, TravelSchema> = {};
  properties['key'] = textSchema('偏好键：activity_start、activity_end、pace、transport、interests 或 avoid。多个兴趣、饮食喜好或忌口用顿号分开');
  properties['value'] = textSchema('偏好取值：时间为 HH:mm，节奏为 relaxed、balanced 或 packed，交通为 walk、public、taxi 或 mixed');
  properties['text'] = textSchema('用一句话写出这个偏好，给用户看');
  properties['corrected'] = booleanSchema('是否在纠正已有偏好');
  properties['expected_memory_id'] = textSchema('纠正时对应的原偏好编号');
  properties['expected_revision'] = numberSchema('纠正时原偏好的版本号');
  const tool = toolOf(toolDefinition('remember_travel_preference',
    '用户明确要求长期记住旅行偏好时调用，例如“以后旅行都十点出门，帮我记住”。只针对这一次的调整不要用它。',
    properties, ['key', 'value', 'text']), async (service: TravelPlanningService, session: TravelSession, text: string): Promise<TravelView> => {
    const args = parseJsonCompat<TravelRememberArgs>(text);
    const statement: TravelPreferenceStatement = { key: args.key ?? '', value: args.value ?? '', text: args.text ?? '',
      corrected: args.corrected === true };
    if ((args.expected_memory_id ?? '').length > 0) {
      const checked = await service.correctPreference(statement, args.expected_memory_id ?? '', args.expected_revision ?? 0, session);
      if (!checked.ok) return checked;
    }
    return service.rememberPreference(statement, session);
  });
  return tool;
}

function forgetTravelPreferenceTool(): RuntimeTool {
  const properties: Record<string, TravelSchema> = {};
  properties['memory_id'] = textSchema('要忘记的偏好编号，来自 read_travel_preferences 的结果');
  const tool = toolOf(toolDefinition('forget_travel_preference', '用户要求忘记某条长期旅行偏好时调用。', properties, ['memory_id']),
    async (service: TravelPlanningService, session: TravelSession, text: string): Promise<TravelView> =>
      service.forgetPreference(parseJsonCompat<TravelForgetArgs>(text).memory_id ?? '', session));
  return tool;
}

/** 旅游 Agent 的全部工具；规划服务由组合根注入。 */
export function createTravelTools(travelPlanning?: TravelPlanningService): RuntimeTool[] {
  injectedService = travelPlanning;
  return [saveTravelBriefTool(), confirmTravelBriefTool(), readTravelTaskTool(), cancelTravelTaskTool(), retryTravelTaskTool(),
    openTravelTargetTool(), reviseTripPlanTool(), publishTripPlanTool(), searchTravelPlacesTool(), travelWeatherTool(),
    readTravelPreferencesTool(), rememberTravelPreferenceTool(), forgetTravelPreferenceTool()];
}
