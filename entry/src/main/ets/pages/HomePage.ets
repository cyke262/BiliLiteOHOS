import { curves, window } from '@kit.ArkUI';
import { DividerMode, HdsTabs, HdsTabsController, hdsMaterial } from '@kit.UIDesignKit';
import { Theme } from '../common/Theme';
import { SearchTab } from '../components/SearchTab';
import { MineTab } from '../components/MineTab';
import { SettingsTab } from '../components/SettingsTab';

const TAB_ICON_PRESS_CURVE = curves.responsiveSpringMotion(0.18, 0.88);
const TAB_ICON_RELEASE_CURVE = curves.springMotion(0.32, 0.64);

@Entry
@Component
struct HomePage {
  @StorageProp('thPrimary') primary: string = '#FF1DB954';
  @StorageProp('thSub') sub: string = '#FF85988D';
  @StorageProp('thBg') bg: string = '#FF0B100E';
  @StorageProp('thDark') dark: boolean = true;
  @State activeTab: number = 0;
  @State pressedTab: number = -1;
  @State topInset: number = 0;
  @State bottomInset: number = 0;
  private controller: HdsTabsController = new HdsTabsController();
  private win: window.Window | null = null;

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
  }

  private async enterImmersive(): Promise<void> {
    try {
      if (this.win === null) {
        this.win = await window.getLastWindow(getContext(this));
      }
      const w: window.Window = this.win;
      await w.setWindowLayoutFullScreen(true);
      const sysArea: window.AvoidArea = w.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea: window.AvoidArea = w.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.topInset = px2vp(sysArea.topRect.height);
      this.bottomInset = px2vp(navArea.bottomRect.height);
      AppStorage.setOrCreate('homeTopInset', this.topInset);
      AppStorage.setOrCreate('homeBottomInset', this.bottomInset);
      // 页面自己铺满整屏，底栏与导航条都透明，露出页面内容与悬浮胶囊
      Theme.setImmersive(true);
    } catch (e) {
      console.info('BiliLite', `home immersive failed: ${JSON.stringify(e)}`);
    }
  }

  private async leaveImmersive(): Promise<void> {
    if (this.win === null) {
      return;
    }
    try {
      Theme.setImmersive(false);
      await this.win.setWindowLayoutFullScreen(false);
    } catch (e) {
      console.info('BiliLite', `home restore layout failed: ${JSON.stringify(e)}`);
    }
  }

  onPageShow(): void {
    void this.enterImmersive();
    // 从播放页返回首页时通知“我的”页刷新观看历史
    AppStorage.setOrCreate('historyVersion', Date.now());
  }

  onPageHide(): void {
    this.pressedTab = -1;
    void this.leaveImmersive();
  }

  aboutToDisappear(): void {
    void this.leaveImmersive();
  }

  private onRootTabTouch(index: number, type: TouchType): void {
    if (type === TouchType.Down) {
      this.pressedTab = index;
    } else if (this.pressedTab === index && (type === TouchType.Up || type === TouchType.Cancel)) {
      this.pressedTab = -1;
    }
  }

  @Builder
  tabLabel(index: number, label: string, symbol: Resource) {
    Column({ space: 3 }) {
      SymbolGlyph(symbol)
        .fontSize(23)
        .scale({
          x: this.pressedTab === index ? 0.86 : 1,
          y: this.pressedTab === index ? 0.86 : 1
        })
        .animation({
          curve: this.pressedTab === index ? TAB_ICON_PRESS_CURVE : TAB_ICON_RELEASE_CURVE
        })
        .fontColor([this.activeTab === index ? this.primary : this.sub])
      Text(label)
        .fontSize(11)
        .fontWeight(this.activeTab === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.activeTab === index ? this.primary : this.sub)
    }
    .width('100%')
    .height(56)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(Color.Transparent)
    .onTouch((event: TouchEvent): void => {
      this.onRootTabTouch(index, event.type);
    })
  }

  build() {
    HdsTabs({ index: this.activeTab, controller: this.controller }) {
      TabContent() {
        SearchTab()
      }.tabBar(this.tabLabel(0, '搜索', $r('sys.symbol.magnifyingglass')))

      TabContent() {
        MineTab()
      }.tabBar(this.tabLabel(1, '我的', $r('sys.symbol.person')))

      TabContent() {
        SettingsTab()
      }.tabBar(this.tabLabel(2, '设置', $r('sys.symbol.gearshape')))
    }
    .barOverlap(true)
    .barBackgroundColor(Color.Transparent)
    .barBackgroundEffect({
      radius: 28,
      color: this.dark ? '#4D1A231E' : '#80FFFFFF'
    })
    .barFloatingStyle({
      barBottomMargin: this.bottomInset > 0 ? Math.max(0, this.bottomInset - 6) : 12,
      gradientMask: { maskColor: Color.Transparent },
      adaptToHandedness: true,
      lightColor: this.primary,
      systemMaterialEffect: {
        materialType: hdsMaterial.MaterialType.IMMERSIVE,
        materialLevel: hdsMaterial.MaterialLevel.EXQUISITE
      }
    })
    .animationDuration(0)
    .scrollable(true)
    .barPosition(BarPosition.End)
    .divider({ mode: DividerMode.NONE })
    .onChange((index: number): void => {
      this.activeTab = index;
      this.pressedTab = -1;
    })
    .width('100%')
    .height('100%')
    .backgroundColor(this.bg)
  }
}
