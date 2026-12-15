import { fileUri } from '@kit.CoreFileKit';
import {
  MEAL_CATEGORIES, MealAttachment, MealDaySummary, MealDraft, MealFood, MealRecord, copyMeal,
  localMealDate, mealAdvice, mealCategoryLabel, summarizeMeals
} from '../../domain/health/MealModels';
import { findNutrient, NUTRIENT_IDS, NUTRIENT_LABELS, NUTRIENT_SOURCE_LABELS, NUTRIENT_UNITS } from '../../domain/health/NutritionModels';
import { nutrientValue } from '../../domain/health/NutritionModels';
import type { NutrientId, NutrientSourceKind, NutrientValue } from '../../domain/health/NutritionModels';
import { formatAmount, localDateTimeLabel, parseLocalDateTime, shiftDateKey } from '../../domain/health/HealthFormat';
import type { HealthReport, ReportPeriodType } from '../../domain/health/HealthReport';
import type { WeightRecord, WeightSaveInput } from '../../domain/health/WeightModels';
import { AppTheme } from '../../utils/AppTheme';
import { GalleryPreviewImage } from '../GalleryPreviewImage';
import { HealthWeightPanel } from './HealthWeightPanel';
import { HealthReportPanel } from './HealthReportPanel';

const TAB_DIET: number = 0;
const TAB_WEIGHT: number = 1;
const TAB_REPORT: number = 2;
interface HealthTab { index: number; label: string; }
const HEALTH_TABS: HealthTab[] = [{ index: TAB_DIET, label: '饮食' }, { index: TAB_WEIGHT, label: '体重' }, { index: TAB_REPORT, label: '报告' }];
const PREVIOUS_STEP: number = -1;
const NEXT_STEP: number = 1;
const WEIGHTS_NOT_LOADED: number = -1;
const RECORD_SOURCE_MANUAL: string = 'manual';
const SOURCE_KEY_SEPARATOR: string = ':';
const BREAKFAST_START_HOUR: number = 5;
const LUNCH_START_HOUR: number = 10;
const SNACK_START_HOUR: number = 14;
const DINNER_START_HOUR: number = 17;
const LATE_START_HOUR: number = 21;
const MICRO_NUTRIENT_IDS: NutrientId[] = ['sugars', 'saturatedFat', 'fiber', 'monounsaturatedFat', 'polyunsaturatedFat', 'transFat',
  'cholesterol', 'sodium', 'potassium', 'calcium', 'magnesium', 'iron', 'zinc', 'phosphorus', 'vitaminC', 'vitaminA', 'vitaminD',
  'vitaminB6', 'vitaminB12', 'niacin'];
const MICRO_COLUMN_WIDTH: string = '50%';
const MICRO_SECTION_LABEL: string = '微量营养素（糖、脂肪酸、纤维、矿物质、维生素等）';
const GRAM_UNIT: string = 'g';
const SOURCE_USER: NutrientSourceKind = 'user';

function inferCategory(hour: number): string {
  if (hour < BREAKFAST_START_HOUR || hour >= LATE_START_HOUR) { return 'late'; }
  if (hour < LUNCH_START_HOUR) { return 'breakfast'; }
  if (hour < SNACK_START_HOUR) { return 'lunch'; }
  return hour < DINNER_START_HOUR ? 'snack' : 'dinner';
}

function itemUnit(id: NutrientId): string {
  return NUTRIENT_UNITS[id];
}

function mealNumericInput(input: string, label: string): number | undefined {
  const text = input.trim();
  if (text.length === 0) { return undefined; }
  const number = Number(text);
  if (!/^(?:\d+(?:\.\d*)?|\.\d+)$/.test(text) || !Number.isFinite(number)) {
    throw new Error(label + '请输入非负数，未知可留空。');
  }
  return number;
}

function mealMetric(value: number | undefined, unit: string): string {
  return value === undefined ? '未知' : formatAmount(value) + ' ' + unit;
}

@Observed
class HealthMealFoodEdit {
  key: string;
  original: MealFood | undefined;
  foodName: string;
  portionText: string;
  gramText: string;
  private readonly texts: Map<NutrientId, string> = new Map<NutrientId, string>();

  constructor(key: string, food: MealFood | undefined) {
    this.key = key;
    this.original = food;
    this.foodName = food === undefined ? '' : food.name;
    this.portionText = food === undefined ? '' : food.portion;
    this.gramText = food !== undefined && food.amount !== undefined && food.amount.unit === GRAM_UNIT ?
      food.amount.amount.toString() : '';
    for (const id of NUTRIENT_IDS) {
      const item = food === undefined ? undefined : findNutrient(food.nutrients, id);
      this.texts.set(id, item === undefined ? '' : item.value.toString());
    }
  }

