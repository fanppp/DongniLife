import { formatWeight, localDateTimeLabel, parseLocalDateTime } from '../../domain/health/HealthFormat';
import { weightMovingAverage, weightTrend } from '../../domain/health/HealthReport';
import type { WeightTrendPoint } from '../../domain/health/HealthReport';
import { latestWeight } from '../../domain/health/WeightModels';
import type { WeightRecord, WeightSaveInput } from '../../domain/health/WeightModels';
import { AppTheme } from '../../utils/AppTheme';

const CHART_HEIGHT: number = 120;
const CHART_BAR_WIDTH: number = 6;
const CHART_MOVING_WIDTH: number = 3;
const MIN_BAR_HEIGHT: number = 6;
const CHART_DATE_LABEL_SPAN: number = 5;
const CHART_PADDING_RATIO: number = 0.1;
const CHART_RANGE_RATIO: number = 1 - CHART_PADDING_RATIO * 2;
const CHART_HALF: number = 0.5;
const EMPTY_RANGE_HEIGHT: number = CHART_HEIGHT * CHART_HALF;
const UI_SOURCE_KEY_PREFIX: string = 'ui:';
const SOURCE_KEY_SEPARATOR: string = ':';

interface WeightTrendBar {
  date: string;
  averageHeight: number;
  movingHeight: number;
  hasValue: boolean;
}

@Component
export struct HealthWeightPanel {
  @Prop @Watch('onRecordsChanged') records: WeightRecord[] = [];
  @Prop loading: boolean = false;
  @Prop loadError: string = '';
  onSave: (id: string, version: number, input: WeightSaveInput) => Promise<WeightRecord | null> =
    async (_id: string, _version: number, _input: WeightSaveInput): Promise<WeightRecord | null> => null;
  onDelete: (id: string) => Promise<void> = async (): Promise<void> => {};
  onReload: () => void = (): void => {};
  @State private trend: WeightTrendPoint[] = [];
  @State private bars: WeightTrendBar[] = [];
  @State private editorVisible: boolean = false;
  @State private editingId: string = '';
  @State private editingVersion: number = 0;
  @State private kgText: string = '';
  @State private timeText: string = '';
  @State private noteText: string = '';
  @State private busy: boolean = false;
  @State private errorText: string = '';

  aboutToAppear(): void {
    this.onRecordsChanged();
  }

  private onRecordsChanged(): void {
    const points = weightTrend(this.records, new Date());
    this.trend = points;
    this.bars = points.map((point: WeightTrendPoint): WeightTrendBar => this.barOf(point, points));
  }

  private barOf(point: WeightTrendPoint, points: WeightTrendPoint[]): WeightTrendBar {
    let min = Number.MAX_VALUE;
    let max = -Number.MAX_VALUE;
    for (const item of points) {
      min = Math.min(min, item.average ?? Number.MAX_VALUE, item.moving ?? Number.MAX_VALUE);
      max = Math.max(max, item.average ?? -Number.MAX_VALUE, item.moving ?? -Number.MAX_VALUE);
    }
    const span = max - min;
    const scale = (value: number | undefined): number => value === undefined ? 0 :
      span <= 0 ? EMPTY_RANGE_HEIGHT : MIN_BAR_HEIGHT + (value - min) / span * (CHART_HEIGHT - MIN_BAR_HEIGHT) * CHART_RANGE_RATIO;
    return {
      date: point.date, hasValue: point.average !== undefined,
      averageHeight: scale(point.average), movingHeight: scale(point.moving)
    };
  }

  private latestLabel(): string {
    const latest = latestWeight(this.records);
    return latest === undefined ? '还没有体重记录' : '最新 ' + formatWeight(latest.kg) + ' kg · ' + localDateTimeLabel(latest.measuredAt);
  }

  private todayAverage(): string {
    const today = this.trend.length > 0 ? this.trend[this.trend.length - 1] : undefined;
    return formatWeight(today === undefined ? undefined : today.average) + ' kg';
  }

