import { summarizeText } from '../../datamanager/DataManagerUtils';
import { AgentMemoryEntry } from '../../services/agent/AgentMemory';
import { NutritionSummary } from '../../domain/health/NutritionSummary';
import { RecCardAction } from '../RecTypes';
import { recBusinessDate, recLocalDateKey, recGuessMealSlot, recIsMealSlot, recSlotEnd, recTimeSlotOf,
  REC_SLOT_BREAKFAST, REC_SLOT_DINNER, REC_SLOT_LATE, REC_SLOT_LUNCH } from '../RecTime';
import { recExtractNutritionTags } from '../RecTags';
import { REC_EVIDENCE_EVENT_PREFIX, REC_EVIDENCE_MEAL_PREFIX, REC_EVIDENCE_PROFILE_PREFIX } from '../RecEvidence';
import {
  RecCandidate,
  RecContext,
  RecEvidence,
  RecEventSummary,
  RecMealEntry,
  RecSafeContext,
  RecScenario,
  RecScenarioDeps,
  RecTrigger,
  REC_TRIGGER_MEAL_LOGGED,
  REC_TRIGGER_TIME_WINDOW
} from '../RecTypes';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';

// P1 场景：多餐饮食推荐（设计稿 §7.1）。
// 触发：time_window（饭点）/ meal_logged（health memory ID 集合变化）。
// 生成：端侧规则候选保底（模板+白名单标签槽位）；LLM 只见 RecSafeContext 润色。

export const MEAL_SCENARIO_ID: string = 'meal';
const RECENT_MEAL_LIMIT: number = 6;
const EAT_EVENT_DAYS: number = 7;
const EAT_EVENT_LIMIT: number = 20;

// 餐食关键词（端侧解析 health memory 用）
const MEAL_KEYWORDS: string[] = ['早餐', '午饭', '午餐', '晚餐', '晚饭', '吃了', '喝了', '餐', '饭', '宵夜', '加餐'];

export class MealScenario implements RecScenario {
  /** 本次触发装配时读到的营养总结（记录完成后 hook 算好的，这里只读）；ruleCandidates 用。 */
  private nutrition: NutritionSummary | null = null;

  id: string = MEAL_SCENARIO_ID;
  private storage: DataManagerStorage;

  constructor(storage: DataManagerStorage) {
    this.storage = storage;
  }

  match(trigger: RecTrigger): RecTrigger | null {
    if (trigger.scenarioId !== MEAL_SCENARIO_ID) { return null; }
    if (trigger.kind === REC_TRIGGER_TIME_WINDOW || trigger.kind === REC_TRIGGER_MEAL_LOGGED) {
      return trigger;
    }
    return null;
  }

  async assemble(deps: RecScenarioDeps, trigger: RecTrigger): Promise<RecContext> {
    let now = deps.now();
    let timeSlot = recTimeSlotOf(now);

    // health memory → 餐食条目（逐条解析，失败丢弃，不让整次触发失败）
    let rawMemory: AgentMemoryEntry[] = [];
    try {
      rawMemory = deps.readHealthMemory();
    } catch (e) {
      rawMemory = [];
    }
    let meals = this.parseMeals(rawMemory);

    // eat 域近期事件（装配范围限定 domains:['eat'] + 近 N 天 + limit）
    let eatEvents: RecEventSummary[] = [];
    try {
      eatEvents = deps.queryEatEvents(EAT_EVENT_DAYS, EAT_EVENT_LIMIT);
    } catch (e) {
      eatEvents = [];
    }

    let profileLines = deps.profileLines();
    // 营养总结只读文件，不调模型；没有/过期按 null 处理（卡片退回通用文案）。
    this.nutrition = null;
    try { this.nutrition = deps.readNutritionSummary(); } catch (e) { this.nutrition = null; }
    let locationLabel = deps.locationLabel();

    // contextHash 装配阶段预计算（无循环）：本餐段 meal ID 集合 + eat 事件 ID 全集 + 画像 hash
    let contextHash = this.computeContextHash(timeSlot, meals, eatEvents, profileLines);

    return {
      scenarioId: MEAL_SCENARIO_ID,
      now: now.toISOString(),
      timeSlot: timeSlot,
      businessDate: recBusinessDate(now),
      profileLines: profileLines,
      meals: meals,
      eatEvents: eatEvents,
      signals: [],
      locationLabel: locationLabel,
      contextHash: contextHash
    };
  }

  private parseMeals(memory: AgentMemoryEntry[]): RecMealEntry[] {
    let meals: RecMealEntry[] = [];
    for (let i = 0; i < memory.length; i++) {
      let entry = memory[i];
      try {
        if (entry.text === undefined || entry.text.trim().length === 0) { continue; }
        if (!this.looksLikeMeal(entry.text)) { continue; }
        meals.push({
          id: entry.id,
          text: entry.text.trim(),
          createdAt: entry.createdAt,
          slotGuess: entry.source.startsWith('structured-meal:') ? entry.source.substring('structured-meal:'.length) : recGuessMealSlot(entry.createdAt)
        });
      } catch (e) {
        continue; // 逐条失败丢弃
      }
    }
    // 取最近 N 条（按 createdAt 倒序）
    meals.sort((a: RecMealEntry, b: RecMealEntry): number => b.createdAt.localeCompare(a.createdAt));
    return meals.slice(0, RECENT_MEAL_LIMIT);
  }

