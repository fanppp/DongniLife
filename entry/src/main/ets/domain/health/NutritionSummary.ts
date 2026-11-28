/** 营养状况总结的数据形状（纯类型）。由 NutritionSummaryService 在记录完成后生成，推荐/首页只读。 */
export interface NutritionStats {
  mealCount: number;          // 参与统计的餐数
  avgCalories: number;        // 每餐平均 kcal
  avgProtein: number;         // 每餐平均蛋白质 g
  avgFat: number;
  avgCarbs: number;
  /** 端侧判断出的"偏少"项（每餐均值低于参考值的 70%），用于建议的方向。 */
  lowNutrients: string[];
  /** 营养项缺失的餐数（旧数据可能缺），诚实边界。 */
  incompleteCount: number;
}

export interface NutritionSummary {
  stats: NutritionStats;
  /** 给首页卡片用的一句现状+建议（≤80 字）。 */
  advice: string;
  /** 'model' | 'template'。 */
  generatedBy: string;
  fingerprint: string;
  updatedAt: string;
}
