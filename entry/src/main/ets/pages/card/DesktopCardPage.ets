/**
 * 桌面 4*4 智能卡片页（卡片渲染进程）。
 *
 * 上行：此刻推荐（最新 1 条）| 猜你喜欢（最新 2 条）
 * 下行：长得像聊天输入栏的入口——[+] [问问懂你…] [发送]
 *
 * 卡片进程没有键盘、没有 picker、只有点击：输入栏是按钮，点它 router 拉起 EntryAbility 并聚焦聊天输入框；
 * [+] router 拉起 App 弹来源菜单；反馈三态走 message 事件由 FormExtension 直接写 RecStore。
 *
 * 卡片进程渲染铁律（TemplateForm 实测）：@Builder 形参按值不响应更新 → JSON 字符串走
 * @LocalStorageProp + @Watch 重新 parse 到 @State；build() 里不能声明局部变量；
 * 根容器显式 justifyContent(Start)；嵌套层不用 layoutWeight/height('100%')。
 */
import { DesktopCardItem } from '../../services/card/DesktopCardStore';

let storage = new LocalStorage();

@Entry(storage)
@Component
struct DesktopCardPage {
  @LocalStorageProp('momentJson') @Watch('onMomentChange') momentJson: string = '[]';
  @LocalStorageProp('guessJson') @Watch('onGuessChange') guessJson: string = '[]';
  @LocalStorageProp('updatedAt') @Watch('onStampChange') updatedAt: string = '';
  @State moment: DesktopCardItem[] = [];
  @State guess: DesktopCardItem[] = [];
  @State stamp: string = '';
  /** 此刻推荐轮播下标（卡片进程无手势，点击切换）。 */
  @State momentIndex: number = 0;

  aboutToAppear(): void {
    this.parseAll();
  }

  private onMomentChange(): void { this.parseAll(); }
  private onGuessChange(): void { this.parseAll(); }
  private onStampChange(): void { this.stamp = this.updatedAt; }

  private parseAll(): void {
    this.moment = DesktopCardPage.parseItems(this.momentJson);
    if (this.momentIndex >= this.moment.length) this.momentIndex = 0;
    this.guess = DesktopCardPage.parseItems(this.guessJson);
    this.stamp = this.updatedAt;
  }

  /** updatedAt 是 ISO（UTC），按本地时间显示 HH:mm。 */
  private localStamp(): string {
    const ms = Date.parse(this.stamp);
    if (!Number.isFinite(ms)) return '';
    const d = new Date(ms);
    const p = (n: number): string => n < 10 ? '0' + n : '' + n;
    return p(d.getHours()) + ':' + p(d.getMinutes());
  }

  private static parseItems(json: string): DesktopCardItem[] {
    try {
      const probe = JSON.parse(json) as DesktopCardItem[];
      return Array.isArray(probe) ? probe : [];
    } catch (_) {
      return [];
    }
  }

  /** 反馈三态：message 事件 → FormExtension 写 RecStore（不唤醒 App）。 */
  private feedback(kind: string): void {
    // 反馈只针对此刻推荐（有 topic 才能进冷却）；猜你喜欢没有反馈闭环
    if (this.moment.length === 0) return;
    const first: DesktopCardItem = this.moment[Math.min(this.momentIndex, this.moment.length - 1)];
    const params: Record<string, string> = { 'method': 'feedback', 'kind': kind, 'topic': first.topic, 'itemId': first.id };
    const action: Record<string, Object> = { 'action': 'message', 'params': params as Object };
    postCardAction(this, action as Object);
  }

  /** 拉起 App：intent 由 EntryAbility 的 DesktopCardBridge 消费（chat=聚焦输入框 / attach=弹来源菜单）。 */
  private openApp(intent: string): void {
    const params: Record<string, string> = { 'desktopCard': intent };
    const action: Record<string, Object> = { 'action': 'router', 'bundleName': 'com.dongni.life',
      'abilityName': 'EntryAbility', 'params': params as Object };
    postCardAction(this, action as Object);
  }

