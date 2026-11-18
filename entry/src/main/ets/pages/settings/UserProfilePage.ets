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
  USER_PROFILE_FIELDS,
  USER_PROFILE_GROUPS,
  UserProfileFieldDef,
  UserProfileStore,
  UserProfileValue,
  UserProfileValues,
  createEmptyUserProfileValues,
  userProfileFilledCount,
  userProfileValueHasCoordinate
} from '../../utils/UserProfileStore';
import { publishUserProfilePromptBlock } from '../../utils/UserProfilePrompt';

const PAGE_BACKGROUND_COLOR: string = '#F7FAFE';

// 搜索态：记录每个 place 字段当前的关键词、结果和 loading。
interface PlaceSearchState {
  keyword: string;
  pois: AmapPoiItem[];
  searching: boolean;
}

// 补齐资料卡：所有字段选填；输入框失焦（收起键盘）即自动保存。
// 表单字段完全由 USER_PROFILE_FIELDS 驱动，新增字段只需改 Store 定义。
// place 字段在本页内直接搜索高德 POI，点选即回填名称+经纬度并保存。
@Entry
@Component
struct UserProfilePage {
  private pageScroller: Scroller = new Scroller();
  @State values: UserProfileValues = createEmptyUserProfileValues();
  // 以 key 索引的 place 搜索态；@State 整体替换以触发刷新。
  @State placeStates: Record<string, PlaceSearchState> = {};
  @State searchError: string = '';

  @StorageLink('galleryAmapWebKey') galleryAmapWebKey: string = DEFAULT_GALLERY_AMAP_WEB_KEY;

  onPageShow(): void {
    applyPageStatusBar(this.getUIContext(), PAGE_BACKGROUND_COLOR);
  }

  aboutToAppear(): void {
    registerGallerySettingsDefaults();
    this.values = UserProfileStore.load(this.uiContext());
    let states: Record<string, PlaceSearchState> = {};
    USER_PROFILE_FIELDS.forEach((field: UserProfileFieldDef) => {
      if (field.place) {
        let value = this.values[field.key];
        states[field.key] = {
          keyword: value !== undefined ? value.text : '',
          pois: [],
          searching: false
        };
      }
    });
    this.placeStates = states;
  }

  private uiContext(): common.Context {
    return getContext(this) as common.Context;
  }

  // 失焦即保存：静默写入，刷新 prompt 缓存，失败才提示。
  private autoSave(): void {
    try {
      UserProfileStore.save(this.uiContext(), this.values);
      publishUserProfilePromptBlock(this.uiContext());
      showToastSafely('已保存', 800);
    } catch (e) {
      showToastSafely('保存失败：' + (e as Error).message, 2500);
    }
  }

  private fieldValue(key: string): UserProfileValue {
    let value = this.values[key];
    return value !== undefined ? value : { text: '', latitude: 0, longitude: 0 };
  }

  private setText(key: string, text: string): void {
    let value = this.fieldValue(key);
    let next: UserProfileValue = { text: text, latitude: value.latitude, longitude: value.longitude };
    let updated: UserProfileValues = {};
    Object.keys(this.values).forEach((k: string) => { updated[k] = this.values[k]; });
    updated[key] = next;
    this.values = updated;
  }

  private placeStateOf(key: string): PlaceSearchState {
    let state = this.placeStates[key];
    return state !== undefined ? state : { keyword: '', pois: [], searching: false };
  }

  private updatePlaceState(key: string, patch: PlaceSearchState): void {
    let updated: Record<string, PlaceSearchState> = {};
    Object.keys(this.placeStates).forEach((k: string) => { updated[k] = this.placeStates[k]; });
    updated[key] = patch;
    this.placeStates = updated;
  }

  private async searchPlace(key: string): Promise<void> {
    let state = this.placeStateOf(key);
    let keyword = state.keyword.trim();
    if (keyword.length === 0) {
      showToastSafely('请输入地点关键词', 1200);
      return;
    }
    if (state.searching) { return; }
    this.searchError = '';
    this.updatePlaceState(key, { keyword: state.keyword, pois: state.pois, searching: true });
    try {
      let amapKey = configuredEndpointSecretOrDefault(this.galleryAmapWebKey, DEFAULT_GALLERY_AMAP_WEB_KEY);
      let pois = await AmapPoiSearch.search(keyword, amapKey);
      this.updatePlaceState(key, { keyword: state.keyword, pois: pois, searching: false });
      if (pois.length === 0) { this.searchError = '没有找到相关地点，换个关键词试试'; }
    } catch (e) {
      this.searchError = '搜索失败：' + (e as Error).message;
      this.updatePlaceState(key, { keyword: state.keyword, pois: [], searching: false });
    }
  }