  private movingLabel(): string {
    let last: WeightTrendPoint | undefined = undefined;
    for (const point of this.trend) {
      if (point.moving !== undefined) last = point;
    }
    return last === undefined ? '暂无数据' : formatWeight(last.moving) + ' kg（覆盖 ' + last.movingDays.toString() + ' 天）';
  }

  private startCreate(): void {
    this.editingId = '';
    this.editingVersion = 0;
    this.kgText = '';
    this.noteText = '';
    this.timeText = localDateTimeLabel(new Date().toISOString());
    this.errorText = '';
    this.editorVisible = true;
  }

  private startEdit(record: WeightRecord): void {
    this.editingId = record.id;
    this.editingVersion = record.version;
    this.kgText = record.kg.toString();
    this.noteText = record.note ?? '';
    this.timeText = localDateTimeLabel(record.measuredAt);
    this.errorText = '';
    this.editorVisible = true;
  }

  private closeEditor(): void {
    this.editorVisible = false;
    this.editingId = '';
    this.errorText = '';
  }

  private async save(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.errorText = '';
    try {
      const record = await this.onSave(this.editingId, this.editingVersion, this.buildInput());
      if (record === null) throw new Error('这次体重记录已被删除，未再次写入。');
      this.editorVisible = false;
      this.editingId = '';
      this.onReload();
    } catch (error) {
      this.errorText = (error as Error).message || '保存失败，请重试。';
    } finally {
      this.busy = false;
    }
  }

  private buildInput(): WeightSaveInput {
    const kg = Number(this.kgText.trim());
    if (!(Number.isFinite(kg) && kg > 0)) throw new Error('体重请输入大于 0 的数字（千克）。');
    const measuredAt = parseLocalDateTime(this.timeText);
    if (measuredAt === undefined) throw new Error('请按 YYYY-MM-DD HH:mm 填写测量时间。');
    return { kg: kg, measuredAt: measuredAt, note: this.noteText.trim(),
      sourceKey: UI_SOURCE_KEY_PREFIX + measuredAt + SOURCE_KEY_SEPARATOR + this.kgText.trim() };
  }

