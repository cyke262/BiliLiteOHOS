import { preferences } from '@kit.ArkData';
import { window } from '@kit.ArkUI';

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

class ThemeStore {
  private pref: preferences.Preferences | null = null;
  private context: Context | null = null;
  primary: string = DEFAULT_PRIMARY;
  dark: boolean = true;
  // 页面沉浸铺满（内容延伸到底部导航条下方）时，底部条保持透明露出页面内容
  immersive: boolean = false;

  setImmersive(on: boolean): void {
    if (this.immersive === on) {
      return;
    }
    this.immersive = on;
    void this.applySystemBar();
  }

  async init(context: Context): Promise<void> {
    this.context = context;
    if (this.pref === null) {
      this.pref = await preferences.getPreferences(context, STORE_NAME);
      this.primary = this.pref.getSync('primary', DEFAULT_PRIMARY) as string;
      this.dark = this.pref.getSync('dark', true) as boolean;
    }
    this.sync();
  }

  async applySystemBar(): Promise<void> {
    if (this.context === null) {
      return;
    }
    try {
      const win: window.Window = await window.getLastWindow(this.context);
      const barColor: string = this.dark ? '#FF0B100E' : '#FFF1F6F3';
      const contentColor: string = this.dark ? '#FFE9F3ED' : '#FF14201A';
      win.setWindowBackgroundColor(barColor);
      // 状态栏始终透明（退出上滑时顶部能透出桌面壁纸）；
      // 底部条在普通页面用实心页面底色，沉浸页透明以露出内容与悬浮底栏
      await win.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        statusBarContentColor: contentColor,
        navigationBarColor: this.immersive ? '#00000000' : barColor,
        navigationBarContentColor: contentColor
      });
    } catch (e) {
      console.info('BiliLite', `applySystemBar failed: ${JSON.stringify(e)}`);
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
    this.sync();
    if (this.pref !== null) {
      await this.pref.put('dark', dark);
      await this.pref.flush();
    }
  }
}

export const Theme: ThemeStore = new ThemeStore();
