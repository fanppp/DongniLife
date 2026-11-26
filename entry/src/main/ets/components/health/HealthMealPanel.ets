import { fileUri } from '@kit.CoreFileKit';
import {
  MEAL_CATEGORIES, MealAttachment, MealDaySummary, MealDraft, MealFood, MealRecord, copyMeal,
  localMealDate, mealAdvice, mealCategoryLabel, summarizeMeals
} from '../../domain/health/MealModels';
import { AppTheme } from '../../utils/AppTheme';
import { GalleryPreviewImage } from '../GalleryPreviewImage';

function localMealDateTime(date: Date): string {
  return localMealDate(date) + ' ' + date.getHours().toString().padStart(2, '0') + ':' +
    date.getMinutes().toString().padStart(2, '0');
}

function mealTimeLabel(timestamp: string): string {
  const date = new Date(timestamp);
  return Number.isFinite(date.getTime()) ? localMealDateTime(date) : timestamp;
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
  return value === undefined ? '未知' : value.toFixed(1).replace(/\.0$/, '') + ' ' + unit;
}

@Observed
class HealthMealFoodEdit {
  key: string;
  original: MealFood;
  foodName: string;
  portionText: string;
  calorieText: string;
  proteinText: string;
  fatText: string;
  carbText: string;

  constructor(key: string, food: MealFood) {
    this.key = key;
    this.original = food;
    this.foodName = food.name;
    this.portionText = food.portion;
    this.calorieText = food.calories?.toString() ?? '';
    this.proteinText = food.protein?.toString() ?? '';
    this.fatText = food.fat?.toString() ?? '';
    this.carbText = food.carbs?.toString() ?? '';
  }

