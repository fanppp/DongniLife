import { AppTheme } from '../../utils/AppTheme';
import { MainTabIndex, mainTabIcon, mainTabLabel } from '../../pages/main/MainTabConfig';
import { FLOATING_MAIN_TABS_INSET } from '../../pages/main/FloatingMainTabs';

export class MainTabPresentationActions {
  private readonly floating: boolean;
  constructor(floating: boolean) { this.floating = floating; }
  inset(): number { return this.floating ? FLOATING_MAIN_TABS_INSET : 0; }
  icon(icon: string): Resource {
    if (icon === 'tab_home') return $r('app.media.tab_home');
    if (icon === 'tab_summary') return $r('app.media.tab_summary');
    if (icon === 'tab_chat') return $r('app.media.tab_chat');
    if (icon === 'tab_task') return $r('app.media.tab_task');
    if (icon === 'tab_agents') return $r('app.media.tab_agents');
    if (icon === 'tab_mine') return $r('app.media.tab_mine');
    return $r('app.media.tab_home');
  }
  tabBar(index: MainTabIndex): BottomTabBarStyle {
    return BottomTabBarStyle.of(this.icon(mainTabIcon(index)), mainTabLabel(index)).layoutMode(LayoutMode.VERTICAL)
      .labelStyle({ font: { size: 12, weight: FontWeight.Medium }, selectedColor: AppTheme.text('#5B5CE2'),
        unselectedColor: AppTheme.text('#747B87'), maxLines: 1 })
      .iconStyle({ selectedColor: AppTheme.text('#5B5CE2'), unselectedColor: AppTheme.text('#747B87') })
      .padding({ left: 2, right: 2, top: 6, bottom: 6 });
  }
}
