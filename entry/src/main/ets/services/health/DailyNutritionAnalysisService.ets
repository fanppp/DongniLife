import { analyseDailyNutrition, buildDailyAnalysisPrompt, dailyAnalysisFingerprint, dailyNutritionFacts } from '../../domain/health/DailyNutritionAnalysis';
import type { DailyNutritionAnalysis } from '../../domain/health/DailyNutritionAnalysis';
import type { MealRecord } from '../../domain/health/MealModels';
import type { CloudModelConfig } from '../../ports/model/CloudModelConfig';
import type { MainCloudGateway } from '../../ports/model/MainCloudGateway';
import { AppLogger } from '../../utils/AppLogger';

interface CachedDailyAnalysis {
  fingerprint: string;
  analysis: DailyNutritionAnalysis;
}

/** 每日营养分析：当天的用餐记录不变时直接返回已有结果，变化后才重新调用模型。 */
export class DailyNutritionAnalysisService {
  private readonly cache: Map<string, CachedDailyAnalysis> = new Map<string, CachedDailyAnalysis>();
  private readonly gateway: MainCloudGateway | undefined;
  private readonly config: (() => CloudModelConfig | undefined) | undefined;

  constructor(gateway: MainCloudGateway | undefined, config: (() => CloudModelConfig | undefined) | undefined) {
    this.gateway = gateway;
    this.config = config;
  }

  async analyse(records: MealRecord[], date: string): Promise<DailyNutritionAnalysis | null> {
    const fingerprint = dailyAnalysisFingerprint(records, date);
    const cached = this.cache.get(date);
    if (cached !== undefined && cached.fingerprint === fingerprint) return cached.analysis;
    const analysis = await analyseDailyNutrition(records, date, this.modelCall(), (error: Error): void => {
      AppLogger.warnCause('Nutrition', 'daily nutrition analysis model call failed, use the rule-based one', error);
    });
    if (analysis !== null) this.cache.set(date, { fingerprint: fingerprint, analysis: analysis });
    return analysis;
  }

  private modelCall(): ((prompt: string) => Promise<string>) | undefined {
    const gateway = this.gateway;
    const config = this.config === undefined ? undefined : this.config();
    if (gateway === undefined || config === undefined || config.plannerBaseUrl.trim().length === 0) return undefined;
    return async (prompt: string): Promise<string> => await gateway.chatPlanner(prompt, config);
  }
}
