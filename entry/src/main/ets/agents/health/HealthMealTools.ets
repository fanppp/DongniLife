import type { ChatTool, ChatToolExecutionContext } from '../../utils/ChatToolRegistry';
import type { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import type { MealDraft, MealFood, MealRecord, MealDaySummary } from '../../domain/health/MealModels';
import { localMealDate, summarizeMeals, mealAdvice } from '../../domain/health/MealModels';
import { parseFlexibleMealTime, inferMealCategory } from '../../domain/health/MealTime';
import { photoTakenAtIso } from '../../domain/health/PhotoTime';
import { createChatMessage, CHAT_MESSAGE_KIND_CHAT } from '../../domain/chat/ChatSessionTypes';
import type { AgentSessionStore } from '../../adapters/agent/AgentAdapterTypes';
import type { AgentToolFact } from '../../domain/agent/AgentTypes';

export interface HealthMealToolPort {
  list(): Promise<MealRecord[]>;
  save(draft: MealDraft, imageUris: string[], dataUrls: string[], updateId?: string,
    cancellation?: CancellationToken): Promise<MealRecord | null>;
}
// 会话历史回调：点卡片确认那一轮通常没有新图，附件从最近带图的用户消息回溯。
export type HealthMealHistoryPort = () => Promise<MealHistoryEntry[]>;
export interface MealHistoryEntry { role: string; imagePaths: string[]; }
// 成功回执写入会话：子Agent历史只存user+最终assistant，工具结果不落盘的话
// 下一轮不知道已记录 → 重复转交/重复确认。回执是资料不是指令（prompt已声明）。
export type HealthMealReceiptPort = (text: string) => Promise<void>;
export function mealSessionReceipt(store: AgentSessionStore): HealthMealReceiptPort {
  return async (text: string): Promise<void> => {
    const message = createChatMessage('receipt-' + new Date().getTime().toString(),
      'assistant', CHAT_MESSAGE_KIND_CHAT, text, new Date().getTime());
    await store.appendAssistant(message);
  };
}
interface HealthMealArguments { category?: string; eaten_at?: string; foods: MealFood[]; notes?: string; }
interface HealthMealQueryArguments { date?: string; }
/** 补全营养：按食物名匹配已有记录里的食物，只改四项营养，不动份量/餐别/时间/附件。 */
interface MealNutritionUpdateFood { name: string; calories?: number; protein?: number; fat?: number; carbs?: number; }
interface HealthMealNutritionUpdateArguments { record_id: string; foods: MealNutritionUpdateFood[]; }
/** 查询返回里带上"哪些记录缺营养"，让模型知道该补哪条。 */
interface MealNutritionGap { id: string; eatenAt: string; category: string; foods: string[]; }
interface HealthMealResultProbe { cancelled?: boolean; }
interface HealthMealToolResult { ok: boolean; cancelled?: boolean; message?: string; record?: MealRecord;
  records?: MealRecord[]; recordCount?: number; summary?: MealDaySummary; advice?: string;
  updated?: number; unmatched?: string[]; gaps?: MealNutritionGap[]; }
/**
 * 以 Runtime 事实账本判定"这餐真记下了没"：save_meal 真实返回 ok:true 且带 record.id。
 * 模型文本里的"已成功保存"不作数——今早的假保存就是模型没调工具却宣称成功。
 */
export function mealSavedInFacts(facts: AgentToolFact[]): boolean {
  for (let i = 0; i < facts.length; i++) {
    let fact = facts[i];
    if (fact.toolName !== 'save_meal' || !fact.success) continue;
    try {
      let probe = JSON.parse(fact.content) as HealthMealToolResult;
      if (probe !== null && probe.ok === true && probe.cancelled !== true &&
        probe.record !== undefined && typeof probe.record.id === 'string' && probe.record.id.length > 0) return true;
    } catch (_) { /* 非结构化返回不算成功 */ }
  }
  return false;
}
interface HealthSchema {
  type: string; description?: string; properties?: Record<string, HealthSchema>; required?: string[];
  items?: HealthSchema; enum?: string[]; additionalProperties?: boolean;
}
function fallbackMealOperation(args: HealthMealArguments): string {
  const content = JSON.stringify([args.category, args.eaten_at ?? 'now', args.foods]);
  let hash = 2166136261;
  for (let index = 0; index < content.length; index++) hash = Math.imul(hash ^ content.charCodeAt(index), 16777619);
  return (hash >>> 0).toString(16);
}

function positive(value: number | undefined): number | undefined {
  return value !== undefined && Number.isFinite(value) && value > 0 ? value : undefined;
}

function normalizeFoods(foods: MealFood[]): MealFood[] {
  // 必填只有食物名称；份量可空。四项营养（热量/蛋白/脂肪/碳水）必须由模型给出：它看得见图、
  // 读得懂份量，估算比任何写死的营养表都准，所以这里不做兜底表——没给就退回让模型补估（见 execute）。
  return foods.map<MealFood>((food: MealFood): MealFood => {
    const calories = positive(food.calories), protein = positive(food.protein), fat = positive(food.fat), carbs = positive(food.carbs);
    const hasValue = calories !== undefined || protein !== undefined || fat !== undefined || carbs !== undefined;
    const source = typeof food.nutritionSource === 'string' && food.nutritionSource.length > 0 ? food.nutritionSource : (hasValue ? 'estimate' : 'unknown');
    return { name: food.name, portion: typeof food.portion === 'string' ? food.portion : '',
      calories, protein, fat, carbs,
      nutritionSource: source === 'unknown' && hasValue ? 'estimate' : source };
  });
}

/** 缺营养项的描述（如 "包子(蛋白质,脂肪)"）；非空则 save_meal 不入库，退回让模型补估。 */
function foodsMissingNutrition(foods: MealFood[]): string[] {
  const missing: string[] = [];
  for (const food of foods) {
    const lacks: string[] = [];
    if (food.calories === undefined) lacks.push('热量kcal');
    if (food.protein === undefined) lacks.push('蛋白质g');
    if (food.fat === undefined) lacks.push('脂肪g');
    if (food.carbs === undefined) lacks.push('碳水g');
    if (lacks.length > 0) missing.push(food.name + '(' + lacks.join(',') + ')');
  }
  return missing;
}

function nutritionUpdateFoodProperties(): Record<string, HealthSchema> {
  const p: Record<string, HealthSchema> = {};
  p['name'] = { type: 'string', description: '记录里已有的食物名（原样）' };
  p['calories'] = { type: 'number', description: '该份总热量kcal，必须给' };
  p['protein'] = { type: 'number', description: '该份蛋白质g，必须给' };
  p['fat'] = { type: 'number', description: '该份脂肪g，必须给' };
  p['carbs'] = { type: 'number', description: '该份碳水g，必须给' };
  return p;
}

export function createHealthMealTools(service: () => HealthMealToolPort, history?: HealthMealHistoryPort,
  receipt?: HealthMealReceiptPort): ChatTool[] {
  const foodProperties: Record<string, HealthSchema> = {};
  foodProperties['name'] = { type: 'string' };
  foodProperties['portion'] = { type: 'string', description: '份量描述；说不清可省略，不要编造' };
  foodProperties['calories'] = { type: 'number', description: '该份食物总热量kcal。必须给：用户说的标user，否则按食物和份量给出合理估算（不要省略、不要写0、不要留空）' };
  foodProperties['protein'] = { type: 'number', description: '该份蛋白质g。必须给：按食物和份量给出合理估算（不要省略、不要写0、不要留空）' };
  foodProperties['fat'] = { type: 'number', description: '该份脂肪g。必须给：按食物和份量给出合理估算（不要省略、不要写0、不要留空）' };
  foodProperties['carbs'] = { type: 'number', description: '该份碳水g。必须给：按食物和份量给出合理估算（不要省略、不要写0、不要留空）' };
  foodProperties['nutritionSource'] = { type: 'string', enum: ['user', 'estimate', 'unknown'], description: '可省略：用户给的热量标user，自己估算标estimate' };
  const properties: Record<string, HealthSchema> = {};
  properties['category'] = { type: 'string', enum: ['breakfast', 'lunch', 'dinner', 'late', 'snack'], description: '可省略：按用餐时刻自动推断' };
  properties['eaten_at'] = { type: 'string', description: '实际用餐时间，推荐YYYY-MM-DDTHH:mm；也接受"今天 12:30"等写法。省略时优先用照片EXIF拍摄时间，其次当前时间' };
  properties['foods'] = { type: 'array', items: { type: 'object', properties: foodProperties,
    required: ['name'], additionalProperties: false } };
  properties['notes'] = { type: 'string' };
  const save: ChatTool = {
    name: 'save_meal', description: '保存结构化用餐记录。必填只有食物名称；份量/餐别/时间可省略（时间省略时自动取照片拍摄时间或当前时间）。每样食物四项营养都必须给：calories/protein/fat/carbs（用户说的数值标user，否则按食物+份量合理估算标estimate，绝不能省略或写0）。图片由系统自动附加（含本轮之前用户发过的照片）。疑似重复会等待用户在App弹窗确认，不能自行跳过。',
    parameters: { type: 'object', properties, required: ['foods'], additionalProperties: false } as HealthSchema,
    execute: async (text: string, context: ChatToolExecutionContext): Promise<string> => {
      // 参数/校验/存储错误不向上抛（抛错会终结整轮对话）：转成 ok=false 的工具结果，
      // 由模型按澄清协议向用户提问补齐后重试。用户取消仍走 cancelled 终态。
      try {
        const args = JSON.parse(text) as HealthMealArguments;
        // 附件：本轮有图用本轮；点确认卡片那轮没图 → 回溯会话里最近一条带图用户消息。
        let imageUris: string[] = context.imagePaths ?? [];
        if (imageUris.length === 0 && history !== undefined) {
          const entries = await history();
          for (let i = entries.length - 1; i >= 0; i--) {
            if (entries[i].role === 'user' && entries[i].imagePaths.length > 0) {
              imageUris = entries[i].imagePaths;
              break;
            }
          }
        }
        // 用餐时间：显式给出→宽松解析；省略→照片EXIF拍摄时间→当前时间。
        let eatenAt: string | null = args.eaten_at === undefined ? null : parseFlexibleMealTime(args.eaten_at);
        if (args.eaten_at !== undefined && eatenAt === null) {
          throw new Error('用餐时间无法理解：' + args.eaten_at + '。请用"YYYY-MM-DD HH:mm"或"今天 12:30"写法');
        }
        if (eatenAt === null) {
          for (let i = 0; i < imageUris.length && eatenAt === null; i++) {
            eatenAt = await photoTakenAtIso(imageUris[i]);
          }
        }
        if (eatenAt === null) eatenAt = new Date().toISOString();
        const category = typeof args.category === 'string' && args.category.length > 0 ?
          args.category : inferMealCategory(eatenAt);
        const draft: MealDraft = { category, eatenAt,
          foods: normalizeFoods(args.foods), attachments: [], source: 'chat',
          sourceKey: 'chat:' + (context.runId ?? context.sessionId) + ':' + (context.toolCallId ?? fallbackMealOperation(args)), notes: args.notes };
        // 四项营养都是必须项：缺了不入库，退回让模型按食物+份量补估后重试（不报错终止）。
        const missing = foodsMissingNutrition(draft.foods);
        if (missing.length > 0) {
          const need: HealthMealToolResult = { ok: false,
            message: '以下食物缺少营养估算：' + missing.join('、') + '。请根据食物种类和份量给出合理的数值（calories kcal / protein、fat、carbs g，标estimate）后重新调用save_meal，不要省略也不要写0。' };
          return JSON.stringify(need);
        }
        const record = await service().save(draft, imageUris, context.imageDataUrls ?? [], undefined, context.cancellation);
        if (record !== null && receipt !== undefined) {
          // 成功回执落会话：下一轮模型能看到"这餐已记录"，不再重复确认/重复保存。
          const names = record.foods.map((food: MealFood): string => food.name).join('、');
          try {
            await receipt('[系统回执] save_meal已成功：' + record.eatenAt + ' ' + record.category + '（' + names + '），记录id=' + record.id + '。这餐已入库，无需再次记录。');
          } catch (_) {}
        }
        const result: HealthMealToolResult = record === null ? { ok: false, cancelled: true, message: '用户取消本次记录，未新增用餐记录。' } : { ok: true, record };
        return JSON.stringify(result);
      } catch (error) {
        if (context.cancellation !== undefined && context.cancellation.isCancelled) {
          const cancelled: HealthMealToolResult = { ok: false, cancelled: true, message: '用户取消本次记录，未新增用餐记录。' };
          return JSON.stringify(cancelled);
        }
        const failed: HealthMealToolResult = { ok: false,
          message: '保存未成功：' + (error as Error).message + '。请用卡片向用户澄清缺失或有误的信息（份量/单位/时间等），得到答复后重试save_meal。' };
        return JSON.stringify(failed);
      }
    },
    terminalResultMessage: (content: string): string | null => {
      try { return (JSON.parse(content) as HealthMealResultProbe).cancelled === true ? '已取消本次用餐记录。' : null; }
      catch (_) { return null; }
    }
  };
  const queryProperties: Record<string, HealthSchema> = {};
  queryProperties['date'] = { type: 'string' };
  const query: ChatTool = {
    name: 'query_meals', description: '查询用餐历史、指定日期的已知营养和热量统计、缺失值（gaps 列出哪些记录的哪些食物缺营养）及一般饮食建议。date为本地YYYY-MM-DD，省略为今天。',
    parameters: { type: 'object', properties: queryProperties, additionalProperties: false } as HealthSchema,
    execute: async (text: string, _context: ChatToolExecutionContext): Promise<string> => {
      try {
        const args = JSON.parse(text) as HealthMealQueryArguments;
        const date = args.date ?? localMealDate(new Date());
        if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || localMealDate(new Date(date + 'T00:00:00')) !== date) throw new Error('日期必须是有效的YYYY-MM-DD');
        const records = (await service().list()).filter((record: MealRecord): boolean => localMealDate(record.eatenAt) === date);
        const summary = summarizeMeals(records, date);
        // gaps：哪条记录的哪些食物缺营养——用户要求"补全"时模型据此逐条调 update_meal_nutrition
        const gaps: MealNutritionGap[] = [];
        for (const r of records) {
          const lacks = r.foods.filter((f: MealFood): boolean => f.calories === undefined || f.protein === undefined ||
            f.fat === undefined || f.carbs === undefined).map((f: MealFood): string => f.name);
          if (lacks.length > 0) gaps.push({ id: r.id, eatenAt: r.eatenAt, category: r.category, foods: lacks });
        }
        const result: HealthMealToolResult = { ok: true, summary, advice: mealAdvice(summary), recordCount: records.length, records: records.slice(0, 20), gaps };
        return JSON.stringify(result);
      } catch (error) {
        const failed: HealthMealToolResult = { ok: false, message: '查询未成功：' + (error as Error).message + '。请向用户澄清后重试。' };
        return JSON.stringify(failed);
      }
    }
  };
  const updateProperties: Record<string, HealthSchema> = {};
  updateProperties['record_id'] = { type: 'string', description: '要补全的用餐记录 id（query_meals 返回的 records[].id 或 gaps[].id）' };
  updateProperties['foods'] = { type: 'array', description: '该记录里要补全营养的食物', items: {
    type: 'object', properties: nutritionUpdateFoodProperties(), required: ['name'] } as HealthSchema };
  const updateNutrition: ChatTool = {
    name: 'update_meal_nutrition',
    description: '为已有用餐记录补全营养数据（用户要求"补全/重新计算历史记录的营养"时用它，不是 save_meal）。' +
      '按食物名匹配记录里的食物，只写入 calories/protein/fat/carbs 四项（都必须给，按份量合理估算标 estimate），' +
      '不改份量、餐别、时间、附件。一次可补多条记录（逐条调用）。',
    parameters: { type: 'object', properties: updateProperties, required: ['record_id', 'foods'], additionalProperties: false } as HealthSchema,
    execute: async (text: string, context: ChatToolExecutionContext): Promise<string> => {
      try {
        const args = JSON.parse(text) as HealthMealNutritionUpdateArguments;
        const records = await service().list();
        const target = records.find((r: MealRecord): boolean => r.id === args.record_id);
        if (target === undefined) {
          const notFound: HealthMealToolResult = { ok: false, message: '未找到记录 ' + args.record_id + '，请先用 query_meals 查询确认 id。' };
          return JSON.stringify(notFound);
        }
        // 按食物名匹配（trim 后精确匹配），没匹配到的名字如实返回，不静默吞
        const unmatched: string[] = [];
        const updatedFoods: MealFood[] = target.foods.map((food: MealFood): MealFood => {
          const patch = args.foods.find((f: MealNutritionUpdateFood): boolean => f.name.trim() === food.name.trim());
          if (patch === undefined) return food;
          const next: MealFood = { name: food.name, portion: food.portion,
            calories: positive(patch.calories) ?? food.calories, protein: positive(patch.protein) ?? food.protein,
            fat: positive(patch.fat) ?? food.fat, carbs: positive(patch.carbs) ?? food.carbs,
            nutritionSource: food.nutritionSource === 'user' ? 'user' : 'estimate' };
          return next;
        });
        for (const f of args.foods) {
          if (!target.foods.some((food: MealFood): boolean => food.name.trim() === f.name.trim())) unmatched.push(f.name);
        }
        const stillMissing = foodsMissingNutrition(updatedFoods);
        if (stillMissing.length > 0) {
          const need: HealthMealToolResult = { ok: false,
            message: '以下食物补全后仍缺营养项：' + stillMissing.join('、') + '。四项（calories/protein/fat/carbs）都必须给，不要省略或写0。' };
          return JSON.stringify(need);
        }
        const changed = updatedFoods.filter((food: MealFood, i: number): boolean =>
          food.calories !== target.foods[i].calories || food.protein !== target.foods[i].protein ||
          food.fat !== target.foods[i].fat || food.carbs !== target.foods[i].carbs).length;
        const draft: MealDraft = { category: target.category, eatenAt: target.eatenAt, foods: updatedFoods,
          attachments: target.attachments.slice(), source: target.source, sourceKey: target.sourceKey, notes: target.notes };
        const record = await service().save(draft, [], [], target.id, context.cancellation);
        const result: HealthMealToolResult = { ok: record !== null, updated: changed, unmatched,
          message: record === null ? '更新被取消。' : '已补全 ' + changed.toString() + ' 样食物的营养' + (unmatched.length > 0 ? '；未匹配：' + unmatched.join('、') : '') + '。', record: record ?? undefined };
        return JSON.stringify(result);
      } catch (error) {
        const failed: HealthMealToolResult = { ok: false, message: '补全未成功：' + (error as Error).message + '。可用 query_meals 重新确认记录 id 后重试。' };
        return JSON.stringify(failed);
      }
    }
  };
  return [save, query, updateNutrition];
}