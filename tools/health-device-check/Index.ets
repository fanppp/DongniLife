import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { DuplicateRecordHost } from '../components/DuplicateRecordHost';
import { HealthMealPanel } from '../components/health/HealthMealPanel';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { MealAttachment, MealDraft, MealRecord, localMealDate, summarizeMeals } from '../domain/health/MealModels';
import { NUTRIENT_IDS } from '../domain/health/NutritionModels';
import { RecSignals } from '../recommend/RecSignals';
import { HealthMealService } from '../services/health/HealthMealService';
import { ExpressRecordService } from '../services/records/ExpressRecordService';
import { WeightRecordService } from '../services/health/WeightRecordService';
import { buildHealthReport, reportRange, weightDailyAverages, weightMovingAverage } from '../domain/health/HealthReport';
import type { HealthReport, ReportPeriodType } from '../domain/health/HealthReport';
import type { WeightRecord, WeightSaveInput } from '../domain/health/WeightModels';
import { AppTheme } from '../utils/AppTheme';

const HEALTH_CHECK_SCOPE = 'device-check-v2';
const DAYS_PER_WEEK: number = 7;
const MONDAY_INDEX: number = 1;
const SEED_WEIGHTS: number[] = [70, 72, 69];
const SEED_FRIDAY_OFFSET: number = 4;
const EXPECTED_MOVING_AVERAGE: number = 70;
const EXPECTED_COVERED_DAYS: number = 2;
const WEIGHT_HOUR: number = 7;
const HEALTH_CHECK_IMAGE = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAADAAAAAwCAIAAADYYG7QAAAAwklEQVR4nO3YwQ2AIAwFULdyG88O4ESO4yJeXcDEq4lN+f0UsabJPwp9gYDAMC7zpzJ0FyQoQQkKBtrX6ZkOINHhIjODQArNMoAICsFCQZUa3ASB9DLnsd1TaSqDQMcznIkEFTWKqQpEU3TWX0AuGqvJAKI1oik+yHG+TLOGgio1+CAlKEFvgfqvss/tQwFA/f9lXiZcExAkmnCW2FYvF/BMrZhEmf5xsVbMe5mLCawS+W5PsIie//I+1C4JSlCCWucCCnS3OPaU9v4AAAAASUVORK5CYII=';