  build() {
    Column() {
      // 第一行（40%）：此刻推荐——全部条目轮播（点内容区切下一条），desc 3 行不阉割
      Column() {
        Row() {
          Text('此刻推荐')
            .fontSize(13).fontWeight(FontWeight.Bold).fontColor('#6658D9')
          Blank()
          if (this.moment.length > 1) {
            Text((this.momentIndex + 1).toString() + '/' + this.moment.length.toString() + ' 点击切换')
              .fontSize(10).fontColor('#9AA1AE')
          } else {
            Text('AI生成').fontSize(10).fontColor('#9AA1AE')
          }
        }
        .width('100%')
        if (this.moment.length > 0) {
          Column() {
            Text(this.moment[Math.min(this.momentIndex, this.moment.length - 1)].title)
              .fontSize(15).fontWeight(FontWeight.Medium).fontColor('#1A2031')
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.moment[Math.min(this.momentIndex, this.moment.length - 1)].desc)
              .fontSize(12).fontColor('#7B8290')
              .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 3 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 6 })
          .onClick((): void => { this.momentIndex = (this.momentIndex + 1) % this.moment.length; })
          Row() {
            Text('有用').fontSize(11).fontColor('#6658D9')
              .padding({ left: 10, right: 10, top: 4, bottom: 4 }).borderRadius(10).backgroundColor('#EEECFF')
              .onClick((): void => { this.feedback('useful'); })
            Text('不感兴趣').fontSize(11).fontColor('#7B8290')
              .padding({ left: 10, right: 10, top: 4, bottom: 4 }).borderRadius(10).backgroundColor('#F3F4F8')
              .margin({ left: 6 })
              .onClick((): void => { this.feedback('dismissed'); })
            Blank()
            if (this.stamp.length >= 16) {
              Text('更新 ' + this.localStamp()).fontSize(10).fontColor('#9AA1AE')
            }
          }
          .width('100%')
          .margin({ top: 8 })
        } else {
          Text('记一餐，我给你留意营养搭配')
            .fontSize(12).fontColor('#9AA1AE')
            .margin({ top: 8 })
        }
      }
      .width('100%')
      .layoutWeight(40)
      .justifyContent(FlexAlign.Start)
      .alignItems(HorizontalAlign.Start)
      .padding({ top: 12, left: 14, right: 14 })

      Divider().strokeWidth(1).color('#EEF0F5').margin({ left: 14, right: 14 })

      // 第二行（40%）：猜你喜欢
      Column() {
        Row() {
          Text('猜你喜欢')
            .fontSize(13).fontWeight(FontWeight.Bold).fontColor('#6658D9')
          Blank()
          Text('AI生成').fontSize(10).fontColor('#9AA1AE')
        }
        .width('100%')
        if (this.guess.length > 0) {
          ForEach(this.guess, (item: DesktopCardItem) => {
            Column() {
              Text(item.title)
                .fontSize(13).fontColor('#1A2031')
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(item.desc)
                .fontSize(11).fontColor('#9AA1AE')
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .margin({ top: 1 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .margin({ top: 6 })
          }, (item: DesktopCardItem): string => item.id)
        } else {
          Text('暂无推荐')
            .fontSize(12).fontColor('#9AA1AE')
            .margin({ top: 8 })
        }
      }
      .width('100%')
      .layoutWeight(40)
      .justifyContent(FlexAlign.Start)
      .alignItems(HorizontalAlign.Start)
      .padding({ top: 12, left: 14, right: 14 })

      Divider().strokeWidth(1).color('#EEF0F5').margin({ left: 14, right: 14 })

      // 第三行（20%）：聊天输入栏样式的入口。卡片进程无键盘，点击跳主聊天并聚焦输入框。
      Row() {
        Text('+')
          .fontSize(22).fontColor('#111827').textAlign(TextAlign.Center)
          .width(34).height(34).borderRadius(17).backgroundColor('#FFFFFF')
          .onClick((): void => { this.openApp('attach'); })
        Text('问问懂你…')
          .fontSize(13).fontColor('#9AA1AE')
          .height(34).borderRadius(17).backgroundColor('#FFFFFF')
          .padding({ left: 14, right: 14 })
          .margin({ left: 8 })
          .layoutWeight(1)
          .onClick((): void => { this.openApp('chat'); })
      }
      .width('100%')
      .layoutWeight(20)
      .alignItems(VerticalAlign.Center)
      .padding({ left: 14, right: 14 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
    .backgroundColor('#F7F8FC')
    .clip(true)
  }
}