  private looksLikeMeal(text: string): boolean {
    for (let i = 0; i < MEAL_KEYWORDS.length; i++) {
      if (text.indexOf(MEAL_KEYWORDS[i]) >= 0) { return true; }
    }
    return false;
  }

  private computeContextHash(timeSlot: string, meals: RecMealEntry[],
    eatEvents: RecEventSummary[], profileLines: string[]): string {
    let parts: string[] = ['meal-ctx-v1', timeSlot];
    // ① 本餐段相关 meal ID 集合（排序拼接，不含 text）
    let mealIds: string[] = [];
    for (let i = 0; i < meals.length; i++) {
      if (meals[i].slotGuess === timeSlot || timeSlot === '') {
        mealIds.push(meals[i].id);
      }
    }
    // 若本餐段无 meal，用全部 meal ID（保证有新记录时 hash 变化）
    if (mealIds.length === 0) {
      for (let i = 0; i < meals.length; i++) { mealIds.push(meals[i].id); }
    }
    mealIds.sort();
    parts.push(mealIds.join(','));
    // ② 装配进来的 eat 候选事件 ID 全集（排序）
    let eventIds: string[] = [];
    for (let i = 0; i < eatEvents.length; i++) { eventIds.push(eatEvents[i].eventId); }
    eventIds.sort();
    parts.push(eventIds.join(','));
    // ③ 画像白名单行 hash（已在 deps.profileLines() 层过滤为白名单字段）
    parts.push(profileLines.slice().sort().join('\u001f'));
    return this.storage.sha256Text(parts.join('\u001e'));
  }

  /** 端侧规则候选（保底产出；冷却过滤后允许为空）。槽位值只取自端侧白名单标签。 */
  ruleCandidates(ctx: RecContext): RecCandidate[] {
    let candidates: RecCandidate[] = [];
    let nutritionTags = recExtractNutritionTags(ctx.meals.map((m: RecMealEntry): string => m.text));

    // 规则1：连续外卖 → 建议自制
    if (this.countTag(nutritionTags, '外卖') >= 1 && this.hasRecentSlotMeal(ctx, '外卖')) {
      candidates.push(this.templateCandidate(ctx, 'takeout-reduce', 'life',
        '这顿换个做法？', '最近记了外卖，试试简单自制一顿，均衡又省钱。',
        '近期外卖偏多', this.mealEvidenceRefs(ctx)));
    }
    // 规则2：本餐段还没记录 → 提醒记录 + 一般建议
    if (!this.hasCurrentSlotMeal(ctx) && recIsMealSlot(ctx.timeSlot)) {
      candidates.push(this.templateCandidate(ctx, 'log-this-meal', 'life',
        this.slotLabel(ctx.timeSlot) + '吃了什么？', '记一下这餐，我帮你留意营养搭配。',
        this.slotLabel(ctx.timeSlot) + '未记录', this.profileOrMealEvidence(ctx)));
    }
    // 规则3：辛辣偏多 → 清淡建议
    if (this.countTag(nutritionTags, '辛辣') >= 2) {
      candidates.push(this.templateCandidate(ctx, 'light-meal', 'food',
        '来顿清淡的？', '最近辛辣吃得较多，这餐清淡些，多点蔬菜。',
        '近期辛辣偏多', this.mealEvidenceRefs(ctx)));
    }
    // 规则4：营养总结驱动的「记录饮食」卡（取代写死的"加点蛋白质"）。
    // 文案来自记录完成后 hook 算好的 nutrition-summary（模型基于结构化统计写的建议），
    // 这里只读不算；按钮由候选声明，UI 按 kind 渲染。
    if (this.nutrition !== null && this.nutrition.stats.mealCount >= 2) {
      candidates.push(this.recordMealCandidate(ctx, this.nutrition));
    }
    return candidates;
  }

  /** LLM prompt：入参只能是 RecSafeContext（实施清单第3条：禁止传 RecCandidate/原文）。 */
  llmPrompt(safe: RecSafeContext): string | null {
    // P1 默认不启用 LLM 润色（端侧模板已足够）；接口保留，返回 null = 纯规则。
    // 若启用：只能基于 safe 的标签/ref 生成，绝不接收模板文案或原文。
    return null;
  }

  expiresAt(ctx: RecContext, _candidate: RecCandidate): string {
    return recSlotEnd(new Date(ctx.now), ctx.timeSlot);
  }

  // —— 模板候选构造（端侧产物，仅展示/落池，绝不外发） ——