@Entry
@Component
struct HealthDeviceCheckPage {
  @State private meals: MealRecord[] = [];
  @State private pickupCount: number = 0;
  @State private feedback: string = '';
  @State private working: boolean = false;
  private readonly storage: DataManagerStorage = new DataManagerStorage();
  private dataDir: string = '';
  private fixtureImage: string = '';

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.dataDir = this.storage.join(context.filesDir, 'health-device-check');
    this.fixtureImage = this.storage.join(this.dataDir, 'picker-fixture.png');
    this.storage.writeBytesAtomic(this.fixtureImage, new util.Base64Helper().decodeSync(HEALTH_CHECK_IMAGE.substring(HEALTH_CHECK_IMAGE.indexOf(',') + 1)));
    this.run(async (): Promise<void> => { await this.reload(); });
  }

  private mealService(): HealthMealService {
    return new HealthMealService(this.dataDir, this.storage, HEALTH_CHECK_SCOPE, (): void => {});
  }

  private weightService(): WeightRecordService {
    return new WeightRecordService(this.dataDir, this.storage, HEALTH_CHECK_SCOPE, (): void => {});
  }

  private async loadWeights(): Promise<WeightRecord[]> {
    return this.weightService().list();
  }

  private async loadReport(type: ReportPeriodType, anchor: string): Promise<HealthReport> {
    const now = new Date();
    const anchorDate = new Date(anchor + 'T00:00:00');
    return buildHealthReport(await this.mealService().list(), await this.loadWeights(), reportRange(type, anchorDate, now));
  }

  private async recordSeedWeights(): Promise<void> {
    const service = this.weightService();
    for (const record of await service.list()) { await service.remove(record.id); }
    const now = new Date();
    const monday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - (now.getDay() + DAYS_PER_WEEK - MONDAY_INDEX) % DAYS_PER_WEEK, WEIGHT_HOUR);
    const friday = new Date(monday.getFullYear(), monday.getMonth(), monday.getDate() + SEED_FRIDAY_OFFSET, WEIGHT_HOUR);
    await service.save({ kg: SEED_WEIGHTS[0], measuredAt: monday.toISOString(), sourceKey: 'health-check-weight-1' });
    await service.save({ kg: SEED_WEIGHTS[1], measuredAt: new Date(monday.getTime() + 1).toISOString(), sourceKey: 'health-check-weight-2' });
    const later = await service.save({ kg: SEED_WEIGHTS[2], measuredAt: friday.toISOString(), sourceKey: 'health-check-weight-3' });
    this.feedback = later === null ? '示例体重已取消' : '示例体重已保存（周一两次、周五一次）';
  }

  private async verifyReport(): Promise<void> {
    const now = new Date();
    const week = await this.loadReport('week', localMealDate(now));
    const expectedValidDays = Math.min(DAYS_PER_WEEK, (now.getDay() + DAYS_PER_WEEK - MONDAY_INDEX) % DAYS_PER_WEEK + 1);
    if (week.validDays !== expectedValidDays) throw new Error('周报有效天数不符：' + week.validDays.toString());
    if (week.weight.measuredDays !== SEED_WEIGHTS.length || week.weight.change === undefined ||
      Math.abs(week.weight.change - (SEED_WEIGHTS[2] - (SEED_WEIGHTS[0] + SEED_WEIGHTS[1]) / 2)) > 0.001) {
      throw new Error('周报体重变化不符：' + week.weight.change?.toString());
    }
    const monday = new Date(week.startDate + 'T00:00:00');
    const friday = localMealDate(new Date(monday.getFullYear(), monday.getMonth(), monday.getDate() + SEED_FRIDAY_OFFSET));
    const moving = weightMovingAverage(weightDailyAverages(await this.loadWeights()), friday);
    if (moving === undefined || Math.abs(moving.value - EXPECTED_MOVING_AVERAGE) > 0.001 || moving.days !== EXPECTED_COVERED_DAYS) {
      throw new Error('7 日移动均值不符');
    }
    const knownCalories = this.meals.filter((record: MealRecord): boolean => record.eatenAt >= week.startDate && record.eatenAt <= week.endDate)
      .reduce((sum: number, record: MealRecord): number => sum + record.foods.reduce((foodSum: number, food): number => foodSum + (food.calories ?? 0), 0), 0);
    const calories = week.nutrients.find((item): boolean => item.id === 'calories');
    if (calories === undefined || calories.total !== knownCalories) throw new Error('周报热量合计与已记录用餐不符');
    if (week.nutrients.length !== NUTRIENT_IDS.length || week.nutrients.some((item): boolean => item.total === undefined)) {
      throw new Error('周报应只包含热量和三大营养素，且已记录的营养项都有合计');
    }
    this.feedback = 'PASS · 周报体重变化 ' + week.weight.change.toFixed(1) + ' kg，7 日均值 ' + EXPECTED_MOVING_AVERAGE.toString() + ' kg';
  }

  private async clearTestWeights(): Promise<void> {
    const service = this.weightService();
    for (const record of await service.list()) { await service.remove(record.id); }
    this.feedback = '模拟器的示例体重已清理';
  }

  private async reload(): Promise<void> {
    this.meals = await this.mealService().list();
    this.pickupCount = new RecSignals(ExpressRecordService.dataDirectory(this.dataDir, this.storage, HEALTH_CHECK_SCOPE), this.storage)
      .readExpressHistory(HEALTH_CHECK_SCOPE).length;
  }

  private async run(operation: () => Promise<void>): Promise<void> {
    if (this.working) { return; }
    this.working = true;
    this.feedback = '';
    try {
      await operation();
    } catch (error) {
      this.feedback = (error as Error).message;
    } finally {
      this.working = false;
    }
  }

  private async recordMeal(duplicate: boolean): Promise<void> {
    const original = this.meals.find((record: MealRecord): boolean => record.sourceKey === 'health-check-meal');
    const draft: MealDraft = {
      category: 'lunch',
      eatenAt: original?.eatenAt ?? new Date().toISOString(),
      foods: [
        { name: '米饭', portion: '一碗', calories: 200, protein: 5, fat: 1, carbs: 44, nutritionSource: 'estimate' },
        { name: '汤', portion: '半碗', nutritionSource: 'unknown' }
      ],
      attachments: [],
      source: HEALTH_CHECK_SCOPE,
      sourceKey: duplicate ? util.generateRandomUUID(true) : 'health-check-meal'
    };
    const saved = await this.mealService().save(draft, [], [HEALTH_CHECK_IMAGE]);
    await this.reload();
    this.feedback = saved === null ? '已取消用餐记录' : '用餐记录已保存';
  }

  private async recordPickup(duplicate: boolean): Promise<void> {
    const service = new ExpressRecordService(this.dataDir, this.storage, HEALTH_CHECK_SCOPE);
    const result = await service.save({
      sourceKey: duplicate ? util.generateRandomUUID(true) : 'health-check-pickup',
      station: '测试驿站',
      pickupCode: '3-1234'
    });
    await this.reload();
    this.feedback = '快递记录 ' + result.status;
  }

  private async verifyPersistence(): Promise<void> {
    const expected = JSON.stringify(this.meals);
    await this.reload();
    if (JSON.stringify(this.meals) !== expected) throw new Error('重新读取后的记录与页面快照不一致');
    const seed = this.meals.find((record: MealRecord): boolean => record.sourceKey === 'health-check-meal');
    if (seed === undefined || seed.foods.length === 0 || seed.attachments.some((attachment: MealAttachment): boolean =>
      !this.storage.exists(attachment.path.replace(/^file:\/\//, '')))) {
      throw new Error('未读回带图片的示例用餐，请先生成示例。');
    }
    const summary = summarizeMeals([seed], localMealDate(seed.eatenAt));
    if (summary.mealCount !== 1) throw new Error('汇总与已保存记录不符');
    this.feedback = 'PASS · 读回用餐、图片及已知和缺失营养';
  }

  private async clearTestMeals(): Promise<void> {
    const service = this.mealService();
    for (const record of await service.list()) { await service.remove(record.id); }
    await this.reload();
    this.feedback = '模拟器的示例用餐已清理';
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Scroll() {
        Column({ space: 12 }) {
          Text('健康记录验证（测试数据）').fontSize(22).fontWeight(FontWeight.Bold)
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Button('生成示例用餐').layoutWeight(1)
                .onClick((): void => { this.run((): Promise<void> => this.recordMeal(false)); })
              Button('重复用餐').layoutWeight(1).enabled(this.meals.length > 0)
                .onClick((): void => { this.run((): Promise<void> => this.recordMeal(true)); })
            }.width('100%')
            Row({ space: 8 }) {
              Button('生成示例快递').layoutWeight(1)
                .onClick((): void => { this.run((): Promise<void> => this.recordPickup(false)); })
              Button('重复快递').layoutWeight(1).enabled(this.pickupCount > 0)
                .onClick((): void => { this.run((): Promise<void> => this.recordPickup(true)); })
            }.width('100%')
            Row({ space: 8 }) {
              Button('验证持久化').layoutWeight(1)
                .onClick((): void => { this.run((): Promise<void> => this.verifyPersistence()); })
              Button('清理测试用餐').layoutWeight(1)
                .onClick((): void => { this.run((): Promise<void> => this.clearTestMeals()); })
            }.width('100%')
            Row({ space: 8 }) {
              Button('生成示例体重').layoutWeight(1)
                .onClick((): void => { this.run((): Promise<void> => this.recordSeedWeights()); })
              Button('验证周报').layoutWeight(1)
                .onClick((): void => { this.run((): Promise<void> => this.verifyReport()); })
              Button('清理测试体重').layoutWeight(1)
                .onClick((): void => { this.run((): Promise<void> => this.clearTestWeights()); })
            }.width('100%')
          }.width('92%').enabled(!this.working)
          Text('用餐 ' + this.meals.length.toString() + ' 条 · 快递 ' + this.pickupCount.toString() + ' 条')
          if (this.feedback.length > 0) { Text(this.feedback).width('92%') }
          HealthMealPanel({
            records: this.meals,
            onSave: async (id: string, draft: MealDraft, imageUris: string[]): Promise<void> => {
              if (await this.mealService().save(draft, imageUris, [], id) === null) {
                throw new Error('已取消保存');
              }
              await this.reload();
            },
            onDelete: async (id: string): Promise<void> => {
              await this.mealService().remove(id);
              await this.reload();
            },
            onPickImages: (): Promise<string[]> => Promise.resolve(['file://' + this.fixtureImage]),
            loadWeights: (): Promise<WeightRecord[]> => this.loadWeights(),
            saveWeight: async (id: string, version: number, input: WeightSaveInput): Promise<WeightRecord | null> => {
              const service = this.weightService();
              if (id.length === 0) return service.save(input);
              await service.update(id, version, { kg: input.kg, measuredAt: input.measuredAt, note: input.note });
              return (await service.list()).find((record: WeightRecord): boolean => record.id === id) ?? null;
            },
            deleteWeight: async (id: string): Promise<void> => { await this.weightService().remove(id); },
            loadReport: (type: ReportPeriodType, anchor: string): Promise<HealthReport> => this.loadReport(type, anchor)
          })
        }.width('100%').padding({ top: 34, bottom: 24 })
      }.width('100%').height('100%')
      DuplicateRecordHost()
    }.width('100%').height('100%').backgroundColor(AppTheme.pageBackground())
  }
}