  textOf(id: NutrientId): string {
    return this.texts.get(id) ?? '';
  }

  setText(id: NutrientId, text: string): void {
    this.texts.set(id, text);
  }

  toFood(): MealFood {
    const name = this.foodName.trim();
    if (name.length === 0) { throw new Error('请填写每项食物名称，或移除空白项。'); }
    const values: NutrientValue[] = [];
    for (const id of NUTRIENT_IDS) {
      const text = this.textOf(id).trim();
      if (text.length === 0) { continue; }
      const number = mealNumericInput(text, NUTRIENT_LABELS[id]);
      if (number === undefined) { continue; }
      const item = this.original === undefined ? undefined : findNutrient(this.original.nutrients, id);
      const unchanged = item !== undefined && item.value === number;
      values.push(nutrientValue(id, number, unchanged ? item.source : SOURCE_USER));
    }
    const nutritionSource = this.original === undefined ? 'unknown' : this.original.nutritionSource;
    const food: MealFood = { name: name, portion: this.portionText.trim(), nutritionSource: nutritionSource };
    if (values.length > 0) food.nutrients = values;
    const gramText = this.gramText.trim();
    if (gramText.length > 0) {
      const grams = mealNumericInput(gramText, '克数');
      if (grams === undefined || grams <= 0) { throw new Error('克数请输入大于 0 的数字。'); }
      food.amount = { amount: grams, unit: GRAM_UNIT };
    } else if (this.original !== undefined && this.original.amount !== undefined) {
      food.amount = this.original.amount;
    }
    if (this.original !== undefined && this.original.dish !== undefined) food.dish = this.original.dish;
    return food;
  }
}

interface HealthMealInput {
  label: string;
  text: string;
  onChange: (text: string) => void;
}

interface HealthMealImage {
  uri: string;
  retained: boolean;
}

interface HealthMealDailySummary {
  summary: MealDaySummary;
  foodCount: number;
}

interface HealthMealMetric {
  caption: string;
  amount: number;
  unit: string;
  missing: number;
  count: number;
}

interface HealthMicroMetric {
  id: NutrientId;
}

@Component
struct HealthMealFoodEditor {
  @ObjectLink food: HealthMealFoodEdit;
  @Prop busy: boolean = false;
  onRemove: () => void = (): void => {};
  @State private microExpanded: boolean = false;

  @Builder
  field($$: HealthMealInput) {
    Column({ space: 4 }) {
      Text($$.label).fontSize(12).fontColor(AppTheme.text('#5B6472'))
      TextInput({ text: $$.text, placeholder: '未知可留空' })
        .height(42)
        .fontSize(14)
        .backgroundColor(AppTheme.inputBackground())
        .accessibilityText($$.label)
        .onChange($$.onChange)
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
  }

  @Builder
  microField($$: HealthMicroMetric) {
    Column({ space: 4 }) {
      Text(NUTRIENT_LABELS[$$.id]).fontSize(12).fontColor(AppTheme.text('#5B6472'))
      TextInput({ text: this.food.textOf($$.id), placeholder: '未知可留空' })
        .height(40)
        .fontSize(14)
        .backgroundColor(AppTheme.inputBackground())
        .accessibilityText(NUTRIENT_LABELS[$$.id])
        .onChange((text: string): void => { this.food.setText($$.id, text); })
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Text('食物').fontSize(14).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F')).layoutWeight(1)
        Button('移除食物', { buttonStyle: ButtonStyleMode.TEXTUAL })
          .height(40)
          .fontColor(AppTheme.text('#CC3948'))
          .enabled(!this.busy)
          .onClick(this.onRemove)
      }.width('100%')
      Row({ space: 8 }) {
        this.field({ label: '名称', text: this.food.foodName, onChange: (text: string): void => {
          this.food.foodName = text;
        } })
        this.field({ label: '份量（原文）', text: this.food.portionText, onChange: (text: string): void => {
          this.food.portionText = text;
        } })
        this.field({ label: '克数', text: this.food.gramText, onChange: (text: string): void => {
          this.food.gramText = text;
        } })
      }.width('100%')
      Row({ space: 8 }) {
        this.field({ label: '热量（kcal）', text: this.food.textOf('calories'), onChange: (text: string): void => {
          this.food.setText('calories', text);
        } })
        this.field({ label: '蛋白质（g）', text: this.food.textOf('protein'), onChange: (text: string): void => {
          this.food.setText('protein', text);
        } })
      }.width('100%')
      Row({ space: 8 }) {
        this.field({ label: '脂肪（g）', text: this.food.textOf('fat'), onChange: (text: string): void => {
          this.food.setText('fat', text);
        } })
        this.field({ label: '碳水（g）', text: this.food.textOf('carbs'), onChange: (text: string): void => {
          this.food.setText('carbs', text);
        } })
      }.width('100%')
      Button(this.microExpanded ? '收起微量营养素' : MICRO_SECTION_LABEL, { buttonStyle: ButtonStyleMode.TEXTUAL })
        .height(36)
        .onClick((): void => { this.microExpanded = !this.microExpanded; })
      if (this.microExpanded) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(MICRO_NUTRIENT_IDS, (id: NutrientId) => {
            this.microField({ id: id })
          }, (id: NutrientId): string => id)
        }.width('100%')
      }
    }
    .width('100%')
    .padding(12)
    .borderRadius(14)
    .backgroundColor(AppTheme.background(Color.White))
    .alignItems(HorizontalAlign.Start)
    .enabled(!this.busy)
  }
}

