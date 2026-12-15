import { REPORT_PERIOD_LABELS } from '../../domain/health/HealthReport';
import type { FoodContribution, HealthReport, NutrientReportItem, ReportPeriodType } from '../../domain/health/HealthReport';
import { nextReportAnchor, previousReportAnchor, REPORT_PERIOD_TYPES } from '../../domain/health/HealthReport';
import { formatAmount, formatSigned, localDateKey } from '../../domain/health/HealthFormat';
import { AppTheme } from '../../utils/AppTheme';

const DEFAULT_REPORT_PERIOD: ReportPeriodType = 'week';
const PREVIOUS_STEP: number = -1;
const NEXT_STEP: number = 1;
const COLUMN_WEIGHT_SHORT: number = 1;
const COLUMN_WEIGHT_LONG: number = 2;
const MACRO_CALORIES: string = 'calories';

interface NutrientRowData {
  label: string;
  total: string;
  average: string;
  coverage: string;
}

interface ContributorRowData {
  text: string;
}

@Component
export struct HealthReportPanel {
  loadReport: (type: ReportPeriodType, anchor: string) => Promise<HealthReport> =
    async (_type: ReportPeriodType, _anchor: string): Promise<HealthReport> => { throw new Error('健康报告服务未就绪'); };
  @Prop @Watch('reload') recordsRevision: number = 0;
  @State private periodType: ReportPeriodType = DEFAULT_REPORT_PERIOD;
  @State private anchor: string = localDateKey(new Date());
  @State private report: HealthReport | null = null;
  @State private loading: boolean = false;
  @State private errorText: string = '';
  private requestSequence: number = 0;

  aboutToAppear(): void {
    this.reload();
  }

  private async reload(): Promise<void> {
    const sequence = ++this.requestSequence;
    this.loading = true;
    this.errorText = '';
    try {
      const report = await this.loadReport(this.periodType, this.anchor);
      if (sequence === this.requestSequence) this.report = report;
    } catch (error) {
      if (sequence === this.requestSequence) this.errorText = (error as Error).message || '读取报告失败，请重试。';
    } finally {
      if (sequence === this.requestSequence) this.loading = false;
    }
  }

  private shift(direction: number): void {
    this.anchor = direction < 0 ? previousReportAnchor(this.periodType, this.anchor) : nextReportAnchor(this.periodType, this.anchor);
    this.reload();
  }

  private selectPeriod(type: ReportPeriodType): void {
    this.periodType = type;
    this.reload();
  }

  private rangeLabel(): string {
    const report = this.report;
    if (report === null) return '';
    return report.startDate + ' 至 ' + report.endDate;
  }

  private statusLabel(): string {
    const report = this.report;
    if (report === null) return '';
    if (report.future) return '该周期尚未开始';
    return report.ongoing ? '进行中 · 统计截至 ' + report.throughDate : '已结束';
  }

  private coverageLabel(): string {
    const report = this.report;
    if (report === null || report.future) return '暂无数据';
    return '记餐 ' + report.mealDays.toString() + ' 天 / 有效 ' + report.validDays.toString() + ' 天（共 ' + report.periodDays.toString() + ' 天）';
  }

  private nutrientRows(): NutrientRowData[] {
    const report = this.report;
    if (report === null) return [];
    return report.nutrients.map((item: NutrientReportItem): NutrientRowData => ({
      label: item.label,
      total: item.total === undefined ? '未知' : formatAmount(item.total) + ' ' + item.unit,
      average: item.dailyAverage === undefined ? '未知' : formatAmount(item.dailyAverage) + ' ' + item.unit + '（' + item.knownDays.toString() + ' 天）',
      coverage: item.knownItems.toString() + ' / ' + report.recordedItems.toString()
    }));
  }

  private contributorRows(): ContributorRowData[] {
    const report = this.report;
    if (report === null) return [];
    const contributors: FoodContribution[] = report.contributors[MACRO_CALORIES] ?? [];
    return contributors.map((item: FoodContribution): ContributorRowData => ({
      text: item.name + ' · ' + formatAmount(item.amount) + ' kcal'
    }));
  }

  private weightLabel(): string {
    const report = this.report;
    if (report === null || report.weight.measuredDays === 0) return '暂无数据';
    const base = '测量 ' + report.weight.measuredDays.toString() + ' 天（' + report.weight.firstDate + ' 至 ' + report.weight.lastDate + '）';
    return report.weight.change === undefined ? base + '，不足两个测量日，暂不计算变化' : base + '，变化 ' + formatSigned(report.weight.change) + ' kg';
  }

