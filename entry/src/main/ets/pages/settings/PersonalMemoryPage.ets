import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AppTheme } from '../../utils/AppTheme';
import { AppHeader } from '../../components/AppHeader';
import { FrostedPage } from '../../components/FrostedPage';
import { applyPageStatusBar } from '../../utils/PageStatusBar';
import { showToastSafely } from '../../utils/PromptSafe';
import { MainCompositionRoot } from '../../composition/MainCompositionRoot';
import { emptyPersonalMemoryState } from '../../services/settings/PersonalMemoryViewModel';
import type { PersonalMemoryFilterOption, PersonalMemoryGoalView, PersonalMemoryPendingView, PersonalMemoryTypeStat,
  PersonalMemoryView, PersonalMemoryViewState, PersonalMemoryViewModel } from '../../services/settings/PersonalMemoryViewModel';
import type { PersonalMemoryEvidenceItem } from '../../ports/settings/PersonalMemoryPort';

const PAGE_BACKGROUND_COLOR: string = '#F7FAFE';
const TEXT_PRIMARY: string = '#11182F';
const TEXT_SECONDARY: string = '#5B6472';
const TEXT_HINT: string = '#7B8290';
const CHIP_BACKGROUND: string = '#F3F4F8';
const CHIP_SELECTED_BACKGROUND: string = '#EEECFF';
const CHIP_SELECTED_TEXT: string = '#6658D9';
const ACCENT: string = '#4F68FF';
const DANGER: string = '#E5484D';
const DANGER_BACKGROUND: string = '#FDECEC';

// 个人记忆页：集中呈现应用为当前账号保留的全部记忆。
// 顶部是服务状态；其后依次是分类统计、等待确认的候选、目标和全部记忆。
// 每条记忆都可以查看依据，或选择"不再记住"。
@Entry
@Component
struct PersonalMemoryPage {
  private pageScroller: Scroller = new Scroller();
  @State private view: PersonalMemoryViewState = emptyPersonalMemoryState();
  // 内容很长时先折叠成四行，点一下展开，再点一下收起。
  @State private expandedMemoryId: string = '';
  private viewModel: PersonalMemoryViewModel = MainCompositionRoot.createPersonalMemoryViewModel(
    (): common.Context => this.hostContext());

  onPageShow(): void {
    applyPageStatusBar(this.getUIContext(), PAGE_BACKGROUND_COLOR);
  }

  aboutToAppear(): void {
    this.perform('读取记忆', (): Promise<void> => this.viewModel.load());
  }

  private hostContext(): common.Context {
    return getContext(this) as common.Context;
  }

  /** 执行一项操作：先同步刷新忙碌状态，结束后把最新状态交给界面；失败时提示原因。 */
  private async perform(label: string, action: () => Promise<void>): Promise<void> {
    const pending = action();
    this.view = this.viewModel.state();
    try {
      await pending;
    } catch (error) {
      showToastSafely(label + '失败：' + (error as Error).message, 2600);
    } finally {
      this.view = this.viewModel.state();
    }
  }

  private toggleContent(memoryId: string): void {
    this.expandedMemoryId = this.expandedMemoryId === memoryId ? '' : memoryId;
  }

  private selectFilter(option: PersonalMemoryFilterOption): void {
    this.viewModel.setFilter(option.id);
    this.view = this.viewModel.state();
  }

  /** "不再记住"需要点两次：第一次只是选中，避免误删。 */
  private removeMemory(item: PersonalMemoryView): void {
    if (this.viewModel.armForget(item.memoryId)) {
      this.perform('操作', (): Promise<void> => this.viewModel.forget(item.memoryId));
      return;
    }
    this.view = this.viewModel.state();
  }

  private visibleStats(): PersonalMemoryTypeStat[] {
    const stats: PersonalMemoryTypeStat[] = [];
    for (let i = 0; i < this.view.stats.length; i++) {
      if (this.view.stats[i].count > 0) stats.push(this.view.stats[i]);
    }
    return stats;
  }

