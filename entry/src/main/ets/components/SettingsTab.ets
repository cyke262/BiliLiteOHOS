import { router } from '@kit.ArkUI';
import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { Session } from '../common/Session';
import { Blacklist } from '../common/Blacklist';
import { Theme, THEME_PRESETS, ThemePreset } from '../common/Theme';
import { PlaySettings } from '../common/PlaySettings';

@Component
export struct SettingsTab {
  @StorageProp('thPrimary') primary: string = '#FF1DB954';
  @StorageProp('thSoft') soft: string = '#261DB954';
  @StorageProp('thBg') bg: string = '#FF0B100E';
  @StorageProp('thCard') card: string = '#FF151D19';
  @StorageProp('thCardAlt') cardAlt: string = '#FF1F2A24';
  @StorageProp('thText') text: string = '#FFE9F3ED';
  @StorageProp('thSub') sub: string = '#FF85988D';
  @StorageProp('thBorder') thBorder: string = '#FF26332C';
  @StorageProp('thDark') dark: boolean = true;
  @StorageProp('homeTopInset') topInset: number = 0;
  @StorageProp('homeBottomInset') bottomInset: number = 0;

  @State userName: string = '';
  @State cacheSize: string = '0 B';
  @State toastMsg: string = '';
  @State backgroundPlay: boolean = false;
  private toastTimer: number = 0;

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
    await Session.init(getContext(this));
    await PlaySettings.init(getContext(this));
    this.backgroundPlay = PlaySettings.isBackgroundPlayEnabled();
    this.userName = Session.user.name;
    this.refreshCacheSize();
  }

  aboutToDisappear(): void {
    if (this.toastTimer > 0) {
      clearTimeout(this.toastTimer);
      this.toastTimer = 0;
    }
  }

  private formatSize(bytes: number): string {
    if (bytes < 1024) {
      return `${bytes} B`;
    }
    if (bytes < 1024 * 1024) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
  }

  private dirSize(path: string): number {
    let total: number = 0;
    try {
      const names: string[] = fileIo.listFileSync(path);
      for (let i: number = 0; i < names.length; i++) {
        const full: string = `${path}/${names[i]}`;
        const stat: fileIo.Stat = fileIo.statSync(full);
        if (stat.isDirectory()) {
          total += this.dirSize(full);
        } else {
          total += stat.size;
        }
      }
    } catch (e) {
      console.info('BiliLite', `stat cache failed: ${JSON.stringify(e)}`);
    }
    return total;
  }

  private refreshCacheSize(): void {
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    this.cacheSize = this.formatSize(this.dirSize(context.cacheDir));
  }

  private clearCache(): void {
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    try {
      const names: string[] = fileIo.listFileSync(context.cacheDir);
      for (let i: number = 0; i < names.length; i++) {
        const full: string = `${context.cacheDir}/${names[i]}`;
        const stat: fileIo.Stat = fileIo.statSync(full);
        if (stat.isDirectory()) {
          fileIo.rmdirSync(full);
        } else {
          fileIo.unlinkSync(full);
        }
      }
      this.refreshCacheSize();
      this.showToast('缓存已清理');
    } catch (e) {
      this.showToast(`清理失败：${JSON.stringify(e)}`);
    }
  }

  private showToast(msg: string): void {
    if (this.toastTimer > 0) {
      clearTimeout(this.toastTimer);
    }
    this.toastMsg = msg;
    this.toastTimer = setTimeout((): void => {
      this.toastMsg = '';
      this.toastTimer = 0;
    }, 2000);
  }

  private presetName(): string {
    for (let i: number = 0; i < THEME_PRESETS.length; i++) {
      if (THEME_PRESETS[i].color === this.primary) {
        return THEME_PRESETS[i].name;
      }
    }
    return '自定义';
  }

  @Builder
  groupTitle(title: string) {
    Text(title)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.sub)
      .width('100%')
      .textAlign(TextAlign.Start)
      .padding({ left: 6, top: 12, bottom: 8 })
  }

  @Builder
  iconBadge(symbol: Resource) {
    Stack() {
      Circle({ width: 36, height: 36 })
        .fill(this.soft)
      SymbolGlyph(symbol)
        .fontSize(19)
        .fontColor([this.primary])
    }
    .width(36)
    .height(36)
  }

  @Builder
  rowDivider() {
    Divider()
      .strokeWidth(1)
      .color(this.thBorder)
      .margin({ left: 64, right: 16 })
  }

  @Builder
  toastView() {
    if (this.toastMsg.length > 0) {
      Text(this.toastMsg)
        .fontSize(13)
        .fontColor('#FFFFFFFF')
        .backgroundColor('#CC1F2A23')
        .borderRadius(20)
        .padding({ left: 18, right: 18, top: 10, bottom: 10 })
        .margin({ bottom: 100 + this.bottomInset })
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        Column({ space: 2 }) {
          Text('设置')
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.text)
          Text('外观 · 播放 · 账号 · 存储')
            .fontSize(12)
            .fontColor(this.sub)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 18, right: 16, top: 14 + this.topInset, bottom: 4 })

        List() {
          ListItem() {
            Column() {
              this.groupTitle('外观')
              Column() {
                Row({ space: 12 }) {
                  this.iconBadge($r('sys.symbol.paintbrush'))
                  Column({ space: 2 }) {
                    Text('主题颜色')
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.text)
                    Text('选择一个喜欢的强调色')
                      .fontSize(12)
                      .fontColor(this.sub)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Text(this.presetName())
                    .fontSize(14)
                    .fontColor(this.primary)
                }
                .width('100%')
                .height(66)
                .padding({ left: 16, right: 16 })
                .alignItems(VerticalAlign.Center)

                Scroll() {
                  Row({ space: 8 }) {
                    ForEach(THEME_PRESETS, (preset: ThemePreset): void => {
                      Stack() {
                        Stack() {
                          Circle({ width: 36, height: 36 })
                            .fill(preset.color)
                          if (this.primary === preset.color) {
                            SymbolGlyph($r('sys.symbol.checkmark'))
                              .fontSize(16)
                              .fontColor(['#FFFFFFFF'])
                          }
                        }
                        .width(36)
                        .height(36)
                      }
                      .width(46)
                      .height(46)
                      .borderRadius(23)
                      .border({ width: this.primary === preset.color ? 2 : 0, color: this.primary })
                      .backgroundColor(this.primary === preset.color ? this.soft : Color.Transparent)
                      .onClick((): void => {
                        void Theme.setPrimary(preset.color);
                      })
                    }, (preset: ThemePreset): string => preset.color)
                  }
                  .padding({ left: 16, right: 16, top: 2, bottom: 14 })
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .edgeEffect(EdgeEffect.None)
                .width('100%')

                this.rowDivider()

                Row({ space: 12 }) {
                  this.iconBadge($r('sys.symbol.sun_max'))
                  Column({ space: 2 }) {
                    Text('深色模式')
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.text)
                    Text('关闭可切换为浅色外观')
                      .fontSize(12)
                      .fontColor(this.sub)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Toggle({ type: ToggleType.Switch, isOn: this.dark })
                    .selectedColor(this.primary)
                    .switchPointColor('#FFFFFFFF')
                    .onChange((isOn: boolean): void => {
                      void Theme.setDark(isOn);
                    })
                }
                .width('100%')
                .height(66)
                .padding({ left: 16, right: 16 })
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
              .backgroundColor(this.card)
              .borderRadius(22)
              .border({ width: 1, color: this.thBorder })
              .clip(true)
            }
            .width('100%')
          }

          ListItem() {
            Column() {
              this.groupTitle('播放')
              Row({ space: 12 }) {
                this.iconBadge($r('sys.symbol.bolt'))
                Column({ space: 2 }) {
                  Text('后台播放')
                    .fontSize(16)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.text)
                  Text('切到后台或离开应用后继续播放')
                    .fontSize(12)
                    .fontColor(this.sub)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.backgroundPlay })
                  .selectedColor(this.primary)
                  .switchPointColor('#FFFFFFFF')
                  .onChange((isOn: boolean): void => {
                    this.backgroundPlay = isOn;
                    void PlaySettings.setBackgroundPlay(isOn).then((): void => {
                      this.showToast(isOn ? '已开启后台播放' : '已关闭后台播放');
                    });
                  })
              }
              .width('100%')
              .height(66)
              .padding({ left: 16, right: 16 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor(this.card)
              .borderRadius(22)
              .border({ width: 1, color: this.thBorder })
            }
            .width('100%')
          }

          ListItem() {
            Column() {
              this.groupTitle('账号')
              Row({ space: 12 }) {
                Stack() {
                  Circle({ width: 36, height: 36 })
                    .fill(this.soft)
                  if (this.userName.length > 0) {
                    Text(this.userName.substring(0, 1))
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.primary)
                  } else {
                    SymbolGlyph($r('sys.symbol.person_fill'))
                      .fontSize(18)
                      .fontColor([this.primary])
                  }
                }
                .width(36)
                .height(36)

                Column({ space: 2 }) {
                  Text(this.userName.length > 0 ? this.userName : '未登录')
                    .fontSize(16)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.text)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.userName.length > 0 ? '已同步 B 站登录态' : '登录后可以观看更高清晰度')
                    .fontSize(12)
                    .fontColor(this.sub)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                if (this.userName.length > 0) {
                  Button('退出', { type: ButtonType.Capsule })
                    .fontSize(13)
                    .height(34)
                    .fontColor(this.sub)
                    .backgroundColor(this.cardAlt)
                    .padding({ left: 16, right: 16 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick((): void => {
                      void Session.logout().then((): void => {
                        this.userName = '';
                        void Blacklist.prepare(getContext(this), '', false);
                        this.showToast('已退出登录');
                      });
                    })
                } else {
                  Button('登录', { type: ButtonType.Capsule })
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .height(34)
                    .fontColor('#FF09100C')
                    .backgroundColor(this.primary)
                    .padding({ left: 18, right: 18 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick((): void => {
                      router.pushUrl({ url: 'pages/LoginPage' });
                    })
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 15, bottom: 15 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor(this.card)
              .borderRadius(22)
              .border({ width: 1, color: this.thBorder })
            }
            .width('100%')
          }

          ListItem() {
            Column() {
              this.groupTitle('存储')
              Row({ space: 12 }) {
                this.iconBadge($r('sys.symbol.externaldrive'))
                Column({ space: 2 }) {
                  Text('清理缓存')
                    .fontSize(16)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.text)
                  Text(`当前占用 ${this.cacheSize} · 播放不落盘`)
                    .fontSize(12)
                    .fontColor(this.sub)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button('清理', { type: ButtonType.Capsule })
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .height(34)
                  .fontColor(this.primary)
                  .backgroundColor(this.soft)
                  .padding({ left: 18, right: 18 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick((): void => {
                    this.clearCache();
                  })
              }
              .width('100%')
              .height(66)
              .padding({ left: 16, right: 16 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor(this.card)
              .borderRadius(22)
              .border({ width: 1, color: this.thBorder })
            }
            .width('100%')
          }

          ListItem() {
            Column() {
              this.groupTitle('关于')
              Row({ space: 12 }) {
                Stack() {
                  Circle({ width: 36, height: 36 })
                    .fill(this.primary)
                  SymbolGlyph($r('sys.symbol.play_fill'))
                    .fontSize(18)
                    .fontColor(['#FF09100C'])
                }
                .width(36)
                .height(36)

                Column({ space: 3 }) {
                  Text('BiliLite')
                    .fontSize(16)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.text)
                  Text('版本 1.0 · 纯 ArkTS / ArkUI 原生构建')
                    .fontSize(12)
                    .fontColor(this.sub)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
              }
              .width('100%')
              .padding(15)
              .alignItems(VerticalAlign.Center)
              .backgroundColor(this.card)
              .borderRadius(22)
              .border({ width: 1, color: this.thBorder })

              Text('仅保留登录、搜索与播放')
                .fontSize(12)
                .fontColor(this.sub)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 18, bottom: 8 })
            }
            .width('100%')
            // 底部留白放在滚动内容内部，避免 List 容器的 padding 把内容裁剪出底部黑色空带
            .padding({ bottom: 108 + this.bottomInset })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.bg)

      this.toastView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.bg)
  }
}
