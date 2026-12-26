import { webview } from '@kit.ArkWeb';
import { router } from '@kit.ArkUI';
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

  private controller: webview.WebviewController = new webview.WebviewController();
  private timerId: number = -1;
  private busy: boolean = false;

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
    await Session.init(getContext(this));
    this.loggedUser = Session.user.name;
    this.timerId = setInterval((): void => {
      void this.tryReadWebCookie();
    }, 3000);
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
        .onClick((): void => {
          router.back();
        })
        Text('登录')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.text)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 10 })

      if (this.loggedUser.length > 0) {
        Column() {
          Column({ space: 16 }) {
            Stack() {
              Circle({ width: 64, height: 64 }).fill(this.soft)
              Text(this.loggedUser.substring(0, 1))
                .fontSize(28)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.primary)
            }
            .width(64)
            .height(64)

            Text(`当前已登录：${this.loggedUser}`)
              .fontSize(16)
              .fontColor(this.text)
            Button('退出登录')
              .fontSize(14)
              .fontColor(this.sub)
              .backgroundColor(this.cardAlt)
              .height(40)
              .borderRadius(20)
              .padding({ left: 24, right: 24 })
              .onClick((): void => {
                void Session.logout().then((): void => {
                  this.loggedUser = '';
                  this.cookieInput = '';
                  this.status = '已退出登录';
                });
              })
          }
          .width('100%')
          .padding(20)
          .backgroundColor(this.card)
          .borderRadius(14)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12 })
      } else {
        Row({ space: 8 }) {
          Button('网页扫码登录')
            .layoutWeight(1)
            .height(40)
            .fontSize(13)
            .fontColor(this.showWebLogin ? '#FF09100C' : this.sub)
            .backgroundColor(this.showWebLogin ? this.primary : this.card)
            .borderRadius(12)
            .onClick((): void => {
              this.showWebLogin = true;
            })
          Button('粘贴 Cookie')
            .layoutWeight(1)
            .height(40)
            .fontSize(13)
            .fontColor(!this.showWebLogin ? '#FF09100C' : this.sub)
            .backgroundColor(!this.showWebLogin ? this.primary : this.card)
            .borderRadius(12)
            .onClick((): void => {
              this.showWebLogin = false;
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10 })

        if (this.status.length > 0) {
          Text(this.status)
            .fontSize(12)
            .fontColor(this.primary)
            .padding({ left: 16, right: 16, top: 10 })
            .width('100%')
        }

        if (this.showWebLogin) {
          Column({ space: 8 }) {
            Text('在下方网页扫码或账号登录，成功后自动保存登录态')
              .fontSize(12)
              .fontColor(this.sub)
              .width('100%')
            Web({
              src: 'https://passport.bilibili.com/login',
              controller: this.controller
            })
              .layoutWeight(1)
              .width('100%')
              .backgroundColor(this.bg)
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16, top: 10, bottom: 12 })
        } else {
          Column({ space: 12 }) {
            Text('粘贴浏览器中的完整 Cookie（需包含 SESSDATA）')
              .fontSize(12)
              .fontColor(this.sub)
              .width('100%')
            TextArea({ placeholder: 'SESSDATA=xxx; bili_jct=xxx; DedeUserID=xxx', text: this.cookieInput })
              .width('100%')
              .height(180)
              .fontSize(13)
              .fontColor(this.text)
              .placeholderColor(this.sub)
              .backgroundColor(this.inputBg)
              .border({ width: 1, color: this.thBorder })
              .borderRadius(12)
              .padding(12)
              .onChange((value: string): void => {
                this.cookieInput = value;
              })
            Button('保存并登录')
              .width('100%')
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FF09100C')
              .backgroundColor(this.primary)
              .borderRadius(12)
              .onClick((): void => {
                if (this.cookieInput.trim().length === 0) {
                  this.status = '请先粘贴 Cookie';
                  return;
                }
                void this.applyCookie(this.cookieInput);
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14 })
        }
      }
      Blank()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.bg)
  }
}
