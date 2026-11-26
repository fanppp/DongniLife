import type { ChatTool, ChatToolExecutionContext } from '../../utils/ChatToolRegistry';
import type { CancellationToken } from '../../agent-core/runtime/CancellationToken';
import type { MealDraft, MealFood, MealRecord, MealDaySummary } from '../../domain/health/MealModels';
import { localMealDate, summarizeMeals, mealAdvice } from '../../domain/health/MealModels';

export interface HealthMealToolPort {
  list(): Promise<MealRecord[]>;
  save(draft: MealDraft, imageUris: string[], dataUrls: string[], updateId?: string,
    cancellation?: CancellationToken): Promise<MealRecord | null>;
}
interface HealthMealArguments { category: string; eaten_at?: string; foods: MealFood[]; notes?: string; }
interface HealthMealQueryArguments { date?: string; }
interface HealthMealResultProbe { cancelled?: boolean; }
interface HealthMealToolResult { ok: boolean; cancelled?: boolean; message?: string; record?: MealRecord;
  records?: MealRecord[]; recordCount?: number; summary?: MealDaySummary; advice?: string; }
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

export function createHealthMealTools(service: () => HealthMealToolPort): ChatTool[] {
  const foodProperties: Record<string, HealthSchema> = {};
  foodProperties['name'] = { type: 'string' }; foodProperties['portion'] = { type: 'string' };
  foodProperties['calories'] = { type: 'number', description: '该份食物总热量kcal；未知时省略' };
  foodProperties['protein'] = { type: 'number', description: '该份蛋白质g；未知时省略' };
  foodProperties['fat'] = { type: 'number', description: '该份脂肪g；未知时省略' };
  foodProperties['carbs'] = { type: 'number', description: '该份碳水g；未知时省略' };
  foodProperties['nutritionSource'] = { type: 'string', enum: ['user', 'estimate', 'unknown'] };
  const properties: Record<string, HealthSchema> = {};
  properties['category'] = { type: 'string', enum: ['breakfast', 'lunch', 'dinner', 'late', 'snack'] };
  properties['eaten_at'] = { type: 'string', description: '实际用餐ISO时间；刚刚吃的可省略，过去时间必须显式填写' };
  properties['foods'] = { type: 'array', items: { type: 'object', properties: foodProperties,
    required: ['name', 'portion', 'nutritionSource'], additionalProperties: false } };
  properties['notes'] = { type: 'string' };
  const save: ChatTool = {
    name: 'save_meal', description: '保存结构化用餐记录。食物逐项记录，数值是该份食物的总量；估算标estimate，未知省略。图片由系统自动附加。疑似重复会等待用户在App弹窗确认，不能自行跳过。',
    parameters: { type: 'object', properties, required: ['category', 'foods'], additionalProperties: false } as HealthSchema,
    execute: async (text: string, context: ChatToolExecutionContext): Promise<string> => {
      const args = JSON.parse(text) as HealthMealArguments;
      const draft: MealDraft = { category: args.category, eatenAt: args.eaten_at ?? new Date().toISOString(),
        foods: args.foods, attachments: [], source: 'chat',
        sourceKey: 'chat:' + (context.runId ?? context.sessionId) + ':' + (context.toolCallId ?? fallbackMealOperation(args)), notes: args.notes };
      const record = await service().save(draft, context.imagePaths ?? [], context.imageDataUrls ?? [], undefined, context.cancellation);
      const result: HealthMealToolResult = record === null ? { ok: false, cancelled: true, message: '用户取消本次记录，未新增用餐记录。' } : { ok: true, record };
      return JSON.stringify(result);
    },
    terminalResultMessage: (content: string): string | null => {
      try { return (JSON.parse(content) as HealthMealResultProbe).cancelled === true ? '已取消本次用餐记录。' : null; }
      catch (_) { return null; }
    }
  };
  const queryProperties: Record<string, HealthSchema> = {};
  queryProperties['date'] = { type: 'string' };
  const query: ChatTool = {
    name: 'query_meals', description: '查询用餐历史、指定日期的已知营养和热量统计、缺失值及一般饮食建议。date为本地YYYY-MM-DD，省略为今天。',
    parameters: { type: 'object', properties: queryProperties, additionalProperties: false } as HealthSchema,
    execute: async (text: string, _context: ChatToolExecutionContext): Promise<string> => {
      const args = JSON.parse(text) as HealthMealQueryArguments;
      const date = args.date ?? localMealDate(new Date());
      if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || localMealDate(new Date(date + 'T00:00:00')) !== date) throw new Error('日期必须是有效的YYYY-MM-DD');
      const records = (await service().list()).filter((record: MealRecord): boolean => localMealDate(record.eatenAt) === date);
      const summary = summarizeMeals(records, date);
      const result: HealthMealToolResult = { ok: true, summary, advice: mealAdvice(summary), recordCount: records.length, records: records.slice(0, 20) };
      return JSON.stringify(result);
    }
  };
  return [save, query];
}
