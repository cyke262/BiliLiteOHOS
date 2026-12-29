import { router } from '@kit.ArkUI';
import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { Session } from '../common/Session';
import { Blacklist } from '../common/Blacklist';
import { Theme, THEME_PRESETS, ThemePreset } from '../common/Theme';
import { PlaySettings } from '../common/PlaySettings';
import { CdnPicker, CDN_OPTIONS, CdnOption, CdnResult } from '../common/CdnPicker';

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
  @State cdnHost: string = '';
  @State cdnPanel: boolean = false;
  @State cdnTesting: boolean = false;
  @State cdnResults: CdnResult[] = [];
  @State cdnFastestHost: string = '';
  private toastTimer: number = 0;

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
    await Session.init(getContext(this));
    await PlaySettings.init(getContext(this));
    await CdnPicker.init(getContext(this));
    this.backgroundPlay = PlaySettings.isBackgroundPlayEnabled();
    this.cdnHost = CdnPicker.getSelectedHost();
    this.cdnResults = CdnPicker.getLastResults();
    this.cdnFastestHost = this.fastestOf(this.cdnResults);
    this.userName = Session.user.name;
    this.refreshCacheSize();
  }

  private fastestOf(results: CdnResult[]): string {
    let host: string = '';
    let bestMs: number = 999999;
    for (let i: number = 0; i < results.length; i++) {
      if (results[i].ok && results[i].ms < bestMs) {
        bestMs = results[i].ms;
        host = results[i].host;
      }
    }
    return host;
  }

  private cdnNameOf(host: string): string {
    for (let i: number = 0; i < CDN_OPTIONS.length; i++) {
      if (CDN_OPTIONS[i].host === host) {
        return CDN_OPTIONS[i].name;
      }
    }
    return '原线路';
  }

  private cdnResultFor(host: string): CdnResult | null {
    for (let i: number = 0; i < this.cdnResults.length; i++) {
      if (this.cdnResults[i].host === host) {
        return this.cdnResults[i];
      }
    }
    return null;
  }

  private cdnSpeedText(host: string): string {
    const r: CdnResult | null = this.cdnResultFor(host);
    if (r === null) {
      return this.cdnTesting ? '测速中' : '—';
    }
    if (!r.ok) {
      return '不可用';
    }
    return `${r.ms}ms · ${r.speedKb}KB/s`;
  }

  private cdnSpeedOk(host: string): boolean {
    const r: CdnResult | null = this.cdnResultFor(host);
    return r === null || r.ok;
  }

  private openCdnPanel(): void {
    this.cdnPanel = true;
    if (this.cdnResults.length === 0 && !this.cdnTesting) {
      this.startCdnTest();
    }
  }

  private startCdnTest(): void {
    if (this.cdnTesting) {
      return;
    }
    this.cdnTesting = true;
    CdnPicker.speedTest().then((results: CdnResult[]): void => {
      this.cdnResults = results;
      this.cdnFastestHost = this.fastestOf(results);
      this.cdnTesting = false;
    }).catch((e: Error): void => {
      this.cdnTesting = false;
      this.showToast(`测速失败：${e.message}`);
    });
  }

  private selectCdn(host: string, name: string): void {
    void CdnPicker.setSelectedHost(host).then((): void => {
      this.cdnHost = host;
      this.showToast(host.length === 0 ? '已切换为原线路' : `已选择 ${name}`);
    });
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

  @Builder
  cdnRow(opt: CdnOption) {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Text(opt.name)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.text)
          if (this.cdnHost === opt.host) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(14)
              .fontColor([this.primary])
          }
          if (this.cdnFastestHost === opt.host && opt.host !== this.cdnHost) {
            Text('最快')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFFFF')
              .backgroundColor(this.primary)
              .borderRadius(5)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          }
        }
        .alignItems(VerticalAlign.Center)

        if (opt.host.length > 0) {
          Text(opt.host)
            .fontSize(10)
            .fontColor(this.sub)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(this.cdnSpeedText(opt.host))
        .fontSize(11)
        .fontColor(this.cdnSpeedOk(opt.host) ? this.sub : '#FFE05A5A')
        .maxLines(1)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .backgroundColor(this.cdnHost === opt.host ? this.soft : this.cardAlt)
    .borderRadius(14)
    .margin({ top: 4, bottom: 4 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick((): void => {
      this.selectCdn(opt.host, opt.name);
    })
  }

  @Builder
  cdnPanelSheet() {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text('CDN 线路')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.text)
          Text('测速约消耗 1 MB 流量，结果仅供参考')
            .fontSize(12)
            .fontColor(this.sub)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.cdnTesting) {
          Text('测速中…')
            .fontSize(13)
            .fontColor(this.sub)
            .padding({ left: 12, right: 12 })
        } else {
          Button(this.cdnResults.length > 0 ? '重新测速' : '开始测速', { type: ButtonType.Capsule })
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .height(34)
            .fontColor(this.primary)
            .backgroundColor(this.soft)
            .padding({ left: 16, right: 16 })
            .onClick((): void => {
              this.startCdnTest();
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (!this.cdnTesting && this.cdnResults.length > 0) {
        Row({ space: 8 }) {
          Text(this.cdnFastestHost.length > 0
            ? `最快：${this.cdnNameOf(this.cdnFastestHost)}`
            : '暂无可用线路')
            .fontSize(12)
            .fontColor(this.sub)
            .layoutWeight(1)
          if (this.cdnFastestHost.length > 0 && this.cdnFastestHost !== this.cdnHost) {
            Button('使用最快线路', { type: ButtonType.Capsule })
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .height(30)
              .fontColor('#FFFFFFFF')
              .backgroundColor(this.primary)
              .padding({ left: 14, right: 14 })
              .onClick((): void => {
                this.selectCdn(this.cdnFastestHost, this.cdnNameOf(this.cdnFastestHost));
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      Scroll() {
        Column() {
          ForEach(CDN_OPTIONS, (opt: CdnOption): void => {
            this.cdnRow(opt)
          }, (opt: CdnOption): string => opt.host)
        }
        .width('100%')
      }
      .constraintSize({ maxHeight: 430 })
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 16, bottom: 18 + this.bottomInset })
    .backgroundColor(this.bg)
    .borderRadius({ topLeft: 24, topRight: 24 })
    .onClick((): void => {
      // 拦截点击，避免穿透到遮罩关闭面板
    })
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
              Column() {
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

                this.rowDivider()

                Row({ space: 12 }) {
                  this.iconBadge($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                  Column({ space: 2 }) {
                    Text('CDN 线路')
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.text)
                    Text('测速并选择更快的视频节点')
                      .fontSize(12)
                      .fontColor(this.sub)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Text(this.cdnNameOf(this.cdnHost))
                    .fontSize(14)
                    .fontColor(this.primary)
                    .maxLines(1)
                }
                .width('100%')
                .height(66)
                .padding({ left: 16, right: 16 })
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                .onClick((): void => {
                  this.openCdnPanel();
                })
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

      if (this.cdnPanel) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#99000000')
          .onClick((): void => {
            this.cdnPanel = false;
          })
        this.cdnPanelSheet()
      }

      this.toastView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.bg)
  }
}
