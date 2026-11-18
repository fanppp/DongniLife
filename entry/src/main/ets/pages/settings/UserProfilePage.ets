import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AppHeader } from '../../components/AppHeader';
import { CollectionFormDivider, CollectionFormGroup, CollectionFormInput } from '../../components/CollectionFormControls';
import { FrostedPage } from '../../components/FrostedPage';
import { applyPageStatusBar } from '../../utils/PageStatusBar';
import { showToastSafely } from '../../utils/PromptSafe';
import { UserProfile, UserProfileStore, createEmptyUserProfile, userProfileFilledCount } from '../../utils/UserProfileStore';

const PAGE_BACKGROUND_COLOR: string = '#F7FAFE';
const TOTAL_FIELD_COUNT: number = 9;

// 补齐资料卡：用户主动填写基本信息，所有字段均为选填。
// 第一版只做存储与回看编辑，暂不注入聊天/推荐上下文。
@Entry
@Component
struct UserProfilePage {
  private pageScroller: Scroller = new Scroller();
  @State profile: UserProfile = createEmptyUserProfile();
  @State saving: boolean = false;

  onPageShow(): void {
    applyPageStatusBar(this.getUIContext(), PAGE_BACKGROUND_COLOR);
  }

  aboutToAppear(): void {
    this.profile = UserProfileStore.load(this.uiContext());
  }

  private uiContext(): common.Context {
    return getContext(this) as common.Context;
  }

  private save(): void {
    if (this.saving) { return; }
    this.saving = true;
    try {
      UserProfileStore.save(this.uiContext(), this.profile);
      showToastSafely('资料已保存', 1500);
      router.back();
    } catch (e) {
      showToastSafely('保存失败：' + (e as Error).message, 2500);
    } finally {
      this.saving = false;
    }
  }

  private saveButtonLabel(): string {
    let filled = userProfileFilledCount(this.profile);
    if (filled === 0) { return '保存'; }
    return '保存（已填 ' + filled.toString() + '/' + TOTAL_FIELD_COUNT.toString() + ' 项）';
  }

  @Builder HeaderBuilder() {
    AppHeader({ title: '补齐资料', showBackButton: true,
      onBackClick: (): void => { router.back(); } })
  }

  @Builder ContentBuilder() {
    Column() {
      Text('填写得越多，助手越懂你。所有信息均为选填，可随时修改。')
        .fontSize(13)
        .fontColor('#747C8A')
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 12 })

      CollectionFormGroup({
        title: '基本信息',
        contentBuilder: () => { this.BasicInfoGroup() }
      })

      CollectionFormGroup({
        title: '工作与学习',
        contentBuilder: () => { this.WorkGroup() }
      })

      CollectionFormGroup({
        title: '更多关于我',
        contentBuilder: () => { this.AboutGroup() }
      })

      Button(this.saveButtonLabel())
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor('#4F68FF')
        .borderRadius(24)
        .width('92%')
        .height(48)
        .margin({ top: 4 })
        .enabled(!this.saving)
        .onClick(() => { this.save(); })
    }
    .width('100%')
    .padding({ top: 8, bottom: 60 })
  }

  @Builder BasicInfoGroup() {
    CollectionFormInput({ label: '姓名', value: this.profile.name, placeholder: '怎么称呼你？',
      onChangeValue: (value: string) => { this.profile.name = value; } })
    CollectionFormDivider()
    CollectionFormInput({ label: '年龄', value: this.profile.age, placeholder: '例如：28 或 25-30',
      onChangeValue: (value: string) => { this.profile.age = value; } })
    CollectionFormDivider()
    CollectionFormInput({ label: '籍贯', value: this.profile.hometown, placeholder: '例如：江苏南京',
      onChangeValue: (value: string) => { this.profile.hometown = value; } })
    CollectionFormDivider()
    CollectionFormInput({ label: '现居住址', value: this.profile.currentAddress, placeholder: '例如：深圳市龙岗区',
      onChangeValue: (value: string) => { this.profile.currentAddress = value; } })
  }

  @Builder WorkGroup() {
    CollectionFormInput({ label: '职业', value: this.profile.occupation, placeholder: '例如：软件工程师',
      onChangeValue: (value: string) => { this.profile.occupation = value; } })
    CollectionFormDivider()
    CollectionFormInput({ label: '工作/学习地址', value: this.profile.workAddress, placeholder: '例如：深圳市南山区科技园',
      onChangeValue: (value: string) => { this.profile.workAddress = value; } })
  }

  @Builder AboutGroup() {
    CollectionFormInput({ label: '爱好', value: this.profile.hobbies, placeholder: '例如：跑步、摄影、做饭',
      multiline: true,
      onChangeValue: (value: string) => { this.profile.hobbies = value; } })
    CollectionFormDivider()
    CollectionFormInput({ label: '人格', value: this.profile.personality, placeholder: '例如：INTJ，或“外向、喜欢尝试新事物”',
      multiline: true,
      onChangeValue: (value: string) => { this.profile.personality = value; } })
    CollectionFormDivider()
    CollectionFormInput({ label: '一句话介绍自己', value: this.profile.oneLineIntro, placeholder: '例如：想把生活过得更有节奏的打工人',
      multiline: true,
      onChangeValue: (value: string) => { this.profile.oneLineIntro = value; } })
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