@Component
export struct HealthMealPanel {
  @Prop @Watch('updateToday') records: MealRecord[] = [];
  onSave: (id: string, draft: MealDraft, imageUris: string[]) => Promise<void> = async (): Promise<void> => {};
  onDelete: (id: string) => Promise<void> = async (): Promise<void> => {};
  onPickImages: () => Promise<string[]> = async (): Promise<string[]> => [];
  loadWeights: () => Promise<WeightRecord[]> = async (): Promise<WeightRecord[]> => [];
  saveWeight: (id: string, version: number, input: WeightSaveInput) => Promise<WeightRecord | null> =
    async (_id: string, _version: number, _input: WeightSaveInput): Promise<WeightRecord | null> => null;
  deleteWeight: (id: string) => Promise<void> = async (): Promise<void> => {};
  loadReport: (type: ReportPeriodType, anchor: string) => Promise<HealthReport> =
    async (_type: ReportPeriodType, _anchor: string): Promise<HealthReport> => { throw new Error('健康报告服务未就绪'); };
  mealRecordsRevision: number = 0;
  weightRecordsRevision: number = 0;

  @State private selectedId: string = '';
  @State private sheetVisible: boolean = false;
  @State private editing: boolean = false;
  @State private creating: boolean = false;
  @State private busy: boolean = false;
  @State private errorText: string = '';
  @State private selectedCategory: string = '';
  @State private eatenText: string = '';
  @State private editFoods: HealthMealFoodEdit[] = [];
  @State private editImages: HealthMealImage[] = [];
  @State private expandedImage: string = '';
  @State private today: HealthMealDailySummary = { summary: summarizeMeals([], ''), foodCount: 0 };
  @State private selectedTab: number = TAB_DIET;
  @State private selectedDate: string = localMealDate(new Date());
  @State private microExpanded: boolean = false;
  @State private weights: WeightRecord[] = [];
  @State private weightsLoading: boolean = false;
  @State private weightsError: string = '';
  private nextFoodKey: number = 0;
  private weightsRevisionLoaded: number = WEIGHTS_NOT_LOADED;

  aboutToAppear(): void {
    this.updateToday();
  }

  private currentMeal(): MealRecord | undefined {
    return this.records.find((record: MealRecord): boolean => record.id === this.selectedId);
  }

  private dayMeals(): MealRecord[] {
    const date = this.selectedDate;
    return this.records.filter((record: MealRecord): boolean => localMealDate(record.eatenAt) === date)
      .sort((left: MealRecord, right: MealRecord): number => left.eatenAt.localeCompare(right.eatenAt));
  }

  /** 不在所选日期的记录：始终列出，避免切换到某一天后看起来像记录丢了。 */
  private otherMeals(): MealRecord[] {
    const date = this.selectedDate;
    return this.records.filter((record: MealRecord): boolean => localMealDate(record.eatenAt) !== date)
      .sort((left: MealRecord, right: MealRecord): number => right.eatenAt.localeCompare(left.eatenAt));
  }

  private updateToday(): void {
    const date = this.selectedDate;
    const summary = summarizeMeals(this.records, date);
    const foodCount = this.records.filter((record: MealRecord): boolean => localMealDate(record.eatenAt) === date)
      .reduce((count: number, record: MealRecord): number => count + record.foods.length, 0);
    this.today = { summary: summary, foodCount: foodCount };
  }

