import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AppTheme } from '../../utils/AppTheme';
import { AppHeader } from '../../components/AppHeader';
import { CollectionFormDivider, CollectionFormGroup, CollectionFormInput } from '../../components/CollectionFormControls';
import { FrostedPage } from '../../components/FrostedPage';
import { applyPageStatusBar } from '../../utils/PageStatusBar';
import { showToastSafely } from '../../utils/PromptSafe';
import { AmapPoiItem, AmapPoiSearch } from '../../utils/AmapPoiSearch';
import { configuredEndpointSecretOrDefault } from '../../config/DefaultEndpointConfig';
import { DEFAULT_GALLERY_AMAP_WEB_KEY, registerGallerySettingsDefaults } from '../../utils/gallery/GallerySettingsDefaults';
import {
  UserProfile,
  UserProfilePlace,
  UserProfileStore,
  createEmptyUserProfile,
  userProfileFilledCount,
  userProfilePlaceHasCoordinate
} from '../../utils/UserProfileStore';

const PAGE_BACKGROUND_COLOR: string = '#F7FAFE';
const TOTAL_FIELD_COUNT: number = 9;

// 补齐资料卡：所有字段选填；输入框失焦（收起键盘）即自动保存；
// 家/工作地址在本页内直接搜索地点（高德 POI），点选结果即回填名称+经纬度并保存。
@Entry
@Component
struct UserProfilePage {
  private pageScroller: Scroller = new Scroller();
  @State profile: UserProfile = createEmptyUserProfile();
  @State homeKeyword: string = '';
  @State homePois: AmapPoiItem[] = [];
  @State homeSearching: boolean = false;
  @State workKeyword: string = '';
  @State workPois: AmapPoiItem[] = [];
  @State workSearching: boolean = false;
  @State searchError: string = '';

  @StorageLink('galleryAmapWebKey') galleryAmapWebKey: string = DEFAULT_GALLERY_AMAP_WEB_KEY;

  onPageShow(): void {
    applyPageStatusBar(this.getUIContext(), PAGE_BACKGROUND_COLOR);
  }

  aboutToAppear(): void {
    registerGallerySettingsDefaults();
    this.profile = UserProfileStore.load(this.uiContext());
    this.homeKeyword = this.profile.homePlace.text;
    this.workKeyword = this.profile.workPlace.text;
  }

  private uiContext(): common.Context {
    return getContext(this) as common.Context;
  }

  // 失焦即保存：静默写入，失败才提示。
  private autoSave(): void {
    try {
      UserProfileStore.save(this.uiContext(), this.profile);
      showToastSafely('已保存', 800);
    } catch (e) {
      showToastSafely('保存失败：' + (e as Error).message, 2500);
    }
  }

  private async searchPlace(field: string): Promise<void> {
    let keyword = field === 'home' ? this.homeKeyword.trim() : this.workKeyword.trim();
    if (keyword.length === 0) {
      showToastSafely('请输入地点关键词', 1200);
      return;
    }
    if (field === 'home') { this.homeSearching = true; } else { this.workSearching = true; }
    this.searchError = '';
    try {
      let key = configuredEndpointSecretOrDefault(this.galleryAmapWebKey, DEFAULT_GALLERY_AMAP_WEB_KEY);
      let pois = await AmapPoiSearch.search(keyword, key);
      if (field === 'home') { this.homePois = pois; } else { this.workPois = pois; }
      if (pois.length === 0) { this.searchError = '没有找到相关地点，换个关键词试试'; }
    } catch (e) {
      this.searchError = '搜索失败：' + (e as Error).message;
      if (field === 'home') { this.homePois = []; } else { this.workPois = []; }
    } finally {
      if (field === 'home') { this.homeSearching = false; } else { this.workSearching = false; }
    }
  }

