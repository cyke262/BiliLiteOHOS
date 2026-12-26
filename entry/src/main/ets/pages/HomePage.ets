import { Theme } from '../common/Theme';
import { PersonIcon, SearchIcon, SettingsIcon } from '../common/AppIcons';
import { SearchTab } from '../components/SearchTab';
import { MineTab } from '../components/MineTab';
import { SettingsTab } from '../components/SettingsTab';

@Entry
@Component
struct HomePage {
  @StorageProp('thPrimary') primary: string = '#FF1DB954';
  @StorageProp('thSub') sub: string = '#FF85988D';
  @StorageProp('thBg') bg: string = '#FF0B100E';
  @StorageProp('thBorder') thBorder: string = '#FF26332C';
  @State activeTab: number = 0;
  private controller: TabsController = new TabsController();

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
  }

  onPageShow(): void {
    // 从播放页返回首页时通知“我的”页刷新观看历史
    AppStorage.setOrCreate('historyVersion', Date.now());
  }

  @Builder
  tabBarItem(index: number, title: string) {
    Column({ space: 3 }) {
      if (index === 0) {
        SearchIcon({ tint: this.activeTab === index ? this.primary : this.sub, iconSize: 26 })
      } else if (index === 1) {
        PersonIcon({
          tint: this.activeTab === index ? this.primary : this.sub,
          iconSize: 26,
          filled: this.activeTab === index
        })
      } else {
        SettingsIcon({ tint: this.activeTab === index ? this.primary : this.sub, iconSize: 26 })
      }
      Text(title)
        .fontSize(12)
        .fontWeight(this.activeTab === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.activeTab === index ? this.primary : this.sub)
      Row()
        .width(18)
        .height(2)
        .borderRadius(1)
        .backgroundColor(this.activeTab === index ? this.primary : Color.Transparent)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.bg)
    .border({ width: { top: 1 }, color: this.thBorder })
  }

  build() {
    Tabs({ controller: this.controller, index: this.activeTab }) {
      TabContent() {
        SearchTab()
      }.tabBar(this.tabBarItem(0, '搜索'))

      TabContent() {
        MineTab()
      }.tabBar(this.tabBarItem(1, '我的'))

      TabContent() {
        SettingsTab()
      }.tabBar(this.tabBarItem(2, '设置'))
    }
    .barPosition(BarPosition.End)
    .barMode(BarMode.Fixed)
    .barHeight(68)
    .animationDuration(180)
    .onChange((index: number): void => {
      this.activeTab = index;
    })
    .width('100%')
    .height('100%')
    .backgroundColor(this.bg)
  }
}