  private microTotals(): NutrientValue[] {
    const totals: NutrientValue[] = [];
    for (const id of MICRO_NUTRIENT_IDS) {
      let sum: number | undefined = undefined;
      for (const record of this.dayMeals()) {
        for (const food of record.foods) {
          const item = findNutrient(food.nutrients, id);
          if (item !== undefined) sum = (sum ?? 0) + item.value;
        }
      }
      if (sum !== undefined) totals.push(nutrientValue(id, sum, SOURCE_USER));
    }
    return totals;
  }

  private historyCalories(record: MealRecord): string {
    const foods = record.foods.filter((food: MealFood): boolean => food.calories !== undefined);
    if (foods.length === 0) { return '热量未知'; }
    const total = foods.reduce((sum: number, food: MealFood): number => sum + (food.calories ?? 0), 0);
    const estimate = foods.some((food: MealFood): boolean => food.nutritionSource === 'estimate');
    return '已记录 ' + mealMetric(total, 'kcal') + (estimate ? ' · 含估算' : '');
  }

  private addFood(): void {
    this.editFoods = this.editFoods.concat([new HealthMealFoodEdit((++this.nextFoodKey).toString(), undefined)]);
  }

  private removeFood(key: string): void {
    this.editFoods = this.editFoods.filter((food: HealthMealFoodEdit): boolean => food.key !== key);
  }

  private openMeal(id: string): void {
    this.selectedId = id;
    this.editing = false;
    this.creating = false;
    this.errorText = '';
    this.expandedImage = '';
    this.sheetVisible = true;
  }

  private startEdit(record: MealRecord): void {
    const meal = copyMeal(record);
    this.selectedCategory = meal.category;
    this.eatenText = localDateTimeLabel(meal.eatenAt);
    this.editFoods = meal.foods.map((food: MealFood): HealthMealFoodEdit =>
      new HealthMealFoodEdit((++this.nextFoodKey).toString(), food));
    this.editImages = meal.attachments.map((attachment: MealAttachment): HealthMealImage =>
      ({ uri: attachment.path, retained: true }));
    this.errorText = '';
    this.expandedImage = '';
    this.creating = false;
    this.editing = true;
  }

  private startCreate(): void {
    const now = new Date();
    this.selectedId = '';
    this.selectedCategory = inferCategory(now.getHours());
    this.eatenText = this.selectedDate + ' ' + now.getHours().toString().padStart(2, '0') + ':' +
      now.getMinutes().toString().padStart(2, '0');
    this.editFoods = [new HealthMealFoodEdit((++this.nextFoodKey).toString(), undefined)];
    this.editImages = [];
    this.errorText = '';
    this.expandedImage = '';
    this.sheetVisible = true;
    this.editing = false;
    this.creating = true;
  }

  private removeImage(uri: string): void {
    this.editImages = this.editImages.filter((image: HealthMealImage): boolean => image.uri !== uri);
    if (this.expandedImage === uri) { this.expandedImage = ''; }
  }