  private statusText(): string {
    if (!this.view.loaded) return '正在读取…';
    return this.view.message.length > 0 ? this.view.message : '记忆服务暂不可用。';
  }

  private needsLogin(): boolean {
    return this.view.message.indexOf('账号身份') >= 0;
  }

  @Builder SectionTitle(title: string) {
    Text(title)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor(AppTheme.text(TEXT_SECONDARY))
      .width('92%')
      .margin({ top: 20, bottom: 4 })
  }

  @Builder MemoryTag(label: string, color: string) {
    Text(label)
      .fontSize(11)
      .fontColor(AppTheme.text(color))
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .backgroundColor(AppTheme.background(CHIP_BACKGROUND))
      .borderRadius(10)
      .margin({ right: 6, bottom: 6 })
  }

  @Builder StatusCard() {
    Column() {
      Text('记忆服务')
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.text(TEXT_PRIMARY))
        .width('100%')
      Text(this.statusText())
        .fontSize(13)
        .fontColor(AppTheme.text(TEXT_SECONDARY))
        .width('100%')
        .margin({ top: 6 })
      if (this.needsLogin()) {
        Text('请先在"我的"页登录华为账号，再回到这里刷新。')
          .fontSize(12)
          .fontColor(AppTheme.text(DANGER))
          .width('100%')
          .margin({ top: 4 })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('92%')
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(18)
    .margin({ top: 12 })
  }

  @Builder SummaryCard() {
    Column() {
      Text('共 ' + this.view.total.toString() + ' 条记忆')
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(AppTheme.text(TEXT_PRIMARY))
        .width('100%')
      Row() {
        ForEach(this.visibleStats(), (stat: PersonalMemoryTypeStat) => {
          Column()
            .height(8)
            .layoutWeight(stat.count)
            .backgroundColor(stat.color)
        }, (stat: PersonalMemoryTypeStat): string => stat.type)
      }
      .width('100%')
      .height(8)
      .borderRadius(4)
      .clip(true)
      .margin({ top: 10 })
      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap }) {
        ForEach(this.visibleStats(), (stat: PersonalMemoryTypeStat) => {
          Row({ space: 4 }) {
            Column()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(stat.color)
            Text(stat.label + ' ' + stat.count.toString())
              .fontSize(12)
              .fontColor(AppTheme.text(TEXT_SECONDARY))
          }
          .margin({ right: 14, top: 8 })
        }, (stat: PersonalMemoryTypeStat): string => 'legend-' + stat.type)
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('92%')
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(18)
    .margin({ top: 12 })
  }

  @Builder EmptyCard(message: string) {
    Column() {
      Text(message)
        .fontSize(13)
        .fontColor(AppTheme.text(TEXT_SECONDARY))
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('92%')
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(18)
    .margin({ top: 12 })
  }

  @Builder PendingCard(item: PersonalMemoryPendingView) {
    Column() {
      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap }) {
        this.MemoryTag(item.typeLabel, '#2F8FE8')
        this.MemoryTag(item.domainLabel, TEXT_SECONDARY)
      }
      .width('100%')
      Text(item.content)
        .fontSize(15)
        .fontColor(AppTheme.text(TEXT_PRIMARY))
        .width('100%')
        .margin({ top: 4 })
      Text('系统归纳的候选，依据 ' + item.evidenceCount.toString() + ' 条；经你确认后才会成为长期记忆。')
        .fontSize(12)
        .fontColor(AppTheme.text(TEXT_HINT))
        .width('100%')
        .margin({ top: 4 })
      Row({ space: 8 }) {
        Button('确认')
          .fontSize(13)
          .height(34)
          .fontColor(Color.White)
          .backgroundColor(AppTheme.filledBackground(ACCENT))
          .borderRadius(17)
          .enabled(!this.view.busy)
          .onClick(() => {
            this.perform('确认', (): Promise<void> => this.viewModel.confirm(item.candidateId));
          })
        Button('忽略')
          .fontSize(13)
          .height(34)
          .fontColor(AppTheme.text(TEXT_SECONDARY))
          .backgroundColor(AppTheme.background(CHIP_BACKGROUND))
          .borderRadius(17)
          .enabled(!this.view.busy)
          .onClick(() => {
            this.perform('忽略', (): Promise<void> => this.viewModel.reject(item.candidateId));
          })
      }
      .margin({ top: 10 })
    }
    .alignItems(HorizontalAlign.Start)
    .width('92%')
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(18)
    .margin({ top: 12 })
  }

