import { MealRecord } from '../../domain/health/MealModels';
import { NutritionStats, NutritionSummary } from '../../domain/health/NutritionSummary';
import { CloudModelConfig } from '../../ports/model/CloudModelConfig';
import { MainCloudGateway } from '../../ports/model/MainCloudGateway';
import { AppLogger } from '../../utils/AppLogger';
import { DataManagerStorage } from '../../datamanager/DataManagerStorage';
import { parseJsonCompat, stringifyJsonCompat } from '../../utils/JsonCompat';

/**
 * 营养状况总结：事件驱动（每餐记录完成后由 hook 调一次 refresh），刷新首页只读结果。
 *
 * 分工：
 *  - 统计事实全部端侧算（computeStats）：近 N 餐四项营养的每餐均值、偏少项、完整餐数。这是数据，不靠模型。
 *  - 模型只负责把数字写成一句人话建议（buildPrompt），输入只有数字不发食物原文；
 *    模型不可用/输出不合规时退回端侧模板文案（模板也基于同一份统计，不写死数值）。
 *  - 指纹幂等：餐食记录（id + updatedAt）没变就不重算，刷新零成本。
 */
/** 模型输入载荷：只有数字，不含任何食物原文。 */
interface NutritionPromptPayload {
  recent_meals: number;
  avg_calories_per_meal: number;
  avg_protein_g_per_meal: number;
  avg_fat_g_per_meal: number;
  avg_carbs_g_per_meal: number;
  low: string[];
}

const SUMMARY_FILE = 'nutrition-summary.json';
const RECENT_MEAL_COUNT = 6;
/** 每餐参考摄入（成人一般水平），仅用于判断"偏少"方向，不作为目标值输出给用户。 */
const PER_MEAL_REFERENCE_PROTEIN_G = 25;
const PER_MEAL_REFERENCE_CALORIES = 600;
const LOW_RATIO = 0.7;
const MAX_ADVICE_LENGTH = 80;

export class NutritionSummaryService {
  private readonly filesDir: string;
  private readonly storage: DataManagerStorage;
  private readonly now: () => number;
  /** 单飞：同一时刻多次记录完成只算一次（后到的等前一次）。 */
  private pending: Promise<NutritionSummary> | null = null;

  constructor(filesDir: string, storage: DataManagerStorage, now: () => number = (): number => new Date().getTime()) {
    this.filesDir = filesDir;
    this.storage = storage;
    this.now = now;
  }

  /** 推荐装配用：只读文件，不调模型、不校验指纹（指纹在 refresh 里保证：记录一变就重算，文件要么最新要么没有）。 */
  loadLatest(): NutritionSummary | null {
    return this.readSummary();
  }

  /** 刷新首页用：只读文件，不调模型。没有或指纹过期返回 null（调用方退回通用文案）。 */
  load(records: MealRecord[]): NutritionSummary | null {
    let summary = this.readSummary();
    if (summary === null) return null;
    return summary.fingerprint === this.fingerprintOf(records) ? summary : null;
  }

  /** 记录完成 hook 用：指纹没变直接返回旧结果；变了才统计 + 调模型 + 落盘。 */
  async refresh(records: MealRecord[], config: CloudModelConfig, gateway: MainCloudGateway): Promise<NutritionSummary> {
    let fingerprint = this.fingerprintOf(records);
    let existing = this.readSummary();
    if (existing !== null && existing.fingerprint === fingerprint) return existing;
    if (this.pending !== null) return await this.pending;
    let work = this.build(records, fingerprint, config, gateway);
    this.pending = work;
    try {
      return await work;
    } finally {
      if (this.pending === work) this.pending = null;
    }
  }

  /** 纯统计：可单测，不依赖 IO。 */
  static computeStats(records: MealRecord[]): NutritionStats {
    let recent = records.slice().sort((a: MealRecord, b: MealRecord): number => b.eatenAt.localeCompare(a.eatenAt)).slice(0, RECENT_MEAL_COUNT);
    if (recent.length === 0) {
      return NutritionSummaryService.emptyStats();
    }
    let sumCal = 0, sumPro = 0, sumFat = 0, sumCarbs = 0, complete = 0, incomplete = 0;
    for (let i = 0; i < recent.length; i++) {
      let cal = 0, pro = 0, fat = 0, carbs = 0, ok = recent[i].foods.length > 0;
      for (let j = 0; j < recent[i].foods.length; j++) {
        let f = recent[i].foods[j];
        if (f.calories === undefined || f.protein === undefined || f.fat === undefined || f.carbs === undefined) { ok = false; }
        cal += f.calories ?? 0; pro += f.protein ?? 0; fat += f.fat ?? 0; carbs += f.carbs ?? 0;
      }
      sumCal += cal; sumPro += pro; sumFat += fat; sumCarbs += carbs;
      if (ok) { complete += 1; } else { incomplete += 1; }
    }
    let n = recent.length;
    let stats: NutritionStats = {
      mealCount: n,
      avgCalories: Math.round(sumCal / n),
      avgProtein: Math.round(sumPro / n * 10) / 10,
      avgFat: Math.round(sumFat / n * 10) / 10,
      avgCarbs: Math.round(sumCarbs / n * 10) / 10,
      lowNutrients: [],
      incompleteCount: incomplete
    };
    // 只有统计口径足够（至少 2 餐完整）才判断"偏少"，1 餐数据不下结论。
    if (complete >= 2) {
      if (stats.avgProtein < PER_MEAL_REFERENCE_PROTEIN_G * LOW_RATIO) stats.lowNutrients.push('蛋白质');
      if (stats.avgCalories < PER_MEAL_REFERENCE_CALORIES * LOW_RATIO) stats.lowNutrients.push('热量');
    }
    return stats;
  }