  private async pickImages(replaceUri: string = ''): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.errorText = '';
    try {
      const uris = await this.onPickImages();
      if (uris.length === 0) { return; }
      if (replaceUri.length > 0 && !uris.includes(replaceUri)) { this.removeImage(replaceUri); }
      for (const uri of uris) {
        if (!this.editImages.some((image: HealthMealImage): boolean => image.uri === uri)) {
          this.editImages = this.editImages.concat([{ uri: uri, retained: false }]);
        }
      }
    } catch (error) {
      this.errorText = '选取图片失败，请重试。';
    } finally {
      this.busy = false;
    }
  }

  private editedMealTime(): string {
    const text = this.eatenText.trim();
    const parsed = parseLocalDateTime(text);
    if (parsed === undefined) { throw new Error('请按 YYYY-MM-DD HH:mm 填写有效的用餐时间。'); }
    return parsed;
  }

  private async saveMeal(): Promise<void> {
    const record = this.currentMeal();
    if (this.busy || (!this.creating && record === undefined)) { return; }
    this.busy = true;
    this.errorText = '';
    try {
      if (this.editFoods.length === 0) { throw new Error('请至少添加一项食物。'); }
      const draft: MealDraft = {
        category: this.selectedCategory,
        eatenAt: this.editedMealTime(),
        foods: this.editFoods.map((food: HealthMealFoodEdit): MealFood => food.toFood()),
        attachments: (record === undefined ? [] : record.attachments).filter((item: MealAttachment): boolean =>
          this.editImages.some((image: HealthMealImage): boolean => image.retained && image.uri === item.path)),
        source: record === undefined ? RECORD_SOURCE_MANUAL : record.source,
        sourceKey: record === undefined ? RECORD_SOURCE_MANUAL + SOURCE_KEY_SEPARATOR + new Date().getTime().toString() : record.sourceKey,
        notes: record === undefined ? undefined : record.notes
      };
      const images = this.editImages.filter((image: HealthMealImage): boolean => !image.retained)
        .map((image: HealthMealImage): string => image.uri);
      await this.onSave(record === undefined ? '' : record.id, draft, images);
      this.editing = false;
      this.creating = false;
      this.expandedImage = '';
      this.sheetVisible = false;
    } catch (error) {
      this.errorText = (error as Error).message || '保存失败，请重试。';
    } finally {
      this.busy = false;
    }
  }

  private confirmDelete(id: string): void {
    this.getUIContext().showAlertDialog({
      title: '删除用餐记录',
      message: '确定删除这餐及其图片吗？',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '删除', action: (): void => { this.deleteMeal(id); } }
    });
  }

  private async deleteMeal(id: string): Promise<void> {
    if (this.busy || id !== this.selectedId) { return; }
    this.busy = true;
    this.errorText = '';
    try {
      await this.onDelete(id);
      this.sheetVisible = false;
    } catch (error) {
      this.errorText = (error as Error).message || '删除失败，请重试。';
    } finally {
      this.busy = false;
    }
  }

  private async refreshWeights(): Promise<void> {
    this.weightsLoading = true;
    this.weightsError = '';
    try {
      const records = await this.loadWeights();
      this.weights = records;
      this.weightsRevisionLoaded = this.weightRecordsRevision;
    } catch (error) {
      this.weightsError = (error as Error).message || '读取失败';
    } finally {
      this.weightsLoading = false;
    }
  }

  private onTabShown(index: number): void {
    this.selectedTab = index;
    if (index === TAB_WEIGHT && (this.weightsRevisionLoaded !== this.weightRecordsRevision || this.weightsError.length > 0)) {
      this.refreshWeights();
    }
  }

  private shiftDay(direction: number): void {
    this.selectedDate = shiftDateKey(this.selectedDate, direction);
    this.updateToday();
  }

  private reportRevision(): number {
    return this.mealRecordsRevision + this.weightRecordsRevision;
  }

  @Builder metric($$: HealthMealMetric) {
    Column({ space: 4 }) {
      Text($$.caption).fontSize(12).fontColor(AppTheme.text('#5B6472'))
      Text($$.count === 0 || $$.count === $$.missing ? '未知' : mealMetric($$.amount, $$.unit))
        .fontSize(18).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
      Text('缺失 ' + $$.missing.toString() + ' 项').fontSize(12).fontColor(AppTheme.text('#5B6472'))
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder microRow($$: HealthMicroMetric) {
    Text(NUTRIENT_LABELS[$$.id] + '  ' + this.microTotalLabel($$.id)).fontSize(13).fontColor(AppTheme.text('#5B6472'))
  }

  private microTotalLabel(id: NutrientId): string {
    let sum: number | undefined = undefined;
    for (const item of this.microTotals()) {
      if (item.id === id) sum = item.value;
    }
    return sum === undefined ? '暂无数据' : formatAmount(sum) + ' ' + itemUnit(id);
  }

  @Builder dailySummary() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        Button('‹', { buttonStyle: ButtonStyleMode.NORMAL }).height(36).width(40)
          .onClick((): void => { this.shiftDay(PREVIOUS_STEP); })
        Text(this.selectedDate === localMealDate(new Date()) ? '今天 · ' + this.selectedDate : this.selectedDate)
          .fontSize(16).fontWeight(FontWeight.Bold).fontColor(AppTheme.text('#11182F')).layoutWeight(1).textAlign(TextAlign.Center)
        Button('›', { buttonStyle: ButtonStyleMode.NORMAL }).height(36).width(40)
          .onClick((): void => { this.shiftDay(NEXT_STEP); })
      }.width('100%')
      Text(this.today.summary.mealCount.toString() + ' 餐 · 已记录合计' +
        (this.today.summary.estimated ? ' · 含估算' : ''))
        .fontSize(12).fontColor(AppTheme.text('#5B6472')).width('100%')
      Row({ space: 12 }) {
        this.metric({ caption: '热量', amount: this.today.summary.calories, unit: 'kcal',
          missing: this.today.summary.missingCalories, count: this.today.foodCount })
        this.metric({ caption: '蛋白质', amount: this.today.summary.protein, unit: 'g',
          missing: this.today.summary.missingProtein, count: this.today.foodCount })
      }.width('100%')
      Row({ space: 12 }) {
        this.metric({ caption: '脂肪', amount: this.today.summary.fat, unit: 'g',
          missing: this.today.summary.missingFat, count: this.today.foodCount })
        this.metric({ caption: '碳水', amount: this.today.summary.carbs, unit: 'g',
          missing: this.today.summary.missingCarbs, count: this.today.foodCount })
      }.width('100%')
      Button(this.microExpanded ? '收起微量营养素' : MICRO_SECTION_LABEL, { buttonStyle: ButtonStyleMode.TEXTUAL })
        .height(36)
        .onClick((): void => { this.microExpanded = !this.microExpanded; })
      if (this.microExpanded) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(MICRO_NUTRIENT_IDS, (id: NutrientId) => {
            Column() {
              this.microRow({ id: id })
            }.width(MICRO_COLUMN_WIDTH).padding({ top: 2, bottom: 2 })
          }, (id: NutrientId): string => id)
        }.width('100%')
      }
      Text('营养建议').fontSize(14).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
      Text(mealAdvice(this.today.summary)).fontSize(13).lineHeight(20).fontColor(AppTheme.text('#5B6472'))
      Button('补记一餐', { buttonStyle: ButtonStyleMode.NORMAL }).height(42).width('100%').enabled(!this.busy)
        .onClick((): void => { this.startCreate(); })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .borderRadius(16)
    .backgroundColor(AppTheme.background(Color.White))
  }

  @Builder historyCard(record: MealRecord) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Text(mealCategoryLabel(record.category)).fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(AppTheme.text('#008866'))
          Text(localDateTimeLabel(record.eatenAt)).fontSize(12).fontColor(AppTheme.text('#5B6472'))
        }.width('100%')
        Text(record.foods.map((food: MealFood): string => food.name).join('、'))
          .fontSize(15).fontColor(AppTheme.text('#11182F')).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.historyCalories(record)).fontSize(12).fontColor(AppTheme.text('#5B6472'))
      }.width('100%').alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(14)
    .borderRadius(14)
    .backgroundColor(AppTheme.background(Color.White))
    .onClick((): void => { this.openMeal(record.id); })
  }

  @Builder photo(uri: string) {
    Column() {
      GalleryPreviewImage({
        source: uri.startsWith('/') ? fileUri.getUriFromPath(uri) : uri,
        imageId: uri,
        fit: this.expandedImage === uri ? ImageFit.Contain : ImageFit.Cover
      })
    }
    .width(this.expandedImage === uri ? '100%' : 84)
    .height(this.expandedImage === uri ? 320 : 84)
    .borderRadius(10)
    .clip(true)
    .accessibilityText(this.expandedImage === uri ? '收起图片' : '查看大图')
    .onClick((): void => { this.expandedImage = this.expandedImage === uri ? '' : uri; })
  }

  @Builder nutrientLine(food: MealFood) {
    Column({ space: 2 }) {
      Text('热量 ' + mealMetric(food.calories, 'kcal') + '  ·  蛋白质 ' + mealMetric(food.protein, 'g'))
        .fontSize(13).fontColor(AppTheme.text('#5B6472'))
      Text('脂肪 ' + mealMetric(food.fat, 'g') + '  ·  碳水 ' + mealMetric(food.carbs, 'g'))
        .fontSize(13).fontColor(AppTheme.text('#5B6472'))
      ForEach(this.foodMicroValues(food), (item: NutrientValue) => {
        Text(NUTRIENT_LABELS[item.id] + ' ' + formatAmount(item.value) + ' ' + item.unit + ' · ' + NUTRIENT_SOURCE_LABELS[item.source])
          .fontSize(12).fontColor(AppTheme.text('#5B6472'))
      }, (item: NutrientValue): string => item.id)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  private foodMicroValues(food: MealFood): NutrientValue[] {
    return (food.nutrients ?? []).filter((item: NutrientValue): boolean => MICRO_NUTRIENT_IDS.indexOf(item.id) >= 0);
  }

  private foodSourceLabel(food: MealFood): string {
    const sources: string[] = [];
    for (const item of food.nutrients ?? []) {
      const label = NUTRIENT_SOURCE_LABELS[item.source];
      if (sources.indexOf(label) < 0) sources.push(label);
    }
    return sources.length === 0 ? '营养未知' : sources.join('、');
  }

  @Builder savedMeal(record: MealRecord) {
    Text('用餐时间  ' + localDateTimeLabel(record.eatenAt)).fontSize(14).fontColor(AppTheme.text('#11182F'))
    ForEach(record.foods, (food: MealFood) => {
      Column({ space: 6 }) {
        Text(food.name + (food.portion.length > 0 ? ' · ' + food.portion : '') + (food.amount === undefined ? '' :
          ' · ' + formatAmount(food.amount.amount) + food.amount.unit))
          .fontSize(15).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
        this.nutrientLine(food)
        if (food.nutritionSource === 'estimate') {
          Text('含估算').fontSize(12).fontColor(AppTheme.text('#A76313'))
        }
        Text('来源：' + this.foodSourceLabel(food)).fontSize(12).fontColor(AppTheme.text('#5B6472'))
      }
      .width('100%').alignItems(HorizontalAlign.Start).padding(12).borderRadius(14)
      .backgroundColor(AppTheme.background(Color.White))
    }, (food: MealFood, index: number): string => record.id + '-' + record.updatedAt + '-' + index.toString())
    if (record.attachments.length > 0) {
      Text('图片').fontSize(14).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(record.attachments, (attachment: MealAttachment) => {
          Column() { this.photo(attachment.path) }.margin({ right: 6, bottom: 6 })
        }, (attachment: MealAttachment): string => attachment.path)
      }.width('100%')
    }
    if ((record.notes ?? '').length > 0) {
      Text(record.notes ?? '').fontSize(13).fontColor(AppTheme.text('#5B6472'))
    }
    Row({ space: 8 }) {
      Button('编辑').layoutWeight(1).onClick((): void => { this.startEdit(record); })
      Button('删除', { buttonStyle: ButtonStyleMode.TEXTUAL }).fontColor(AppTheme.text('#CC3948')).layoutWeight(1)
        .onClick((): void => { this.confirmDelete(record.id); })
    }.width('100%').enabled(!this.busy)
  }

  @Builder mealEditor() {
    Text('类别').fontSize(14).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(MEAL_CATEGORIES, (category: string) => {
        Button(mealCategoryLabel(category), {
          buttonStyle: this.selectedCategory === category ? ButtonStyleMode.EMPHASIZED : ButtonStyleMode.NORMAL
        })
          .height(40)
          .margin({ right: 6, bottom: 6 })
          .onClick((): void => { this.selectedCategory = category; })
      }, (category: string): string => category)
    }.width('100%').enabled(!this.busy)
    Text('用餐时间（YYYY-MM-DD HH:mm）').fontSize(14).fontColor(AppTheme.text('#11182F'))
    TextInput({ text: this.eatenText, placeholder: 'YYYY-MM-DD HH:mm' })
      .backgroundColor(AppTheme.inputBackground()).height(44).enabled(!this.busy)
      .accessibilityText('用餐时间')
      .onChange((text: string): void => { this.eatenText = text; })
    Text('食物与营养 · 未知数值可留空').fontSize(14).fontColor(AppTheme.text('#11182F'))
    ForEach(this.editFoods, (food: HealthMealFoodEdit) => {
      HealthMealFoodEditor({ food: food, busy: this.busy, onRemove: (): void => { this.removeFood(food.key); } })
    }, (food: HealthMealFoodEdit): string => food.key)
    Button('添加食物', { buttonStyle: ButtonStyleMode.NORMAL }).height(42).enabled(!this.busy)
      .onClick((): void => { this.addFood(); })
    Text('图片').fontSize(14).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
    ForEach(this.editImages, (image: HealthMealImage) => {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        this.photo(image.uri)
        Button('替换', { buttonStyle: ButtonStyleMode.TEXTUAL }).height(42).enabled(!this.busy)
          .onClick((): void => { this.pickImages(image.uri); })
        Button('移除图片', { buttonStyle: ButtonStyleMode.TEXTUAL }).height(42).enabled(!this.busy)
          .fontColor(AppTheme.text('#CC3948')).onClick((): void => { this.removeImage(image.uri); })
      }.width('100%')
    }, (image: HealthMealImage): string => image.uri)
    Button('添加图片', { buttonStyle: ButtonStyleMode.NORMAL }).height(42).enabled(!this.busy)
      .onClick((): void => { this.pickImages(); })
    Row({ space: 8 }) {
      Button('取消', { buttonStyle: ButtonStyleMode.NORMAL }).layoutWeight(1)
        .onClick((): void => {
          this.editing = false; this.creating = false; this.errorText = ''; this.expandedImage = ''; this.sheetVisible = false;
        })
      Button(this.busy ? '处理中…' : (this.creating ? '保存记录' : '保存更新')).layoutWeight(1)
        .onClick((): void => { this.saveMeal(); })
    }.width('100%').enabled(!this.busy)
  }

  @Builder mealDetail(record: MealRecord) {
    Text(mealCategoryLabel(record.category))
      .fontSize(22).fontWeight(FontWeight.Bold).fontColor(AppTheme.text('#11182F'))
    Text('首次记录  ' + localDateTimeLabel(record.createdAt)).fontSize(12).fontColor(AppTheme.text('#5B6472'))
    if (record.updatedAt !== record.createdAt) {
      Text('最近更新  ' + localDateTimeLabel(record.updatedAt)).fontSize(12).fontColor(AppTheme.text('#5B6472'))
    }
    if (this.editing) {
      this.mealEditor()
    } else {
      this.savedMeal(record)
    }
    if (this.errorText.length > 0) {
      Text(this.errorText).fontSize(14).fontColor(AppTheme.text('#CC3948')).accessibilityDescription('操作未完成')
    }
  }

  @Builder detailSheet() {
    Scroll() {
      Column({ space: 10 }) {
        if (this.creating) {
          Text('补记一餐').fontSize(22).fontWeight(FontWeight.Bold).fontColor(AppTheme.text('#11182F'))
          this.mealEditor()
          if (this.errorText.length > 0) {
            Text(this.errorText).fontSize(14).fontColor(AppTheme.text('#CC3948')).accessibilityDescription('操作未完成')
          }
        } else if (this.currentMeal() !== undefined) {
          this.mealDetail(this.currentMeal() as MealRecord)
        }
      }
      .width('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 10, bottom: 28 })
    }.width('100%').height('100%')
  }

  @Builder dietTab() {
    Column({ space: 10 }) {
      this.dailySummary()
      Text('当日用餐').fontSize(16).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
      if (this.dayMeals().length === 0) {
        Text('暂无数据').fontSize(13).fontColor(AppTheme.text('#5B6472'))
      }
      ForEach(this.dayMeals(), (record: MealRecord) => {
        this.historyCard(record)
      }, (record: MealRecord): string => record.id + '-' + record.updatedAt)
      if (this.otherMeals().length > 0) {
        Text('其他日期的记录 · ' + this.otherMeals().length.toString() + ' 餐').fontSize(16).fontWeight(FontWeight.Medium)
          .fontColor(AppTheme.text('#11182F')).margin({ top: 6 })
        ForEach(this.otherMeals(), (record: MealRecord) => {
          this.historyCard(record)
        }, (record: MealRecord): string => record.id + '-' + record.updatedAt)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        ForEach(HEALTH_TABS, (tab: HealthTab) => {
          Button(tab.label, { buttonStyle: this.selectedTab === tab.index ? ButtonStyleMode.EMPHASIZED : ButtonStyleMode.NORMAL })
            .layoutWeight(1)
            .height(38)
            .onClick((): void => { this.onTabShown(tab.index); })
        }, (tab: HealthTab): string => tab.label)
      }.width('100%')
      if (this.selectedTab === TAB_WEIGHT) {
        HealthWeightPanel({ records: this.weights, loading: this.weightsLoading, loadError: this.weightsError,
          onSave: (id: string, version: number, input: WeightSaveInput): Promise<WeightRecord | null> => this.saveWeight(id, version, input),
          onDelete: (id: string): Promise<void> => this.deleteWeight(id),
          onReload: (): void => { this.refreshWeights(); } })
      } else if (this.selectedTab === TAB_REPORT) {
        HealthReportPanel({ loadReport: this.loadReport, recordsRevision: this.reportRevision() })
      } else {
        this.dietTab()
      }
    }
    .width('92%')
    .margin({ top: 16 })
    .alignItems(HorizontalAlign.Start)
    .bindSheet($$this.sheetVisible, this.detailSheet, {
      height: SheetSize.LARGE,
      backgroundColor: AppTheme.pageBackground(),
      onWillDismiss: (action: DismissSheetAction): void => {
        if (!this.busy) { action.dismiss(); }
      }
    })
  }
}