  // 点选 POI：地址文本用地点名称，经纬度用于后续精准推荐；立即保存。
  private pickPlace(field: string, poi: AmapPoiItem): void {
    let place: UserProfilePlace = { text: poi.name, latitude: poi.latitude, longitude: poi.longitude };
    if (field === 'home') {
      this.profile.homePlace = place;
      this.homeKeyword = poi.name;
      this.homePois = [];
    } else {
      this.profile.workPlace = place;
      this.workKeyword = poi.name;
      this.workPois = [];
    }
    this.autoSave();
  }

  private filledLabel(): string {
    return '已填 ' + userProfileFilledCount(this.profile).toString() + '/' + TOTAL_FIELD_COUNT.toString() + ' 项';
  }

  @Builder PoiRow(field: string, poi: AmapPoiItem, index: number) {
    Column({ space: 3 }) {
      Text(poi.name)
        .fontSize(15)
        .fontColor(AppTheme.text('#11182F'))
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (poi.district.length > 0 || poi.address.length > 0) {
        Text(poi.district + poi.address)
          .fontSize(12)
          .fontColor(AppTheme.text('#7B8290'))
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .onClick(() => { this.pickPlace(field, poi); })
  }

  // @Builder 形参按值传递不响应 @State 更新，因此家/工作各用专用 Builder 读 this 状态。
  @Builder HomePlaceField() {
    Column({ space: 6 }) {
      Text('家的地址（搜索地点后点选）').fontSize(13).fontColor(AppTheme.text('#747C8A')).width('100%')
      Row({ space: 8 }) {
        TextInput({ placeholder: '搜索地点，如：华为坂田基地', text: this.homeKeyword })
          .fontSize(15)
          .fontColor(AppTheme.text('#172033'))
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .height(40)
          .layoutWeight(1)
          .onChange((value: string) => { this.homeKeyword = value; })
          .onSubmit(() => { this.searchPlace('home'); })
        Button(this.homeSearching ? '搜索中' : '搜索')
          .fontSize(13)
          .fontColor(Color.White)
          .backgroundColor('#4F68FF')
          .borderRadius(16)
          .height(32)
          .enabled(!this.homeSearching)
          .onClick(() => { this.searchPlace('home'); })
      }
      .width('100%')
      if (userProfilePlaceHasCoordinate(this.profile.homePlace)) {
        Text('已选：' + this.profile.homePlace.text +
          '（' + this.profile.homePlace.latitude.toFixed(6) + ', ' + this.profile.homePlace.longitude.toFixed(6) + '）')
          .fontSize(12)
          .fontColor(AppTheme.text('#0F9D58'))
          .width('100%')
      }
      if (this.homePois.length > 0) {
        Column() {
          ForEach(this.homePois, (poi: AmapPoiItem, index: number) => {
            this.PoiRow('home', poi, index)
            if (index < this.homePois.length - 1) {
              Divider().strokeWidth(0.5).color(AppTheme.border('#E5E5EA')).margin({ left: 16 })
            }
          }, (poi: AmapPoiItem, index: number) => 'home-' + index.toString() + '-' + poi.name)
        }
        .width('100%')
        .backgroundColor(AppTheme.background('#F7FAFE'))
        .borderRadius(12)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 12, bottom: 8 })
  }

  @Builder WorkPlaceField() {
    Column({ space: 6 }) {
      Text('工作/学习地址（搜索地点后点选）').fontSize(13).fontColor(AppTheme.text('#747C8A')).width('100%')
      Row({ space: 8 }) {
        TextInput({ placeholder: '搜索地点，如：深圳湾科技生态园', text: this.workKeyword })
          .fontSize(15)
          .fontColor(AppTheme.text('#172033'))
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .height(40)
          .layoutWeight(1)
          .onChange((value: string) => { this.workKeyword = value; })
          .onSubmit(() => { this.searchPlace('work'); })
        Button(this.workSearching ? '搜索中' : '搜索')
          .fontSize(13)
          .fontColor(Color.White)
          .backgroundColor('#4F68FF')
          .borderRadius(16)
          .height(32)
          .enabled(!this.workSearching)
          .onClick(() => { this.searchPlace('work'); })
      }
      .width('100%')
      if (userProfilePlaceHasCoordinate(this.profile.workPlace)) {
        Text('已选：' + this.profile.workPlace.text +
          '（' + this.profile.workPlace.latitude.toFixed(6) + ', ' + this.profile.workPlace.longitude.toFixed(6) + '）')
          .fontSize(12)
          .fontColor(AppTheme.text('#0F9D58'))
          .width('100%')
      }
      if (this.workPois.length > 0) {
        Column() {
          ForEach(this.workPois, (poi: AmapPoiItem, index: number) => {
            this.PoiRow('work', poi, index)
            if (index < this.workPois.length - 1) {
              Divider().strokeWidth(0.5).color(AppTheme.border('#E5E5EA')).margin({ left: 16 })
            }
          }, (poi: AmapPoiItem, index: number) => 'work-' + index.toString() + '-' + poi.name)
        }
        .width('100%')
        .backgroundColor(AppTheme.background('#F7FAFE'))
        .borderRadius(12)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 12, bottom: 8 })
  }

  @Builder HeaderBuilder() {
    AppHeader({ title: '补齐资料 · ' + this.filledLabel(), showBackButton: true,
      onBackClick: (): void => { router.back(); } })
  }

  @Builder ContentBuilder() {
    Scroll(this.pageScroller) {
      Column() {
        Text('所有内容均为选填，收起键盘即自动保存。')
          .fontSize(13)
          .fontColor('#747C8A')
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 12 })

        if (this.searchError.length > 0) {
          Text(this.searchError)
            .fontSize(12)
            .fontColor('#E5484D')
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 8 })
        }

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
      }
      .width('100%')
      .constraintSize({ minHeight: '100%' })
      .justifyContent(FlexAlign.Start)
      .padding({ bottom: 60 })
    }
    .width('100%')
    .height('100%')
    .clip(false)
    .align(Alignment.Top)
  }

  @Builder BasicInfoGroup() {
    CollectionFormInput({ label: '姓名', value: this.profile.name, placeholder: '怎么称呼你？',
      onChangeValue: (value: string) => { this.profile.name = value; },
      onBlurValue: () => { this.autoSave(); } })
    CollectionFormDivider()
    CollectionFormInput({ label: '年龄', value: this.profile.age, placeholder: '例如：28 或 25-30',
      onChangeValue: (value: string) => { this.profile.age = value; },
      onBlurValue: () => { this.autoSave(); } })
    CollectionFormDivider()
    CollectionFormInput({ label: '籍贯', value: this.profile.hometown, placeholder: '例如：江苏南京',
      onChangeValue: (value: string) => { this.profile.hometown = value; },
      onBlurValue: () => { this.autoSave(); } })
    CollectionFormDivider()
    this.HomePlaceField()
  }

  @Builder WorkGroup() {
    CollectionFormInput({ label: '职业', value: this.profile.occupation, placeholder: '例如：软件工程师',
      onChangeValue: (value: string) => { this.profile.occupation = value; },
      onBlurValue: () => { this.autoSave(); } })
    CollectionFormDivider()
    this.WorkPlaceField()
  }

  @Builder AboutGroup() {
    CollectionFormInput({ label: '爱好', value: this.profile.hobbies, placeholder: '例如：跑步、摄影、做饭',
      multiline: true,
      onChangeValue: (value: string) => { this.profile.hobbies = value; },
      onBlurValue: () => { this.autoSave(); } })
    CollectionFormDivider()
    CollectionFormInput({ label: '人格', value: this.profile.personality, placeholder: '例如：INTJ，或“外向、喜欢尝试新事物”',
      multiline: true,
      onChangeValue: (value: string) => { this.profile.personality = value; },
      onBlurValue: () => { this.autoSave(); } })
    CollectionFormDivider()
    CollectionFormInput({ label: '一句话介绍自己', value: this.profile.oneLineIntro, placeholder: '例如：想把生活过得更有节奏的打工人',
      multiline: true,
      onChangeValue: (value: string) => { this.profile.oneLineIntro = value; },
      onBlurValue: () => { this.autoSave(); } })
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