  @Builder
  nutrientRow($$: NutrientRowData) {
    Row({ space: 8 }) {
      Text($$.label).fontSize(13).fontColor(AppTheme.text('#11182F')).layoutWeight(COLUMN_WEIGHT_SHORT)
      Text($$.total).fontSize(13).fontColor(AppTheme.text('#11182F')).layoutWeight(COLUMN_WEIGHT_SHORT)
      Text($$.average).fontSize(12).fontColor(AppTheme.text('#5B6472')).layoutWeight(COLUMN_WEIGHT_LONG)
      Text($$.coverage).fontSize(12).fontColor(AppTheme.text('#5B6472')).layoutWeight(COLUMN_WEIGHT_SHORT)
    }
    .width('100%')
  }

  @Builder
  contributorRow($$: ContributorRowData) {
    Text($$.text).fontSize(13).fontColor(AppTheme.text('#5B6472'))
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 6 }) {
        ForEach(REPORT_PERIOD_TYPES, (type: ReportPeriodType) => {
          Button(REPORT_PERIOD_LABELS[type], {
            buttonStyle: this.periodType === type ? ButtonStyleMode.EMPHASIZED : ButtonStyleMode.NORMAL
          })
            .height(36)
            .onClick((): void => { this.selectPeriod(type); })
        }, (type: ReportPeriodType): string => type)
        Blank()
        Button('‹', { buttonStyle: ButtonStyleMode.NORMAL }).height(36).width(40)
          .onClick((): void => { this.shift(PREVIOUS_STEP); })
        Button('›', { buttonStyle: ButtonStyleMode.NORMAL }).height(36).width(40)
          .onClick((): void => { this.shift(NEXT_STEP); })
      }
      .width('100%')
      if (this.loading) {
        Text('正在计算报告…').fontSize(13).fontColor(AppTheme.text('#5B6472'))
      }
      if (this.errorText.length > 0) {
        Text('读取报告失败：' + this.errorText).fontSize(13).fontColor(AppTheme.text('#CC3948')).accessibilityDescription('读取失败')
        Button('重试', { buttonStyle: ButtonStyleMode.TEXTUAL }).height(40)
          .onClick((): void => { this.reload(); })
      }
      if (!this.loading && this.errorText.length === 0 && this.report !== null) {
        Column({ space: 10 }) {
          Text(this.rangeLabel()).fontSize(16).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
          Text(this.statusLabel()).fontSize(12).fontColor(AppTheme.text('#5B6472'))
          Text(this.coverageLabel()).fontSize(13).fontColor(AppTheme.text('#11182F'))
          Divider().color(AppTheme.background('#E6EAF2'))
          Row({ space: 8 }) {
            Text('营养项').fontSize(12).fontColor(AppTheme.text('#5B6472')).layoutWeight(COLUMN_WEIGHT_SHORT)
            Text('已记录合计').fontSize(12).fontColor(AppTheme.text('#5B6472')).layoutWeight(COLUMN_WEIGHT_SHORT)
            Text('有值日均').fontSize(12).fontColor(AppTheme.text('#5B6472')).layoutWeight(COLUMN_WEIGHT_LONG)
            Text('条目').fontSize(12).fontColor(AppTheme.text('#5B6472')).layoutWeight(COLUMN_WEIGHT_SHORT)
          }
          .width('100%')
          ForEach(this.nutrientRows(), (row: NutrientRowData) => {
            this.nutrientRow(row)
          }, (row: NutrientRowData): string => row.label)
          if (this.report.future) {
            Text('暂无数据').fontSize(13).fontColor(AppTheme.text('#9AA1AE'))
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(16)
        .borderRadius(16)
        .backgroundColor(AppTheme.background(Color.White))
        Column({ space: 6 }) {
          Text('主要食物来源（按已记录热量）').fontSize(14).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
          if (this.contributorRows().length === 0) {
            Text('暂无数据').fontSize(13).fontColor(AppTheme.text('#9AA1AE'))
          }
          ForEach(this.contributorRows(), (row: ContributorRowData) => {
            this.contributorRow(row)
          }, (row: ContributorRowData): string => row.text)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(16)
        .borderRadius(16)
        .backgroundColor(AppTheme.background(Color.White))
        Column({ space: 6 }) {
          Text('体重').fontSize(14).fontWeight(FontWeight.Medium).fontColor(AppTheme.text('#11182F'))
          Text(this.weightLabel()).fontSize(13).fontColor(AppTheme.text('#5B6472'))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(16)
        .borderRadius(16)
        .backgroundColor(AppTheme.background(Color.White))
        Text('合计与日均只包含已记录的已知值；未知不按 0 计算。').fontSize(12).fontColor(AppTheme.text('#9AA1AE'))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