  toFood(): MealFood {
    const name = this.foodName.trim();
    if (name.length === 0) { throw new Error('请填写每项食物名称，或移除空白项。'); }
    const calories = mealNumericInput(this.calorieText, '热量');
    const protein = mealNumericInput(this.proteinText, '蛋白质');
    const fat = mealNumericInput(this.fatText, '脂肪');
    const carbs = mealNumericInput(this.carbText, '碳水');
    const keepsEstimate = this.original.nutritionSource === 'estimate' && (
      (calories !== undefined && calories === this.original.calories) ||
      (protein !== undefined && protein === this.original.protein) ||
      (fat !== undefined && fat === this.original.fat) ||
      (carbs !== undefined && carbs === this.original.carbs));
    let nutritionSource = 'unknown';
    if (keepsEstimate) { nutritionSource = 'estimate'; }
    else if (calories !== undefined || protein !== undefined || fat !== undefined || carbs !== undefined) {
      nutritionSource = 'user';
    }
    return {
      name: name, portion: this.portionText.trim(), calories: calories,
      protein: protein, fat: fat, carbs: carbs, nutritionSource: nutritionSource
    };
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

@Component
struct HealthMealFoodEditor {
  @ObjectLink food: HealthMealFoodEdit;
  @Prop busy: boolean = false;
  onRemove: () => void = (): void => {};

  @Builder field($$: HealthMealInput) {
    Column({ space: 4 }) {
      Text($$.label).fontSize(12).fontColor(AppTheme.text('#5B6472'))
      TextInput({ text: $$.text, placeholder: $$.label })
        .height(42)
        .fontSize(14)
        .backgroundColor(AppTheme.inputBackground())
        .accessibilityText($$.label)
        .onChange($$.onChange)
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
          .onClick(this.onRemove)
      }.width('100%')
      Row({ space: 8 }) {
        this.field({ label: '名称', text: this.food.foodName, onChange: (text: string): void => {
          this.food.foodName = text;
        } })
        this.field({ label: '份量', text: this.food.portionText, onChange: (text: string): void => {
          this.food.portionText = text;
        } })
      }.width('100%')
      Row({ space: 8 }) {
        this.field({ label: '热量（kcal）', text: this.food.calorieText, onChange: (text: string): void => {
          this.food.calorieText = text;
        } })
        this.field({ label: '蛋白质（g）', text: this.food.proteinText, onChange: (text: string): void => {
          this.food.proteinText = text;
        } })
      }.width('100%')
      Row({ space: 8 }) {
        this.field({ label: '脂肪（g）', text: this.food.fatText, onChange: (text: string): void => {
          this.food.fatText = text;
        } })
        this.field({ label: '碳水（g）', text: this.food.carbText, onChange: (text: string): void => {
          this.food.carbText = text;
        } })
      }.width('100%')
      if (this.food.original.nutritionSource === 'estimate') {
        Text('保留的原营养估值仍标为估算。').fontSize(12).fontColor(AppTheme.text('#5B6472'))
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

  @State private selectedId: string = '';
  @State private sheetVisible: boolean = false;
  @State private editing: boolean = false;
  @State private busy: boolean = false;
  @State private errorText: string = '';
  @State private selectedCategory: string = '';
  @State private eatenText: string = '';
  @State private editFoods: HealthMealFoodEdit[] = [];
  @State private editImages: HealthMealImage[] = [];
  @State private expandedImage: string = '';
  @State private today: HealthMealDailySummary = { summary: summarizeMeals([], ''), foodCount: 0 };
  private nextFoodKey: number = 0;

  aboutToAppear(): void {
    this.updateToday();
  }

  private currentMeal(): MealRecord | undefined {
    return this.records.find((record: MealRecord): boolean => record.id === this.selectedId);
  }

  private orderedMeals(): MealRecord[] {
    return this.records.slice().sort((left: MealRecord, right: MealRecord): number =>
      new Date(right.eatenAt).getTime() - new Date(left.eatenAt).getTime());
  }

  private updateToday(): void {
    const date = localMealDate(new Date());
    const summary = summarizeMeals(this.records, date);
    const foodCount = this.records.filter((record: MealRecord): boolean => localMealDate(record.eatenAt) === date)
      .reduce((count: number, record: MealRecord): number => count + record.foods.length, 0);
    this.today = { summary: summary, foodCount: foodCount };
  }

  private historyCalories(record: MealRecord): string {
    const foods = record.foods.filter((food: MealFood): boolean => food.calories !== undefined);
    if (foods.length === 0) { return '热量未知'; }
    const total = foods.reduce((sum: number, food: MealFood): number => sum + (food.calories ?? 0), 0);
    const estimate = foods.some((food: MealFood): boolean => food.nutritionSource === 'estimate');
    return '已知 ' + mealMetric(total, 'kcal') + (estimate ? ' · 含估算' : '');
  }

  private addFood(): void {
    this.editFoods = this.editFoods.concat([
      new HealthMealFoodEdit((++this.nextFoodKey).toString(), { name: '', portion: '', nutritionSource: 'unknown' })
    ]);
  }

  private removeFood(key: string): void {
    this.editFoods = this.editFoods.filter((food: HealthMealFoodEdit): boolean => food.key !== key);
  }

  private openMeal(id: string): void {
    this.selectedId = id;
    this.editing = false;
    this.errorText = '';
    this.expandedImage = '';
    this.sheetVisible = true;
  }

  private startEdit(record: MealRecord): void {
    const meal = copyMeal(record);
    this.selectedCategory = meal.category;
    this.eatenText = mealTimeLabel(meal.eatenAt);
    this.editFoods = meal.foods.map((food: MealFood): HealthMealFoodEdit =>
      new HealthMealFoodEdit((++this.nextFoodKey).toString(), food));
    this.editImages = meal.attachments.map((attachment: MealAttachment): HealthMealImage =>
      ({ uri: attachment.path, retained: true }));
    this.errorText = '';
    this.expandedImage = '';
    this.editing = true;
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

  private editedMealTime(original: string): string {
    const text = this.eatenText.trim();
    if (text === mealTimeLabel(original)) { return original; }
    if (!/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$/.test(text)) {
      throw new Error('请按 YYYY-MM-DD HH:mm 填写用餐时间。');
    }
    const date = new Date(text.replace(' ', 'T') + ':00');
    if (!Number.isFinite(date.getTime()) || localMealDateTime(date) !== text) {
      throw new Error('请选择有效的用餐日期和时间。');
    }
    return date.toISOString();
  }

  private async saveMeal(): Promise<void> {
    const record = this.currentMeal();
    if (this.busy || record === undefined) { return; }
    this.busy = true;
    this.errorText = '';
    try {
      if (this.editFoods.length === 0) { throw new Error('请至少添加一项食物。'); }
      const draft: MealDraft = {
        category: this.selectedCategory,
        eatenAt: this.editedMealTime(record.eatenAt),
        foods: this.editFoods.map((food: HealthMealFoodEdit): MealFood => food.toFood()),
        attachments: record.attachments.filter((item: MealAttachment): boolean =>
          this.editImages.some((image: HealthMealImage): boolean => image.retained && image.uri === item.path)),
        source: record.source,
        sourceKey: record.sourceKey,
        notes: record.notes
      };
      const images = this.editImages.filter((image: HealthMealImage): boolean => !image.retained)
        .map((image: HealthMealImage): string => image.uri);
      await this.onSave(record.id, draft, images);
      this.editing = false;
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

  @Builder dailySummary() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        Text('今日营养').fontSize(18).fontWeight(FontWeight.Bold).fontColor(AppTheme.text('#11182F'))
        Text(this.today.summary.mealCount.toString() + ' 餐 · 已知合计' +
          (this.today.summary.estimated ? ' · 含估算' : ''))
          .fontSize(12).fontColor(AppTheme.text('#5B6472'))
      }.width('100%')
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
      Text('营养建议').fontSize(14).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
      Text(mealAdvice(this.today.summary)).fontSize(13).lineHeight(20).fontColor(AppTheme.text('#5B6472'))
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
          Text(mealTimeLabel(record.eatenAt)).fontSize(12).fontColor(AppTheme.text('#5B6472'))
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

  @Builder savedMeal(record: MealRecord) {
    Text('用餐时间  ' + mealTimeLabel(record.eatenAt)).fontSize(14).fontColor(AppTheme.text('#11182F'))
    ForEach(record.foods, (food: MealFood) => {
      Column({ space: 6 }) {
        Text(food.name + (food.portion.length > 0 ? ' · ' + food.portion : ''))
          .fontSize(15).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
        Text('热量 ' + mealMetric(food.calories, 'kcal') + '  ·  蛋白质 ' + mealMetric(food.protein, 'g'))
          .fontSize(13).fontColor(AppTheme.text('#5B6472'))
        Text('脂肪 ' + mealMetric(food.fat, 'g') + '  ·  碳水 ' + mealMetric(food.carbs, 'g'))
          .fontSize(13).fontColor(AppTheme.text('#5B6472'))
        if (food.nutritionSource === 'estimate') {
          Text('含估算').fontSize(12).fontColor(AppTheme.text('#A76313'))
        }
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
      Button('取消编辑', { buttonStyle: ButtonStyleMode.NORMAL }).layoutWeight(1)
        .onClick((): void => { this.editing = false; this.errorText = ''; this.expandedImage = ''; })
      Button(this.busy ? '处理中…' : '保存更新').layoutWeight(1)
        .onClick((): void => { this.saveMeal(); })
    }.width('100%').enabled(!this.busy)
  }

  @Builder mealDetail(record: MealRecord) {
    Text((this.editing ? '编辑' : '') + mealCategoryLabel(record.category))
      .fontSize(22).fontWeight(FontWeight.Bold).fontColor(AppTheme.text('#11182F'))
    Text('首次记录  ' + mealTimeLabel(record.createdAt)).fontSize(12).fontColor(AppTheme.text('#5B6472'))
    if (record.updatedAt !== record.createdAt) {
      Text('最近更新  ' + mealTimeLabel(record.updatedAt)).fontSize(12).fontColor(AppTheme.text('#5B6472'))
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
        if (this.currentMeal() !== undefined) {
          this.mealDetail(this.currentMeal() as MealRecord)
        }
      }
      .width('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 10, bottom: 28 })
    }.width('100%').height('100%')
  }

  build() {
    Column({ space: 10 }) {
      this.dailySummary()
      Text('用餐历史').fontSize(16).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
        .margin({ top: 6 })
      if (this.records.length === 0) {
        Text('还没有用餐记录。').fontSize(13).fontColor(AppTheme.text('#5B6472'))
      }
      ForEach(this.orderedMeals(), (record: MealRecord) => {
        this.historyCard(record)
      }, (record: MealRecord): string => record.id + '-' + record.updatedAt)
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