  private templateCandidate(ctx: RecContext, topic: string, category: string,
    title: string, desc: string, reason: string, evidenceRefs: string[], actions?: RecCardAction[]): RecCandidate {
    let evidence = this.buildEvidence(ctx, evidenceRefs);
    let candidate: RecCandidate = {
      id: 'meal-' + topic + '-' + ctx.businessDate + '-' + ctx.timeSlot,
      scenarioId: MEAL_SCENARIO_ID,
      title: summarizeText(title, 20),
      desc: summarizeText(desc, 60),
      reason: summarizeText(reason, 20),
      topic: topic,
      evidence: evidence,
      category: category,
      generatedBy: 'rule-template'
    };
    if (actions !== undefined && actions.length > 0) candidate.actions = actions.slice();
    return candidate;
  }

  /** 「记录饮食」卡：desc = 营养总结的建议句；按钮 = 拍照/相册、打字（记录入口，复用聊天「+」逻辑）。 */
  private recordMealCandidate(ctx: RecContext, summary: NutritionSummary): RecCandidate {
    let actions: RecCardAction[] = [
      { kind: 'record_meal_photo', label: '拍照 / 相册' },
      { kind: 'record_meal_text', label: '打字记录' }
    ];
    return this.templateCandidate(ctx, 'record-meal', 'life',
      '记一餐，看看营养', summary.advice, '基于近 ' + summary.stats.mealCount.toString() + ' 餐记录',
      this.mealEvidenceRefs(ctx), actions);
  }

  private buildEvidence(ctx: RecContext, refs: string[]): RecEvidence[] {
    let result: RecEvidence[] = [];
    for (let i = 0; i < refs.length && i < 3; i++) {
      let ref = refs[i];
      let label = '你的记录';
      if (ref.startsWith(REC_EVIDENCE_MEAL_PREFIX)) {
        let id = ref.substring(REC_EVIDENCE_MEAL_PREFIX.length);
        for (let j = 0; j < ctx.meals.length; j++) {
          if (ctx.meals[j].id === id) { label = ctx.meals[j].slotGuess + '：' + summarizeText(ctx.meals[j].text, 30); }
        }
      } else if (ref === REC_EVIDENCE_PROFILE_PREFIX + 'diet') {
        label = '你的饮食画像';
      } else if (ref.startsWith(REC_EVIDENCE_EVENT_PREFIX)) {
        label = '你近期的饮食相关记录';
      }
      result.push({ ref: ref, label: label });
    }
    return result;
  }

  private mealEvidenceRefs(ctx: RecContext): string[] {
    let refs: string[] = [];
    for (let i = 0; i < ctx.meals.length && i < 2; i++) {
      refs.push(REC_EVIDENCE_MEAL_PREFIX + ctx.meals[i].id);
    }
    if (refs.length === 0 && ctx.profileLines.length > 0) {
      refs.push(REC_EVIDENCE_PROFILE_PREFIX + 'diet');
    }
    return refs;
  }

  /** 「本餐段未记录」的依据：饮食画像 → 最近餐食 → 近期与饮食有关的记录。三者都没有时不生成这张卡。 */
  private profileOrMealEvidence(ctx: RecContext): string[] {
    if (ctx.profileLines.length > 0) { return [REC_EVIDENCE_PROFILE_PREFIX + 'diet']; }
    let meals = this.mealEvidenceRefs(ctx);
    if (meals.length > 0) { return meals; }
    let events: string[] = [];
    for (let i = 0; i < ctx.eatEvents.length && events.length < 2; i++) {
      events.push(REC_EVIDENCE_EVENT_PREFIX + ctx.eatEvents[i].eventId);
    }
    return events;
  }

  private countTag(tags: string[], tag: string): number {
    let count = 0;
    for (let i = 0; i < tags.length; i++) { if (tags[i] === tag) { count += 1; } }
    return count;
  }

  private hasRecentSlotMeal(ctx: RecContext, _tag: string): boolean {
    return ctx.meals.length > 0;
  }

  private hasCurrentSlotMeal(ctx: RecContext): boolean {
    for (let i = 0; i < ctx.meals.length; i++) {
      if (ctx.meals[i].slotGuess === ctx.timeSlot && recLocalDateKey(new Date(ctx.meals[i].createdAt)) === recLocalDateKey(new Date(ctx.now))) { return true; }
    }
    return false;
  }

  private slotLabel(slot: string): string {
    if (slot === REC_SLOT_BREAKFAST) { return '早餐'; }
    if (slot === REC_SLOT_LUNCH) { return '午餐'; }
    if (slot === REC_SLOT_DINNER) { return '晚餐'; }
    if (slot === REC_SLOT_LATE) { return '宵夜'; }
    return '这一餐';
  }
}

// 供 RecService 装配 deps 时把 IndexedEvent 映射为 RecEventSummary（命名结构，禁隐式转换）
export function mapEatEventToSummary(eventId: string, date: string, summary: string,
  domains: string[], keywords: string[]): RecEventSummary {
  return { eventId: eventId, date: date, summary: summary, domains: domains, keywords: keywords };
}
