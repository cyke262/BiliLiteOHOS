import { preferences } from '@kit.ArkData';
import { window } from '@kit.ArkUI';
import { ConfigurationConstant } from '@kit.AbilityKit';

export interface ThemePreset {
  name: string;
  color: string;
}

export const THEME_PRESETS: ThemePreset[] = [
  { name: '青柠绿', color: '#FF00C853' },
  { name: '薄荷绿', color: '#FF1DB954' },
  { name: '翡翠绿', color: '#FF00B578' },
  { name: '森野绿', color: '#FF3DBE6F' },
  { name: '湖水青', color: '#FF00B4D8' },
  { name: '晴空蓝', color: '#FF2B7FFF' },
  { name: '樱花粉', color: '#FFFF5B8D' },
  { name: '暮光紫', color: '#FF9B6BFF' },
  { name: '暖阳橙', color: '#FFFF8A3D' }
];

const STORE_NAME: string = 'bililite_theme';
const DEFAULT_PRIMARY: string = '#FF1DB954';

export function withAlpha(argb: string, alpha: string): string {
  if (argb.length === 9 && argb.startsWith('#FF')) {
    return `#${alpha}${argb.substring(3)}`;
  }
  return argb;
}

// standard: 普通页面（不全屏布局、底部导航条用实心页面底色）
// immersive: 铺满整屏的页面（内容延伸到状态栏/导航条下方，条透明）
export type WindowChrome = 'standard' | 'immersive';

class ThemeStore {
  private pref: preferences.Preferences | null = null;
  private context: Context | null = null;
  private win: window.Window | null = null;
  primary: string = DEFAULT_PRIMARY;
  dark: boolean = true;
  // 全应用默认沉浸铺满：各页面自己按安全区 inset 留白
  chrome: WindowChrome = 'immersive';
  // 所有窗口布局/系统栏变更串行执行，避免页面切换时异步调用乱序
  private chromeQueue: Promise<void> = Promise.resolve();
  private appliedSignature: string = '';
  private appliedFullscreen: boolean | null = null;
  private initPromise: Promise<void> | null = null;

  init(context: Context): Promise<void> {
    if (this.initPromise === null) {
      this.initPromise = this.load(context);
    }
    return this.initPromise;
  }

  private async load(context: Context): Promise<void> {
    this.context = context;
    this.pref = await preferences.getPreferences(context, STORE_NAME);
    this.primary = this.pref.getSync('primary', DEFAULT_PRIMARY) as string;
    this.dark = this.pref.getSync('dark', true) as boolean;
    this.applyColorMode();
    this.sync();
  }

  // 把应用内深浅色同步给系统（应用级 ColorMode）：
  // HdsTabs 悬浮玻璃、ImmersiveMaterial 等系统材质按应用外观渲染，
  // 否则白天系统浅色时应用内切深色，材质仍是浅色
  private applyColorMode(): void {
    if (this.context === null) {
      return;
    }
    try {
      this.context.getApplicationContext().setColorMode(
        this.dark ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
      );
    } catch (e) {
      console.info('BiliLite', `setColorMode failed: ${JSON.stringify(e)}`);
    }
  }

  // 切换页面级窗口模式；只由“当前可见页面”在 onPageShow 调用，
  // 被覆盖/退出页面不要反向恢复，避免异步调用乱序把状态改回去
  setChrome(mode: WindowChrome): Promise<void> {
    this.chrome = mode;
    return this.enqueueWindow(() => this.applyWindowNow());
  }

  applySystemBar(): Promise<void> {
    return this.enqueueWindow(() => this.applyWindowNow());
  }

  private enqueueWindow(task: () => Promise<void>): Promise<void> {
    const run: Promise<void> = this.chromeQueue.then(task, task);
    this.chromeQueue = run.catch((): void => {});
    return run;
  }

  private async applyWindowNow(): Promise<void> {
    if (this.context === null) {
      return;
    }
    try {
      if (this.win === null) {
        this.win = await window.getLastWindow(this.context);
      }
      const w: window.Window = this.win;
      const immersive: boolean = this.chrome === 'immersive';
      const barColor: string = this.dark ? '#FF0B100E' : '#FFF1F6F3';
      const contentColor: string = this.dark ? '#FFE9F3ED' : '#FF14201A';
      const signature: string = `${immersive ? 1 : 0}|${barColor}|${contentColor}`;
      if (signature === this.appliedSignature) {
        return;
      }
      if (this.appliedFullscreen !== immersive) {
        await w.setWindowLayoutFullScreen(immersive);
        this.appliedFullscreen = immersive;
      }
      await w.setWindowBackgroundColor(barColor);
      // 状态栏始终透明（退出上滑时顶部能透出桌面壁纸）；
      // 底部条在沉浸页透明以露出页面内容与悬浮底栏，普通页用实心页面底色
      await w.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        statusBarContentColor: contentColor,
        navigationBarColor: immersive ? '#00000000' : barColor,
        navigationBarContentColor: contentColor
      });
      this.appliedSignature = signature;
    } catch (e) {
      console.info('BiliLite', `applyWindow failed: ${JSON.stringify(e)}`);
    }
  }

  sync(): void {
    void this.applySystemBar();
    AppStorage.setOrCreate('thPrimary', this.primary);
    AppStorage.setOrCreate('thSoft', withAlpha(this.primary, '26'));
    AppStorage.setOrCreate('thSoftStrong', withAlpha(this.primary, '45'));
    AppStorage.setOrCreate('thDark', this.dark);
    if (this.dark) {
      AppStorage.setOrCreate('thBg', '#FF0B100E');
      AppStorage.setOrCreate('thCard', '#FF151D19');
      AppStorage.setOrCreate('thCardAlt', '#FF1F2A24');
      AppStorage.setOrCreate('thInput', '#FF101713');
      AppStorage.setOrCreate('thText', '#FFE9F3ED');
      AppStorage.setOrCreate('thSub', '#FF85988D');
      AppStorage.setOrCreate('thBorder', '#FF26332C');
      AppStorage.setOrCreate('thDanger', '#FFFF6B6B');
    } else {
      AppStorage.setOrCreate('thBg', '#FFF1F6F3');
      AppStorage.setOrCreate('thCard', '#FFFFFFFF');
      AppStorage.setOrCreate('thCardAlt', '#FFE5EFE9');
      AppStorage.setOrCreate('thInput', '#FFE9F1EC');
      AppStorage.setOrCreate('thText', '#FF14201A');
      AppStorage.setOrCreate('thSub', '#FF6C7F74');
      AppStorage.setOrCreate('thBorder', '#FFD9E6DE');
      AppStorage.setOrCreate('thDanger', '#FFE54D4D');
    }
  }

  async setPrimary(color: string): Promise<void> {
    this.primary = color;
    this.sync();
    if (this.pref !== null) {
      await this.pref.put('primary', color);
      await this.pref.flush();
    }
  }

  async setDark(dark: boolean): Promise<void> {
    this.dark = dark;
    this.applyColorMode();
    this.sync();
    if (this.pref !== null) {
      await this.pref.put('dark', dark);
      await this.pref.flush();
    }
  }
}

export const Theme: ThemeStore = new ThemeStore();