  private confirmDelete(record: WeightRecord): void {
    this.getUIContext().showAlertDialog({
      title: '删除体重记录',
      message: '确定删除 ' + localDateTimeLabel(record.measuredAt) + ' 的 ' + formatWeight(record.kg) + ' kg 吗？',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '删除', action: (): void => { this.delete(record.id); } }
    });
  }

  private async delete(id: string): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.errorText = '';
    try {
      await this.onDelete(id);
      if (this.editingId === id) this.closeEditor();
      this.onReload();
    } catch (error) {
      this.errorText = (error as Error).message || '删除失败，请重试。';
    } finally {
      this.busy = false;
    }
  }

  @Builder
  trendChart() {
    Column({ space: 6 }) {
      Row({ space: 2 }) {
        ForEach(this.bars, (bar: WeightTrendBar) => {
          Column() {
            Stack({ alignContent: Alignment.Bottom }) {
              Column()
                .width(CHART_MOVING_WIDTH)
                .height(bar.movingHeight)
                .backgroundColor(AppTheme.filledBackground('#8FD3C4'))
                .borderRadius(2)
              Column()
                .width(CHART_BAR_WIDTH)
                .height(bar.averageHeight)
                .backgroundColor(bar.hasValue ? AppTheme.filledBackground('#008866') : Color.Transparent)
                .borderRadius(3)
            }
            .width('100%')
            .height(CHART_HEIGHT)
          }
          .width('100%')
          .layoutWeight(1)
        }, (bar: WeightTrendBar): string => bar.date)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
      Text(this.chartRangeLabel())
        .fontSize(11)
        .fontColor(AppTheme.text('#5B6472'))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private chartRangeLabel(): string {
    if (this.bars.length === 0) return '';
    return this.bars[0].date.substring(CHART_DATE_LABEL_SPAN) + ' 至 ' + this.bars[this.bars.length - 1].date.substring(CHART_DATE_LABEL_SPAN) + ' · 近 30 天';
  }

  @Builder
  editor() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        TextInput({ text: this.kgText, placeholder: '体重（千克）' })
          .layoutWeight(1)
          .backgroundColor(AppTheme.inputBackground())
          .accessibilityText('体重')
          .onChange((text: string): void => { this.kgText = text; })
        TextInput({ text: this.timeText, placeholder: 'YYYY-MM-DD HH:mm' })
          .layoutWeight(2)
          .backgroundColor(AppTheme.inputBackground())
          .accessibilityText('测量时间')
          .onChange((text: string): void => { this.timeText = text; })
      }
      .width('100%')
      TextInput({ text: this.noteText, placeholder: '备注（可选）' })
        .backgroundColor(AppTheme.inputBackground())
        .accessibilityText('体重备注')
        .onChange((text: string): void => { this.noteText = text; })
      Row({ space: 8 }) {
        Button('取消', { buttonStyle: ButtonStyleMode.NORMAL }).layoutWeight(1)
          .enabled(!this.busy)
          .onClick((): void => { this.closeEditor(); })
        Button(this.busy ? '处理中…' : (this.editingId.length > 0 ? '保存修改' : '记录体重')).layoutWeight(1)
          .enabled(!this.busy)
          .onClick((): void => { this.save(); })
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  historyRow(record: WeightRecord) {
    Row({ space: 8 }) {
      Column({ space: 2 }) {
        Text(formatWeight(record.kg) + ' kg').fontSize(15).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
        Text(localDateTimeLabel(record.measuredAt) + ((record.note ?? '').length > 0 ? ' · ' + record.note : '')).fontSize(12).fontColor(AppTheme.text('#5B6472'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Button('编辑', { buttonStyle: ButtonStyleMode.TEXTUAL }).height(40).enabled(!this.busy)
        .onClick((): void => { this.startEdit(record); })
      Button('删除', { buttonStyle: ButtonStyleMode.TEXTUAL }).height(40).fontColor(AppTheme.text('#CC3948')).enabled(!this.busy)
        .onClick((): void => { this.confirmDelete(record); })
    }
    .width('100%')
    .padding(12)
    .borderRadius(14)
    .backgroundColor(AppTheme.background(Color.White))
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: 12 }) {
      if (this.loading) {
        Text('正在读取体重…').fontSize(13).fontColor(AppTheme.text('#5B6472'))
      }
      if (this.loadError.length > 0) {
        Text('读取体重失败：' + this.loadError).fontSize(13).fontColor(AppTheme.text('#CC3948')).accessibilityDescription('读取失败')
        Button('重新读取', { buttonStyle: ButtonStyleMode.TEXTUAL }).height(40)
          .onClick((): void => { this.onReload(); })
      }
      Column({ space: 8 }) {
        Text(this.latestLabel()).fontSize(16).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
        Text('今日日均 ' + this.todayAverage() + ' · 7 日移动均值 ' + this.movingLabel())
          .fontSize(12).fontColor(AppTheme.text('#5B6472'))
        if (this.bars.some((bar: WeightTrendBar): boolean => bar.hasValue)) {
          this.trendChart()
        } else {
          Text('暂无数据').fontSize(13).fontColor(AppTheme.text('#9AA1AE'))
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(16)
      .borderRadius(16)
      .backgroundColor(AppTheme.background(Color.White))
      Button('记体重', { buttonStyle: ButtonStyleMode.NORMAL }).height(42).width('100%').enabled(!this.busy)
        .onClick((): void => { this.startCreate(); })
      if (this.editorVisible) {
        this.editor()
      }
      Text('历史记录').fontSize(14).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
      if (!this.loading && this.loadError.length === 0 && this.records.length === 0) {
        Text('暂无数据').fontSize(13).fontColor(AppTheme.text('#9AA1AE'))
      }
      ForEach(this.records, (record: WeightRecord) => {
        this.historyRow(record)
      }, (record: WeightRecord): string => record.id + '-' + record.version.toString())
      if (this.errorText.length > 0) {
        Text(this.errorText).fontSize(14).fontColor(AppTheme.text('#CC3948'))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
