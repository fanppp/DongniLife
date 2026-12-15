import type { ChatTool, ChatToolExecutionContext } from '../../utils/ChatToolRegistry';
import type { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import type { MealDraft, MealFood, MealRecord, MealDaySummary } from '../../domain/health/MealModels';
import { foodNutrients, localMealDate, mealAdvice, summarizeMeals } from '../../domain/health/MealModels';
import type { MealFoodNutritionUpdate } from '../../services/health/MealRecordStore';
import { inferMealCategory, parseFlexibleMealTime } from '../../domain/health/MealTime';
import type { AgentToolFact } from '../../domain/agent/AgentTypes';
import { NUTRIENT_IDS, nutrientValue } from '../../domain/health/NutritionModels';
import type { NutrientId, NutrientSourceKind, NutrientValue } from '../../domain/health/NutritionModels';
import type { HealthReport, ReportPeriodType } from '../../domain/health/HealthReport';
import { REPORT_PERIOD_TYPES } from '../../domain/health/HealthReport';
import type { WeightRecord, WeightSaveInput } from '../../domain/health/WeightModels';

export interface HealthMealToolPort {
  list(): Promise<MealRecord[]>;
  save(draft: MealDraft, imageUris: string[], dataUrls: string[], updateId?: string,
    cancellation?: CancellationToken): Promise<MealRecord | null>;
  updateNutrition?(id: string, version: number, updates: MealFoodNutritionUpdate[], cancellation?: CancellationToken): Promise<MealRecord>;
}
export interface HealthWeightToolPort {
  list: () => Promise<WeightRecord[]>;
  save: (input: WeightSaveInput, cancellation?: CancellationToken) => Promise<WeightRecord | null>;
}
export interface HealthReportToolPort { report: (type: ReportPeriodType, anchor: string) => Promise<HealthReport>; }
export interface HealthMealToolOptions {
  photoTakenAt?: (uri: string) => Promise<string | null>;
  weight?: () => HealthWeightToolPort;
  report?: () => HealthReportToolPort;
}
// 会话历史回调：点卡片确认那一轮通常没有新图，照片从最近一条带图的用户消息回溯。
export type HealthMealHistoryPort = () => Promise<MealHistoryEntry[]>;
export interface MealHistoryEntry { role: string; imagePaths: string[]; mealReceipt?: boolean; }
// 成功回执写入会话：回执是资料不是指令（prompt 已声明）。会话存储适配见 HealthMealReceipt.ets。
export type HealthMealReceiptPort = (text: string) => Promise<void>;

const SOURCE_USER: NutrientSourceKind = 'user';
const SOURCE_LABEL: NutrientSourceKind = 'label';
const SOURCE_ESTIMATE: NutrientSourceKind = 'estimate';
const SOURCE_UNKNOWN: string = 'unknown';
const RECORD_SOURCE_CHAT: string = 'chat';
export const MEAL_RECEIPT_PREFIX: string = '[系统回执] ';
const RECEIPT_BODY: string = '此前一次记录请求的保存结果：已保存 ';
const RECEIPT_SUFFIX: string = '。这段回执只说明当时那一餐已入库；之后每一条新的记录请求仍须调用 save_meal，并以本次工具返回为准，不要向用户复述本回执。';
export const MEAL_PENDING_PREFIX: string = '[系统待办] ';
const PENDING_BODY: string = '上一条用餐记录请求还没有保存：无法确定用餐时间，已请用户补充。用户答复用餐时间后，带上这条待办之前消息里的食物信息重新调用 save_meal，不要让用户重复描述食物。';
const CANCELLED_MESSAGE: string = '用户取消本次记录，未新增用餐记录。';
const MAX_QUERY_RECORDS: number = 20;
const FALLBACK_HASH_SEED: number = 2166136261;
const FALLBACK_HASH_PRIME: number = 16777619;
const LOCAL_DATE_PATTERN: RegExp = /^\d{4}-\d{2}-\d{2}$/;
const TOOL_VALUE_PRECISION: number = 10;
const SOURCE_KEY_SEPARATOR: string = ':';
const WEIGHT_SOURCE_KEY_PREFIX: string = 'weight';
const TOOL_SOURCE_NAMES: string[] = ['user', 'label', 'estimate'];
const DEFAULT_REPORT_PERIOD: ReportPeriodType = 'week';
const MEAL_TIME_NEEDED: string = 'meal_time';
const COMPAT_KEYS: string[] = ['calories', 'protein', 'fat', 'carbs'];
const KCAL_PER_GRAM_PROTEIN: number = 4;
const KCAL_PER_GRAM_CARBS: number = 4;
const KCAL_PER_GRAM_FAT: number = 9;

interface HealthMealAmountInput { amount: number; unit: string; }
interface HealthNutrientValueInput { id: string; value: number; source?: string; }
interface HealthMealFoodInput { name: string; portion?: string; dish?: string; calories?: number; protein?: number;
  fat?: number; carbs?: number; nutrition_source?: string; amount?: HealthMealAmountInput; nutrients?: HealthNutrientValueInput[]; }
interface HealthMealArguments { category?: string; eaten_at?: string; time_confirmed?: boolean; foods: HealthMealFoodInput[]; notes?: string; }
interface HealthMealQueryArguments { date?: string; }
interface HealthNutritionUpdateFood { index?: number; name?: string; set?: HealthNutrientValueInput[]; clear?: string[]; }
interface HealthMealNutritionUpdateArguments { record_id: string; version?: number; foods?: HealthNutritionUpdateFood[]; }
interface HealthSaveWeightArguments { kg: number; measured_at?: string; note?: string; }
interface HealthReportArguments { period?: string; date?: string; }
/** 查询返回里带上"哪些记录缺营养"，让模型知道该补哪条。 */
interface MealNutritionGap { id: string; eatenAt: string; category: string; foods: string[]; }
interface HealthMealResultProbe { ok?: boolean; cancelled?: boolean; record?: MealRecord; }
interface MealFoodView { index: number; name: string; portion: string; nutrients: Record<string, number>; sources: Record<string, string>; }
interface MealRecordView { id: string; version: number; category: string; eatenAt: string; foods: MealFoodView[]; }
interface HealthMealToolResult { ok: boolean; cancelled?: boolean; need?: string; message?: string; record?: MealRecord;
  records?: MealRecordView[]; recordCount?: number; summary?: MealDaySummary; advice?: string;
  updated?: number; unmatched?: string[]; gaps?: MealNutritionGap[]; weightRecord?: WeightRecord; report?: HealthReport; }
interface HealthSchema {
  type: string; description?: string; properties?: Record<string, HealthSchema>; required?: string[];
  items?: HealthSchema; enum?: string[]; additionalProperties?: boolean;
}
/**
 * 以 Runtime 事实账本判定"这餐真记下了没"：save_meal 真实返回 ok:true 且带 record.id。
 * 模型文本里的"已成功保存"不作数——今早的假保存就是模型没调工具却宣称成功。
 */
export function mealSavedInFacts(facts: AgentToolFact[]): boolean {
  for (let i = 0; i < facts.length; i++) {
    let fact = facts[i];
    if (fact.toolName !== 'save_meal' || !fact.success) continue;
    try {
      let probe = JSON.parse(fact.content) as HealthMealResultProbe;
      if (probe !== null && probe.ok === true && probe.cancelled !== true &&
        probe.record !== undefined && typeof probe.record.id === 'string' && probe.record.id.length > 0) return true;
    } catch (_) { /* 非结构化返回不算成功 */ }
  }
  return false;
}

function fallbackMealOperation(args: HealthMealArguments): string {
  const content = JSON.stringify([args.category, args.eaten_at ?? 'now', args.foods]);
  let hash = FALLBACK_HASH_SEED;
  for (let index = 0; index < content.length; index++) {
    hash = Math.imul(hash ^ content.charCodeAt(index), FALLBACK_HASH_PRIME);
  }
  return (hash >>> 0).toString(16);
}

function nonNegative(value: number | undefined): number | undefined {
  return typeof value === 'number' && Number.isFinite(value) && value >= 0 ? value : undefined;
}

function rounded(value: number): number {
  return Math.round(value * TOOL_VALUE_PRECISION) / TOOL_VALUE_PRECISION;
}

/**
 * 会话里属于"当前这一餐"的照片：最近一条带图的用户消息，且其后没有出现过保存回执。
 * 回执之后的文字记餐不再回溯旧照片；本轮自带图片时不走这里。
 */
function latestUnreceiptedImages(entries: MealHistoryEntry[]): string[] {
  for (let i = entries.length - 1; i >= 0; i--) {
    const entry = entries[i];
    if (entry.role === 'assistant' && entry.mealReceipt === true) return [];
    if (entry.role === 'user' && entry.imagePaths.length > 0) return entry.imagePaths;
  }
  return [];
}

interface MealTimeResolution { eatenAt: string; note: string; }

/**
 * 用餐时间只有两个来源，不做任何推断（不使用记录时间、习惯时间或写死的默认时刻）：
 * 1. 用户明确说出的时间（模型传入 eaten_at 并标记 time_confirmed）。
 * 2. 照片的拍摄时间。模型自行填写、但用户没有说过的 eaten_at 一律不采用。
 * 两者都没有时 eatenAt 为空字符串，不保存，由调用方向用户询问。
 */
async function resolveMealTime(args: HealthMealArguments, mealImages: string[],
  photoTakenAt: ((uri: string) => Promise<string | null>) | undefined): Promise<MealTimeResolution> {
  let statedIso = '';
  if (args.eaten_at !== undefined) {
    const parsed = parseFlexibleMealTime(args.eaten_at);
    if (parsed === null) throw new Error('用餐时间无法理解：' + args.eaten_at + '。请用"YYYY-MM-DD HH:mm"或"今天 12:30"写法');
    statedIso = parsed;
  }
  if (statedIso.length > 0 && args.time_confirmed === true) return { eatenAt: statedIso, note: '' };
  if (photoTakenAt !== undefined) {
    for (const uri of mealImages) {
      const taken = await photoTakenAt(uri);
      if (taken !== null) return { eatenAt: taken, note: '' };
    }
  }
  return { eatenAt: '', note: '无法确定用餐时间：用户没有说出用餐时间，也没有可用的照片拍摄时间，未保存。' +
    '请询问用户这餐是哪天、大概几点吃的，得到答复后带上 eaten_at 和 time_confirmed=true 重新调用save_meal。不要自行推断时间。' };
}

function compatValue(item: HealthMealFoodInput, id: string): number | undefined {
  if (id === 'calories') return nonNegative(item.calories);
  if (id === 'protein') return nonNegative(item.protein);
  if (id === 'fat') return nonNegative(item.fat);
  return nonNegative(item.carbs);
}

function toolSource(item: HealthMealFoodInput): string {
  if (TOOL_SOURCE_NAMES.indexOf(item.nutrition_source ?? '') >= 0) return item.nutrition_source as string;
  const declared = (item.nutrients ?? []).length > 0 || COMPAT_KEYS.some((id: string): boolean => compatValue(item, id) !== undefined);
  return declared ? SOURCE_ESTIMATE : SOURCE_UNKNOWN;
}

/** 模型给出的显式数值：四项兼容字段按 nutrition_source 归类，nutrients 数组逐项归类；同项以 nutrients 数组为准。 */
function explicitNutrients(item: HealthMealFoodInput, source: string): NutrientValue[] {
  const values: NutrientValue[] = [];
  for (const id of COMPAT_KEYS) {
    const value = compatValue(item, id);
    if (value !== undefined) values.push(nutrientValue(id as NutrientId, value, source as NutrientSourceKind));
  }
  for (const entry of item.nutrients ?? []) {
    const value = nonNegative(entry.value);
    if (value === undefined || NUTRIENT_IDS.indexOf(entry.id as NutrientId) < 0) continue;
    const kind: NutrientSourceKind = entry.source === SOURCE_LABEL ? SOURCE_LABEL : entry.source === SOURCE_ESTIMATE ? SOURCE_ESTIMATE : SOURCE_USER;
    const next = nutrientValue(entry.id as NutrientId, value, kind);
    const existing = values.findIndex((current: NutrientValue): boolean => current.id === entry.id);
    if (existing < 0) values.push(next); else values[existing] = next;
  }
  return values;
}

/** 模型只给出三大营养素时，按 4 / 9 / 4 系数推算热量，与参考项目自定义食物的做法一致。 */
function withDerivedCalories(values: NutrientValue[], source: string): NutrientValue[] {
  if (values.some((item: NutrientValue): boolean => item.id === 'calories')) return values;
  const of = (id: string): number => values.find((item: NutrientValue): boolean => item.id === id)?.value ?? 0;
  const energy = of('protein') * KCAL_PER_GRAM_PROTEIN + of('fat') * KCAL_PER_GRAM_FAT + of('carbs') * KCAL_PER_GRAM_CARBS;
  if (energy <= 0) return values;
  const calories = nutrientValue('calories', Math.round(energy * TOOL_VALUE_PRECISION) / TOOL_VALUE_PRECISION, source as NutrientSourceKind);
  return [calories].concat(values);
}

function toolFood(item: HealthMealFoodInput): MealFood {
  const source = toolSource(item);
  const food: MealFood = { name: item.name, portion: typeof item.portion === 'string' ? item.portion : '', nutritionSource: source };
  const values = withDerivedCalories(explicitNutrients(item, source), source);
  if (values.length > 0) food.nutrients = values;
  if (item.amount !== undefined && typeof item.amount.amount === 'number' && typeof item.amount.unit === 'string') {
    food.amount = { amount: item.amount.amount, unit: item.amount.unit };
  }
  if (typeof item.dish === 'string' && item.dish.trim().length > 0) food.dish = item.dish.trim();
  return food;
}

function foodView(food: MealFood, index: number): MealFoodView {
  const nutrients: Record<string, number> = {};
  const sources: Record<string, string> = {};
  for (const value of foodNutrients(food)) {
    nutrients[value.id] = rounded(value.value);
    sources[value.id] = value.source;
  }
  return { index: index, name: food.name, portion: food.portion, nutrients: nutrients, sources: sources };
}

function recordView(record: MealRecord): MealRecordView {
  return {
    id: record.id, version: record.version, category: record.category, eatenAt: record.eatenAt,
    foods: record.foods.map((food: MealFood, index: number): MealFoodView => foodView(food, index))
  };
}

function gapsFor(records: MealRecord[]): MealNutritionGap[] {
  const gaps: MealNutritionGap[] = [];
  for (const record of records) {
    const lacking = record.foods.filter((food: MealFood): boolean => COMPAT_KEYS.some((id: string): boolean => {
      const values = foodNutrients(food);
      return !values.some((value: NutrientValue): boolean => value.id === id);
    }));
    const names = lacking.map((food: MealFood): string => food.name);
    if (names.length > 0) gaps.push({ id: record.id, eatenAt: record.eatenAt, category: record.category, foods: names });
  }
  return gaps;
}

export function createHealthMealTools(service: () => HealthMealToolPort, history?: HealthMealHistoryPort,
  receipt?: HealthMealReceiptPort, options: HealthMealToolOptions = {}): ChatTool[] {
  const nutrientProperties: Record<string, HealthSchema> = {};
  nutrientProperties['id'] = { type: 'string', enum: NUTRIENT_IDS.slice() } as HealthSchema;
  nutrientProperties['value'] = { type: 'number', description: '食用量下的数值，非负' } as HealthSchema;
  nutrientProperties['source'] = { type: 'string', enum: ['user', 'label', 'estimate'] } as HealthSchema;
  const amountProperties: Record<string, HealthSchema> = {};
  amountProperties['amount'] = { type: 'number', description: '食用量的数值' } as HealthSchema;
  amountProperties['unit'] = { type: 'string', description: '食用量的单位，如 g、ml、个、碗' } as HealthSchema;
  const foodProperties: Record<string, HealthSchema> = {};
  foodProperties['name'] = { type: 'string', description: '食物名称，用用户的语言显示' } as HealthSchema;
  foodProperties['portion'] = { type: 'string', description: '份量描述（原文）；说不清可省略，不要编造' } as HealthSchema;
  foodProperties['amount'] = { type: 'object', properties: amountProperties, description: '结构化份量：数值 + 单位（能换算时给出估算克重）' } as HealthSchema;
  foodProperties['dish'] = { type: 'string', description: '所属菜名；混合菜拆成食材时填写' } as HealthSchema;
  foodProperties['calories'] = { type: 'number', description: '该份热量 kcal：按食物种类和实际食用量估算；用户说出或包装标签上的数值优先' } as HealthSchema;
  foodProperties['protein'] = { type: 'number', description: '该份蛋白质 g（同上）' } as HealthSchema;
  foodProperties['fat'] = { type: 'number', description: '该份脂肪 g（同上）' } as HealthSchema;
  foodProperties['carbs'] = { type: 'number', description: '该份碳水化合物 g（同上）' } as HealthSchema;
  foodProperties['nutrition_source'] = { type: 'string', enum: ['user', 'label', 'estimate'],
    description: 'calories/protein/fat/carbs 的来源：用户说的标 user，包装标签标 label，自己估算标 estimate' } as HealthSchema;
  foodProperties['nutrients'] = { type: 'array', items: { type: 'object', properties: nutrientProperties,
    required: ['id', 'value'] } as HealthSchema,
    description: '用户给出或包装标签上的其它营养项（如钙、钠）；估算只允许热量和三大营养素' } as HealthSchema;
  const properties: Record<string, HealthSchema> = {};
  properties['category'] = { type: 'string', enum: ['breakfast', 'lunch', 'dinner', 'late', 'snack'], description: '可省略：按用餐时刻自动推断' } as HealthSchema;
  properties['eaten_at'] = { type: 'string', description: '用户明确说出的用餐时间（如"今天 12:30""昨天晚上七点"）。用户没有说时间时省略，不要自己推断；' +
    '省略后由应用采用照片的拍摄时间；两者都没有时工具会返回 need=meal_time，需要询问用户' } as HealthSchema;
  properties['time_confirmed'] = { type: 'boolean', description: '用户明确说出了用餐时间（时刻或日期）时为 true；时间是你自己推断的时候不要设置' } as HealthSchema;
  properties['foods'] = { type: 'array', items: { type: 'object', properties: foodProperties, required: ['name'], additionalProperties: false } } as HealthSchema;
  properties['notes'] = { type: 'string' } as HealthSchema;
  const save: ChatTool = {
    name: 'save_meal',
    description: '保存结构化用餐记录。必填只有食物名称；营养值由你按食物种类和实际食用量估算后填写（nutrition_source=estimate），' +
      '用户明确说出数值时标 user，来自包装标签时标 label，确实无法估算的营养项保持未知，不要编造数值。' +
      '用餐时间：只有用户明确说了才填 eaten_at 并设 time_confirmed=true，不要自己推断；否则省略 eaten_at，由应用采用照片的拍摄时间，两者都没有时不要推断，' +
      '都无法确定时返回 need=meal_time，这时要向用户询问大概几点吃的。' +
      '图片由系统自动附加（含本轮之前用户发过的照片）。疑似重复会等待用户在App弹窗确认，不能自行跳过。',
    parameters: { type: 'object', properties: properties, required: ['foods'], additionalProperties: false } as HealthSchema,
    execute: async (text: string, context: ChatToolExecutionContext): Promise<string> => {
      try {
        const args = JSON.parse(text) as HealthMealArguments;
        const currentImages: string[] = context.imagePaths ?? [];
        const mealImages: string[] = currentImages.length > 0 || history === undefined ? currentImages :
          await latestUnreceiptedImages(await history());
        const imageUris: string[] = mealImages;
        const resolved = await resolveMealTime(args, mealImages, options.photoTakenAt);
        if (resolved.eatenAt.length === 0) {
          if (receipt !== undefined) {
            try { await receipt(MEAL_PENDING_PREFIX + PENDING_BODY); } catch (_) {}
          }
          return JSON.stringify({ ok: false, need: MEAL_TIME_NEEDED, message: resolved.note } as HealthMealToolResult);
        }
        const eatenAt = resolved.eatenAt;
        const category = typeof args.category === 'string' && args.category.length > 0 ? args.category : inferMealCategory(eatenAt);
        const draft: MealDraft = {
          category: category, eatenAt: eatenAt,
          foods: args.foods.map((item: HealthMealFoodInput): MealFood => toolFood(item)), attachments: [], source: RECORD_SOURCE_CHAT,
          sourceKey: RECORD_SOURCE_CHAT + SOURCE_KEY_SEPARATOR + (context.runId ?? context.sessionId) + SOURCE_KEY_SEPARATOR +
            (context.toolCallId ?? fallbackMealOperation(args)), notes: args.notes
        };
        const record = await service().save(draft, imageUris, context.imageDataUrls ?? [], undefined, context.cancellation);
        if (record !== null && receipt !== undefined) {
          const names = record.foods.map((food: MealFood): string => food.name).join('、');
          try {
            await receipt(MEAL_RECEIPT_PREFIX + RECEIPT_BODY + record.eatenAt + ' ' + record.category + '（' + names + '），记录id=' + record.id + RECEIPT_SUFFIX);
          } catch (_) {}
        }
        const saved: HealthMealToolResult = record === null ?
          { ok: false, cancelled: true, message: CANCELLED_MESSAGE } : { ok: true, record: record };
        if (saved.ok && resolved.note.length > 0) saved.message = resolved.note;
        return JSON.stringify(saved);
      } catch (error) {
        if (context.cancellation !== undefined && context.cancellation.isCancelled) {
          return JSON.stringify({ ok: false, cancelled: true, message: CANCELLED_MESSAGE } as HealthMealToolResult);
        }
        return JSON.stringify({ ok: false,
          message: '保存未成功：' + (error as Error).message + '。请用卡片向用户澄清缺失或有误的信息（份量/单位/时间等），得到答复后重试save_meal。' } as HealthMealToolResult);
      }
    },
    terminalResultMessage: (content: string): string | null => {
      try { return (JSON.parse(content) as HealthMealResultProbe).cancelled === true ? '已取消本次用餐记录。' : null; }
      catch (_) { return null; }
    }
  };
  const queryProperties: Record<string, HealthSchema> = {};
  queryProperties['date'] = { type: 'string', description: '本地日期 YYYY-MM-DD，省略为今天' } as HealthSchema;
  const query: ChatTool = {
    name: 'query_meals', description: '查询用餐历史、指定日期的已知营养和热量统计、缺失值（gaps 列出哪些记录的哪些食物缺营养）及一般饮食建议。' +
      'foods[].nutrients 是逐项营养值，sources 是各项的来源（user/label/estimate）。当天没有记录时 ok=true 且 recordCount=0；读取失败时 ok=false。',
    parameters: { type: 'object', properties: queryProperties, additionalProperties: false } as HealthSchema,
    execute: async (text: string, _context: ChatToolExecutionContext): Promise<string> => {
      try {
        const args = JSON.parse(text) as HealthMealQueryArguments;
        const date = args.date === undefined ? localMealDate(new Date()) : args.date;
        if (!LOCAL_DATE_PATTERN.test(date) || localMealDate(new Date(date + 'T00:00:00')) !== date) {
          throw new Error('日期必须是有效的YYYY-MM-DD');
        }
        const records = (await service().list()).filter((record: MealRecord): boolean => localMealDate(record.eatenAt) === date);
        const summary = summarizeMeals(records, date);
        const result: HealthMealToolResult = { ok: true, summary: summary, advice: mealAdvice(summary), recordCount: records.length,
          records: records.slice(0, MAX_QUERY_RECORDS).map((record: MealRecord): MealRecordView => recordView(record)),
          gaps: gapsFor(records) };
        return JSON.stringify(result);
      } catch (error) {
        return JSON.stringify({ ok: false, message: '查询未成功：' + (error as Error).message + '。请向用户澄清后重试。' } as HealthMealToolResult);
      }
    }
  };
  const updateProperties: Record<string, HealthSchema> = {};
  updateProperties['record_id'] = { type: 'string', description: '要补全的用餐记录 id（query_meals 返回的 records[].id）' } as HealthSchema;
  updateProperties['version'] = { type: 'number', description: '打开该记录时的版本号（query_meals 返回的 records[].version）；记录已被其它操作更新时会拒绝写入' } as HealthSchema;
  const updateItemProperties: Record<string, HealthSchema> = {};
  updateItemProperties['index'] = { type: 'number', description: '食物在记录中的序号（query_meals 返回的 foods[].index）' } as HealthSchema;
  updateItemProperties['name'] = { type: 'string', description: '食物名（记录里唯一时可代替 index 定位）' } as HealthSchema;
  updateItemProperties['set'] = { type: 'array', items: { type: 'object', properties: nutrientProperties,
    required: ['id', 'value'] } as HealthSchema } as HealthSchema;
  updateItemProperties['clear'] = { type: 'array', items: { type: 'string' } as HealthSchema,
    description: '要改回未知（删除）的营养项标识' } as HealthSchema;
  updateProperties['foods'] = { type: 'array', description: '要更新的食物及其营养字段',
    items: { type: 'object', properties: updateItemProperties, required: ['set'] } as HealthSchema } as HealthSchema;
  const update: ChatTool = {
    name: 'update_meal_nutrition',
    description: '补全或更正已有用餐记录中指定食物的营养字段（用户要求"补全/重新计算历史记录的营养"时用它，不是 save_meal）。' +
      '只改营养，不改份量、餐别、时间和附件。set 的 source：用户提供的标 user，包装标签标 label，自己估算标 estimate（仅限热量和三大营养素）。',
    parameters: { type: 'object', properties: updateProperties, required: ['record_id', 'version', 'foods'], additionalProperties: false } as HealthSchema,
    execute: async (text: string, context: ChatToolExecutionContext): Promise<string> => {
      try {
        const args = JSON.parse(text) as HealthMealNutritionUpdateArguments;
        const port = service();
        if (port.updateNutrition === undefined) return JSON.stringify({ ok: false, message: '当前环境不支持补全营养' } as HealthMealToolResult);
        if (typeof args.record_id !== 'string' || args.record_id.length === 0 || typeof args.version !== 'number') {
          return JSON.stringify({ ok: false, message: '缺少记录 id 或版本号，请先用 query_meals 查询确认 id 和 version。' } as HealthMealToolResult);
        }
        const updates = (args.foods ?? []).map((food: HealthNutritionUpdateFood): MealFoodNutritionUpdate => ({
          index: food.index, name: food.name,
          values: (food.set ?? []).filter((entry: HealthNutrientValueInput): boolean => NUTRIENT_IDS.indexOf(entry.id as NutrientId) >= 0 &&
            nonNegative(entry.value) !== undefined).map((entry: HealthNutrientValueInput): NutrientValue => {
            const kind: NutrientSourceKind = entry.source === SOURCE_LABEL ? SOURCE_LABEL : entry.source === SOURCE_ESTIMATE ? SOURCE_ESTIMATE : SOURCE_USER;
            return nutrientValue(entry.id as NutrientId, entry.value as number, kind);
          }),
          clear: food.clear ?? []
        }));
        const record = await port.updateNutrition(args.record_id, args.version, updates, context.cancellation);
        return JSON.stringify({ ok: true, record: record, message: '已更新记录 ' + record.id + ' 的营养字段，当前版本 ' + record.version.toString() + '。' } as HealthMealToolResult);
      } catch (error) {
        return JSON.stringify({ ok: false, message: '补全未成功：' + (error as Error).message + '。可用 query_meals 重新确认记录 id 和版本后重试。' } as HealthMealToolResult);
      }
    }
  };
  const weightProperties: Record<string, HealthSchema> = {};
  weightProperties['kg'] = { type: 'number', description: '体重（千克），必须是正数' } as HealthSchema;
  weightProperties['measured_at'] = { type: 'string', description: '测量时间，省略为当前时间；也接受"今天早上 07:30"等写法' } as HealthSchema;
  weightProperties['note'] = { type: 'string' } as HealthSchema;
  const saveWeight: ChatTool = {
    name: 'save_weight', description: '记录一次体重（千克）。用户明确要求记录体重时调用；省略时间按当前时间记录并回显。',
    parameters: { type: 'object', properties: weightProperties, required: ['kg'], additionalProperties: false } as HealthSchema,
    execute: async (text: string, context: ChatToolExecutionContext): Promise<string> => {
      try {
        const args = JSON.parse(text) as HealthSaveWeightArguments;
        const port = options.weight === undefined ? undefined : options.weight();
        if (port === undefined) return JSON.stringify({ ok: false, message: '体重记录服务未就绪' } as HealthMealToolResult);
        if (typeof args.kg !== 'number' || !Number.isFinite(args.kg) || args.kg <= 0) {
          return JSON.stringify({ ok: false, message: '体重必须是有效的正数（千克）' } as HealthMealToolResult);
        }
        const measuredAt = args.measured_at === undefined ? new Date().toISOString() : parseFlexibleMealTime(args.measured_at);
        if (measuredAt === null) throw new Error('测量时间无法理解：' + args.measured_at);
        const record = await port.save({ kg: args.kg, measuredAt: measuredAt, note: args.note,
          sourceKey: WEIGHT_SOURCE_KEY_PREFIX + SOURCE_KEY_SEPARATOR + (context.runId ?? context.sessionId) + SOURCE_KEY_SEPARATOR +
            (context.toolCallId ?? fallbackMealOperation({ foods: [] })) }, context.cancellation);
        if (record === null) return JSON.stringify({ ok: false, message: '这次体重记录已被删除，未再次写入。' } as HealthMealToolResult);
        return JSON.stringify({ ok: true, weightRecord: record, message: '已记录体重 ' + record.kg.toString() + ' kg，测量时间 ' + record.measuredAt + '。' } as HealthMealToolResult);
      } catch (error) {
        return JSON.stringify({ ok: false, message: '体重未保存：' + (error as Error).message } as HealthMealToolResult);
      }
    }
  };
  const reportProperties: Record<string, HealthSchema> = {};
  reportProperties['period'] = { type: 'string', enum: REPORT_PERIOD_TYPES.slice(), description: 'day、week 或 month，省略为 week' } as HealthSchema;
  reportProperties['date'] = { type: 'string', description: '目标周期内的任一日期（YYYY-MM-DD），省略为今天；如"上周"填上周的某一天' } as HealthSchema;
  const report: ChatTool = {
    name: 'query_health_report', description: '按日、周、月查询健康报告：日期范围、是否进行中、记餐天数与覆盖率、每项营养的已记录合计/有值日均/条目覆盖、主要食物来源和体重变化。' +
      '合计只累计已知值，未知不按零计。',
    parameters: { type: 'object', properties: reportProperties, additionalProperties: false } as HealthSchema,
    execute: async (text: string, _context: ChatToolExecutionContext): Promise<string> => {
      try {
        const args = JSON.parse(text) as HealthReportArguments;
        const port = options.report === undefined ? undefined : options.report();
        if (port === undefined) return JSON.stringify({ ok: false, message: '健康报告服务未就绪' } as HealthMealToolResult);
        const period = REPORT_PERIOD_TYPES.indexOf(args.period as ReportPeriodType) >= 0 ? args.period as ReportPeriodType : DEFAULT_REPORT_PERIOD;
        const anchor = args.date === undefined ? localMealDate(new Date()) : args.date;
        if (!LOCAL_DATE_PATTERN.test(anchor) || localMealDate(new Date(anchor + 'T00:00:00')) !== anchor) {
          return JSON.stringify({ ok: false, message: '日期必须是有效的YYYY-MM-DD' } as HealthMealToolResult);
        }
        return JSON.stringify({ ok: true, report: await port.report(period, anchor) } as HealthMealToolResult);
      } catch (error) {
        return JSON.stringify({ ok: false, message: '报告查询未成功：' + (error as Error).message } as HealthMealToolResult);
      }
    }
  };
  return [save, query, update, saveWeight, report];
}
