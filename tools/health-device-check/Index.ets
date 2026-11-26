import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { DuplicateRecordHost } from '../components/DuplicateRecordHost';
import { HealthMealPanel } from '../components/health/HealthMealPanel';
import { DataManagerStorage } from '../datamanager/DataManagerStorage';
import { MealAttachment, MealDraft, MealRecord, localMealDate, summarizeMeals } from '../domain/health/MealModels';
import { RecSignals } from '../recommend/RecSignals';
import { HealthMealService } from '../services/health/HealthMealService';
import { ExpressRecordService } from '../services/records/ExpressRecordService';
import { AppTheme } from '../utils/AppTheme';

const HEALTH_CHECK_SCOPE = 'device-check-v2';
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
            onPickImages: (): Promise<string[]> => Promise.resolve(['file://' + this.fixtureImage])
          })
        }.width('100%').padding({ top: 34, bottom: 24 })
      }.width('100%').height('100%')
      DuplicateRecordHost()
    }.width('100%').height('100%').backgroundColor(AppTheme.pageBackground())
  }
}