  private static emptyStats(): NutritionStats {
    return { mealCount: 0, avgCalories: 0, avgProtein: 0, avgFat: 0, avgCarbs: 0, lowNutrients: [], incompleteCount: 0 };
  }

  /** 端侧模板：模型不可用时的兜底，文案基于统计数字生成，不写死。 */
  static templateAdvice(stats: NutritionStats): string {
    if (stats.mealCount === 0) return '还没有饮食记录，记一餐看看营养情况。';
    if (stats.lowNutrients.length > 0) {
      return '近 ' + stats.mealCount.toString() + ' 餐' + stats.lowNutrients.join('、') + '偏少（蛋白质均 ' +
        stats.avgProtein.toString() + 'g/餐），下一餐可以补一补。';
    }
    // 有营养项缺失的餐（旧数据）时均值不可靠：如实说明，不说"继续保持"。
    if (stats.incompleteCount > 0) {
      return '近 ' + stats.mealCount.toString() + ' 餐里有 ' + stats.incompleteCount.toString() + ' 餐营养信息不全，' +
        '再记几餐我就能给出更准的建议。';
    }
    if (stats.mealCount < 2) {
      return '已记 ' + stats.mealCount.toString() + ' 餐（蛋白质 ' + stats.avgProtein.toString() + 'g），多记几餐再看趋势。';
    }
    return '近 ' + stats.mealCount.toString() + ' 餐平均 ' + stats.avgCalories.toString() + ' kcal、蛋白质 ' +
      stats.avgProtein.toString() + 'g/餐，继续保持。';
  }

  private async build(records: MealRecord[], fingerprint: string, config: CloudModelConfig,
    gateway: MainCloudGateway): Promise<NutritionSummary> {
    let stats = NutritionSummaryService.computeStats(records);
    let advice = '';
    let generatedBy = 'template';
    if (stats.mealCount >= 2 && config.plannerBaseUrl.trim().length > 0) {
      try {
        let raw = await gateway.chatPlanner(NutritionSummaryService.buildPrompt(stats), config);
        advice = NutritionSummaryService.parseAdvice(raw);
        if (advice.length > 0) generatedBy = 'model';
      } catch (e) {
        AppLogger.warnCause('Nutrition', 'advice model call failed, use template', e as Error);
      }
    }
    if (advice.length === 0) advice = NutritionSummaryService.templateAdvice(stats);
    let summary: NutritionSummary = { stats, advice, generatedBy, fingerprint, updatedAt: new Date(this.now()).toISOString() };
    try {
      this.storage.writeText(this.filesDir + '/' + SUMMARY_FILE, stringifyJsonCompat(summary as Object, 2));
    } catch (e) {
      AppLogger.warnCause('Nutrition', 'summary persist failed', e as Error);
    }
    return summary;
  }

  private static buildPrompt(stats: NutritionStats): string {
    let payload: NutritionPromptPayload = {
      recent_meals: stats.mealCount, avg_calories_per_meal: stats.avgCalories, avg_protein_g_per_meal: stats.avgProtein,
      avg_fat_g_per_meal: stats.avgFat, avg_carbs_g_per_meal: stats.avgCarbs, low: stats.lowNutrients.slice()
    };
    return '你是个人健康助手的营养总结模块。下面是用户最近几餐的结构化营养统计（只有数字，没有具体食物）：\n' +
      stringifyJsonCompat(payload as Object) + '\n\n' +
      '请输出一个紧凑 JSON（不要 Markdown、不要解释）：{"advice":"一句话"}\n' +
      'advice 要求：中文、不超过 60 字、先说现状再说一条可执行的建议；基于数字判断方向，不要编造具体数值；' +
      '语气自然不说教；不做医疗诊断。';
  }

  /** 解析模型输出：优先 JSON {"advice"}，否则整段当纯文本；超长截断。 */
  private static parseAdvice(raw: string): string {
    let text = raw.trim();
    if (text.startsWith('```')) {
      text = text.replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, '').trim();
    }
    let probe = parseJsonCompat(text) as NutritionAdviceProbe;
    if (probe !== null && typeof probe.advice === 'string') text = probe.advice.trim();
    return text.length > MAX_ADVICE_LENGTH ? text.substring(0, MAX_ADVICE_LENGTH) : text;
  }

  private fingerprintOf(records: MealRecord[]): string {
    let parts = records.map((r: MealRecord): string => r.id + ':' + r.updatedAt).sort();
    return this.storage.sha256Text(parts.join('\n')) + ':' + records.length.toString();
  }

  private readSummary(): NutritionSummary | null {
    try {
      let raw = this.storage.readText(this.filesDir + '/' + SUMMARY_FILE);
      if (raw.trim().length === 0) return null;
      let probe = parseJsonCompat(raw) as NutritionSummary;
      return probe !== null && probe.stats !== undefined && typeof probe.advice === 'string' ? probe : null;
    } catch (_) {
      return null;
    }
  }
}

interface NutritionAdviceProbe { advice?: string; }