  @Builder GoalCard(item: PersonalMemoryGoalView) {
    Column() {
      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap }) {
        this.MemoryTag(item.domainLabel, '#E8912D')
        this.MemoryTag(item.statusLabel, '#2F8FE8')
      }
      .width('100%')
      Text(item.title)
        .fontSize(15)
        .fontColor(AppTheme.text(TEXT_PRIMARY))
        .width('100%')
        .margin({ top: 4 })
      if (item.dateLabel.length > 0) {
        Text(item.dateLabel)
          .fontSize(12)
          .fontColor(AppTheme.text(TEXT_HINT))
          .width('100%')
          .margin({ top: 4 })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('92%')
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(18)
    .margin({ top: 12 })
  }

  @Builder FilterChips() {
    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap }) {
      ForEach(this.view.filters, (option: PersonalMemoryFilterOption) => {
        Button(option.label + '（' + option.count.toString() + '）')
          .fontSize(13)
          .height(34)
          .borderRadius(17)
          .fontColor(AppTheme.text(this.view.filter === option.id ? CHIP_SELECTED_TEXT : TEXT_SECONDARY))
          .backgroundColor(AppTheme.background(this.view.filter === option.id ? CHIP_SELECTED_BACKGROUND : CHIP_BACKGROUND))
          .margin({ right: 8, bottom: 8 })
          .onClick(() => {
            this.selectFilter(option);
          })
      }, (option: PersonalMemoryFilterOption): string => option.id)
    }
    .width('92%')
    .margin({ top: 12 })
  }

  @Builder MemoryCard(item: PersonalMemoryView) {
    Column() {
      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap }) {
        this.MemoryTag(item.typeLabel, item.typeColor)
        this.MemoryTag(item.domainLabel, TEXT_SECONDARY)
        this.MemoryTag(item.confirmationLabel, '#2F8FE8')
        if (item.sensitivityLabel.length > 0) {
          this.MemoryTag(item.sensitivityLabel, DANGER)
        }
      }
      .width('100%')
      Text(item.content)
        .fontSize(15)
        .fontColor(AppTheme.text(TEXT_PRIMARY))
        .width('100%')
        .margin({ top: 4 })
        .maxLines(this.expandedMemoryId === item.memoryId ? 60 : 4)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .onClick(() => {
          this.toggleContent(item.memoryId);
        })
      Text(item.validityLabel + ' · 依据 ' + item.evidenceCount.toString() + ' 条')
        .fontSize(12)
        .fontColor(AppTheme.text(TEXT_HINT))
        .width('100%')
        .margin({ top: 4 })
      if (item.purposeLabel.length > 0) {
        Text('用途：' + item.purposeLabel)
          .fontSize(12)
          .fontColor(AppTheme.text(TEXT_HINT))
          .width('100%')
          .margin({ top: 4 })
      }
      Row({ space: 8 }) {
        Button(this.view.evidenceMemoryId === item.memoryId ? '收起依据' : '查看依据')
          .fontSize(13)
          .height(34)
          .fontColor(AppTheme.text(CHIP_SELECTED_TEXT))
          .backgroundColor(AppTheme.background(CHIP_SELECTED_BACKGROUND))
          .borderRadius(17)
          .enabled(!this.view.busy)
          .onClick(() => {
            this.perform('查看依据', (): Promise<void> => this.viewModel.toggleEvidence(item.memoryId));
          })
        Button(this.view.armedForgetId === item.memoryId ? '确认不再记住' : '不再记住')
          .fontSize(13)
          .height(34)
          .fontColor(AppTheme.text(DANGER))
          .backgroundColor(AppTheme.background(DANGER_BACKGROUND))
          .borderRadius(17)
          .enabled(!this.view.busy)
          .onClick(() => {
            this.removeMemory(item);
          })
      }
      .margin({ top: 10 })
      if (this.view.evidenceMemoryId === item.memoryId) {
        ForEach(this.view.evidence, (evidence: PersonalMemoryEvidenceItem, index: number) => {
          Text('依据 ' + (index + 1).toString() + '：' + (evidence.available ? '可用' : '已失效') +
            '（来源 ' + evidence.sourceId.substring(0, 8) + '）')
            .fontSize(12)
            .fontColor(AppTheme.text(TEXT_SECONDARY))
            .width('100%')
            .margin({ top: 6 })
        }, (evidence: PersonalMemoryEvidenceItem): string => evidence.sourceId)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('92%')
    .padding(16)
    .backgroundColor(AppTheme.background(Color.White))
    .borderRadius(18)
    .margin({ top: 12 })
  }

  @Builder HeaderBuilder() {
    AppHeader({
      title: '个人记忆', showBackButton: true,
      onBackClick: (): void => { router.back(); }
    })
  }

  @Builder ContentBuilder() {
    Scroll(this.pageScroller) {
      Column() {
        this.StatusCard()
        if (this.view.loaded && !this.view.available) {
          Column() {
            Button('重试')
              .fontSize(13)
              .height(34)
              .fontColor(Color.White)
              .backgroundColor(AppTheme.filledBackground(ACCENT))
              .borderRadius(17)
              .onClick(() => {
                this.perform('读取记忆', (): Promise<void> => this.viewModel.load());
              })
          }
          .width('92%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 12 })
        }
        if (this.view.loaded && this.view.available) {
          if (this.view.total === 0 && this.view.pending.length === 0 && this.view.goals.length === 0) {
            this.EmptyCard('还没有任何记忆。记录餐食或保存行程后，相关记忆会出现在这里。')
          }
          if (this.view.total > 0) {
            this.SummaryCard()
          }
          if (this.view.pending.length > 0) {
            this.SectionTitle('等你确认')
            ForEach(this.view.pending, (item: PersonalMemoryPendingView) => {
              this.PendingCard(item)
            }, (item: PersonalMemoryPendingView): string => item.candidateId)
          }
          if (this.view.goals.length > 0) {
            this.SectionTitle('目标')
            ForEach(this.view.goals, (item: PersonalMemoryGoalView) => {
              this.GoalCard(item)
            }, (item: PersonalMemoryGoalView): string => item.goalId)
          }
          if (this.view.total > 0) {
            this.SectionTitle('全部记忆')
            this.FilterChips()
            ForEach(this.view.items, (item: PersonalMemoryView) => {
              this.MemoryCard(item)
            }, (item: PersonalMemoryView): string => item.memoryId)
            if (this.view.items.length === 0) {
              this.EmptyCard('这一类还没有记忆。')
            }
          }
        }
        if (this.view.busy) {
          Text('处理中…')
            .fontSize(12)
            .fontColor(AppTheme.text(TEXT_HINT))
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ top: 12 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .constraintSize({ minHeight: '100%' })
      .padding({ bottom: 60 })
    }
    .width('100%')
    .height('100%')
    .clip(false)
    .align(Alignment.Top)
  }

  build() {
    Stack() {
      FrostedPage({
        pageBackgroundColor: PAGE_BACKGROUND_COLOR,
        scrollers: [this.pageScroller],
        headerBuilder: (): void => { this.HeaderBuilder(); },
        contentBuilder: (): void => { this.ContentBuilder(); }
      })
    }
    .width('100%')
    .height('100%')
  }
}
