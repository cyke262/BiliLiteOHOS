import { webview } from '@kit.ArkWeb';
import { router, window } from '@kit.ArkUI';
import { checkLogin } from '../common/BiliApi';
import { Session } from '../common/Session';
import { Blacklist } from '../common/Blacklist';
import { Theme } from '../common/Theme';
import { ChevronLeftIcon } from '../common/AppIcons';

@Entry
@Component
struct LoginPage {
  @StorageProp('thPrimary') primary: string = '#FF1DB954';
  @StorageProp('thSoft') soft: string = '#261DB954';
  @StorageProp('thBg') bg: string = '#FF0B100E';
  @StorageProp('thCard') card: string = '#FF151D19';
  @StorageProp('thCardAlt') cardAlt: string = '#FF1F2A24';
  @StorageProp('thInput') inputBg: string = '#FF101713';
  @StorageProp('thText') text: string = '#FFE9F3ED';
  @StorageProp('thSub') sub: string = '#FF85988D';
  @StorageProp('thBorder') thBorder: string = '#FF26332C';

  @State cookieInput: string = '';
  @State status: string = '';
  @State loggedUser: string = '';
  @State showWebLogin: boolean = false;
  @State topInset: number = 0;
  @State bottomInset: number = 0;

  private win: window.Window | null = null;
  private controller: webview.WebviewController = new webview.WebviewController();
  private timerId: number = -1;
  private busy: boolean = false;

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
    await Session.init(getContext(this));
    this.loggedUser = Session.user.name;
    void this.refreshSafeInsets();
    this.timerId = setInterval((): void => {
      void this.tryReadWebCookie();
    }, 3000);
  }

  onPageShow(): void {
    // 全应用统一沉浸布局，页面自己按安全区 inset 留白
    void Theme.setChrome('immersive');
    void this.refreshSafeInsets();
  }

  private async refreshSafeInsets(): Promise<void> {
    try {
      if (this.win === null) {
        this.win = await window.getLastWindow(getContext(this));
      }
      const w: window.Window = this.win;
      const sysArea: window.AvoidArea = w.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea: window.AvoidArea = w.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.topInset = px2vp(sysArea.topRect.height);
      this.bottomInset = px2vp(navArea.bottomRect.height);
    } catch (e) {
      console.info('BiliLite', `login safe inset failed: ${JSON.stringify(e)}`);
    }
  }

  aboutToDisappear(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private async tryReadWebCookie(): Promise<void> {
    if (this.busy || Session.isLoggedIn) {
      return;
    }
    try {
      const cookie: string = await webview.WebCookieManager.fetchCookie('https://www.bilibili.com');
      if (cookie.includes('SESSDATA=') && !this.isEmptySessdata(cookie)) {
        this.busy = true;
        await this.applyCookie(cookie);
        this.busy = false;
      }
    } catch (e) {
      console.info('BiliLite', `fetchCookie failed: ${JSON.stringify(e)}`);
    }
  }

  private isEmptySessdata(cookie: string): boolean {
    const parts: string[] = cookie.split(';');
    for (let i: number = 0; i < parts.length; i++) {
      const item: string = parts[i].trim();
      if (item.startsWith('SESSDATA=')) {
        return item.substring(9).trim().length === 0;
      }
    }
    return true;
  }

  private async applyCookie(cookie: string): Promise<void> {
    this.status = '正在验证登录态...';
    await Session.saveCookie(cookie);
    try {
      const ok: boolean = await checkLogin();
      if (ok) {
        this.loggedUser = Session.user.name;
        this.status = `登录成功：${this.loggedUser}`;
        this.showWebLogin = false;
        // 换号 / 首次登录后立即在后台拉取该账号黑名单并写入本地缓存
        void Blacklist.prepare(getContext(this), Session.user.mid, Session.isLoggedIn, true);
        setTimeout((): void => {
          router.back();
        }, 600);
      } else {
        this.status = 'Cookie 无效，请重新登录';
      }
    } catch (e) {
      this.status = `验证失败：${JSON.stringify(e)}`;
    }
  }

  @Builder
  segmentedTab(label: string, active: boolean, onSelect: () => void) {
    Button(label, { type: ButtonType.Capsule })
      .layoutWeight(1)
      .height(34)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(active ? '#FF09100C' : this.sub)
      .backgroundColor(active ? this.primary : Color.Transparent)
      .borderRadius(16)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .onClick((): void => {
        onSelect();
      })
  }

  @Builder
  loggedInCard() {
    Column({ space: 10 }) {
      Stack() {
        Circle({ width: 72, height: 72 })
          .fill(this.soft)
        Text(this.loggedUser.substring(0, 1))
          .fontSize(30)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.primary)
      }
      .width(72)
      .height(72)
      .margin({ bottom: 4 })

      Text(this.loggedUser)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.text)
      Text('已登录 B 站账号')
        .fontSize(12)
        .fontColor(this.sub)

      Button('退出登录', { type: ButtonType.Capsule })
        .height(40)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.sub)
        .backgroundColor(this.cardAlt)
        .border({ width: 1, color: this.thBorder })
        .padding({ left: 26, right: 26 })
        .margin({ top: 8 })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
        .onClick((): void => {
          void Session.logout().then((): void => {
            this.loggedUser = '';
            this.cookieInput = '';
            this.status = '已退出登录';
          });
        })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 26, bottom: 24 })
    .backgroundColor(this.card)
    .borderRadius(22)
    .border({ width: 1, color: this.thBorder })
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Stack() {
          ChevronLeftIcon({ tint: this.text, iconSize: 26 })
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .backgroundColor(this.card)
        .border({ width: 1, color: this.thBorder })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick((): void => {
          router.back();
        })
        Text('登录')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.text)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12 + this.topInset, bottom: 10 })

      if (this.loggedUser.length > 0) {
        Column() {
          this.loggedInCard()
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 24 + this.bottomInset })
      } else {
        Column({ space: 12 }) {
          Row({ space: 4 }) {
            this.segmentedTab('网页扫码登录', this.showWebLogin, (): void => {
              this.showWebLogin = true;
            })
            this.segmentedTab('粘贴 Cookie', !this.showWebLogin, (): void => {
              this.showWebLogin = false;
            })
          }
          .width('100%')
          .padding(4)
          .backgroundColor(this.card)
          .borderRadius(20)
          .border({ width: 1, color: this.thBorder })

          if (this.status.length > 0) {
            Text(this.status)
              .fontSize(12)
              .fontColor(this.primary)
              .backgroundColor(this.soft)
              .borderRadius(12)
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .width('100%')
          }

          if (this.showWebLogin) {
            Text('在下方网页扫码或账号登录，成功后自动保存登录态')
              .fontSize(12)
              .fontColor(this.sub)
              .width('100%')
            Column() {
              Web({
                src: 'https://passport.bilibili.com/login',
                controller: this.controller
              })
                .width('100%')
                .height('100%')
                .backgroundColor(this.bg)
            }
            .width('100%')
            .layoutWeight(1)
            .borderRadius(18)
            .clip(true)
            .border({ width: 1, color: this.thBorder })
          } else {
            Text('粘贴浏览器中的完整 Cookie（需包含 SESSDATA）')
              .fontSize(12)
              .fontColor(this.sub)
              .width('100%')
            TextArea({ placeholder: 'SESSDATA=xxx; bili_jct=xxx; DedeUserID=xxx', text: this.cookieInput })
              .width('100%')
              .height(190)
              .fontSize(13)
              .fontColor(this.text)
              .placeholderColor(this.sub)
              .backgroundColor(this.inputBg)
              .border({ width: 1, color: this.thBorder })
              .borderRadius(16)
              .padding(14)
              .onChange((value: string): void => {
                this.cookieInput = value;
              })
            Button('保存并登录', { type: ButtonType.Capsule })
              .width('100%')
              .height(46)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FF09100C')
              .backgroundColor(this.primary)
              .margin({ top: 4 })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick((): void => {
                if (this.cookieInput.trim().length === 0) {
                  this.status = '请先粘贴 Cookie';
                  return;
                }
                void this.applyCookie(this.cookieInput);
              })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, top: 12, bottom: 12 + this.bottomInset })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.bg)
  }
}