  // 点选 POI：地址文本用地点名称，经纬度用于后续精准推荐；立即保存。
  private pickPlace(key: string, poi: AmapPoiItem): void {
    this.setText(key, poi.name);
    let value = this.fieldValue(key);
    let next: UserProfileValue = { text: poi.name, latitude: poi.latitude, longitude: poi.longitude };
    let updated: UserProfileValues = {};
    Object.keys(this.values).forEach((k: string) => { updated[k] = this.values[k]; });
    updated[key] = next;
    this.values = updated;
    let state = this.placeStateOf(key);
    this.updatePlaceState(key, { keyword: poi.name, pois: [], searching: state.searching });
    this.autoSave();
  }

  private filledLabel(): string {
    return '已填 ' + userProfileFilledCount(this.values).toString() + '/' + USER_PROFILE_FIELDS.length.toString() + ' 项';
  }

  private fieldsInGroup(group: string): UserProfileFieldDef[] {
    return USER_PROFILE_FIELDS.filter((field: UserProfileFieldDef): boolean => field.group === group);
  }

  @Builder PoiRow(key: string, poi: AmapPoiItem, index: number, total: number) {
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
    .onClick(() => { this.pickPlace(key, poi); })
    if (index < total - 1) {
      Divider().strokeWidth(0.5).color(AppTheme.border('#E5E5EA')).margin({ left: 16 })
    }
  }

  // @Builder 形参按值传递不响应 @State，故 place 字段读 this.placeStates/this.values。
  @Builder PlaceField(field: UserProfileFieldDef) {
    Column({ space: 6 }) {
      Text(field.label + '（搜索地点后点选）').fontSize(13).fontColor(AppTheme.text('#747C8A')).width('100%')
      Row({ space: 8 }) {
        TextInput({ placeholder: field.placeholder, text: this.placeStateOf(field.key).keyword })
          .fontSize(15)
          .fontColor(AppTheme.text('#172033'))
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .height(40)
          .layoutWeight(1)
          .onChange((value: string) => {
            let state = this.placeStateOf(field.key);
            this.updatePlaceState(field.key, { keyword: value, pois: state.pois, searching: state.searching });
          })
          .onSubmit(() => { this.searchPlace(field.key); })
        Button(this.placeStateOf(field.key).searching ? '搜索中' : '搜索')
          .fontSize(13)
          .fontColor(Color.White)
          .backgroundColor('#4F68FF')
          .borderRadius(16)
          .height(32)
          .enabled(!this.placeStateOf(field.key).searching)
          .onClick(() => { this.searchPlace(field.key); })
      }
      .width('100%')
      if (userProfileValueHasCoordinate(this.fieldValue(field.key))) {
        Text('已选：' + this.fieldValue(field.key).text +
          '（' + this.fieldValue(field.key).latitude.toFixed(6) + ', ' + this.fieldValue(field.key).longitude.toFixed(6) + '）')
          .fontSize(12)
          .fontColor(AppTheme.text('#0F9D58'))
          .width('100%')
      }
      if (this.placeStateOf(field.key).pois.length > 0) {
        Column() {
          ForEach(this.placeStateOf(field.key).pois, (poi: AmapPoiItem, index: number) => {
            this.PoiRow(field.key, poi, index, this.placeStateOf(field.key).pois.length)
          }, (poi: AmapPoiItem, index: number) => field.key + '-' + index.toString() + '-' + poi.name)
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

  @Builder TextField(field: UserProfileFieldDef) {
    CollectionFormInput({
      label: field.label,
      value: this.fieldValue(field.key).text,
      placeholder: field.placeholder,
      multiline: field.multiline,
      onChangeValue: (value: string) => { this.setText(field.key, value); },
      onBlurValue: () => { this.autoSave(); }
    })
  }

  // 一个分组内的所有字段（含分隔线），由字段定义驱动。
  @Builder GroupFields(fields: UserProfileFieldDef[]) {
    ForEach(fields, (field: UserProfileFieldDef, index: number) => {
      if (field.place) {
        this.PlaceField(field)
      } else {
        this.TextField(field)
      }
      if (index < fields.length - 1) {
        CollectionFormDivider()
      }
    }, (field: UserProfileFieldDef) => field.key)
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

        ForEach(USER_PROFILE_GROUPS, (group: string) => {
          CollectionFormGroup({
            title: group,
            contentBuilder: () => { this.GroupFields(this.fieldsInGroup(group)) }
          })
        }, (group: string) => group)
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
