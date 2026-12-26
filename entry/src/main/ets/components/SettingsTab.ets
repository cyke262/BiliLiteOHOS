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
  @StorageProp('thDark') dark: boolean = true;

  @State userName: string = '';
  @State cacheSize: string = '0 B';
  @State toastMsg: string = '';
  @State backgroundPlay: boolean = false;

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
    await Session.init(getContext(this));
    await PlaySettings.init(getContext(this));
    this.backgroundPlay = PlaySettings.isBackgroundPlayEnabled();
    this.userName = Session.user.name;
    this.refreshCacheSize();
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
    this.toastMsg = msg;
    setTimeout((): void => {
      this.toastMsg = '';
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
      .fontSize(12)
      .fontColor(this.sub)
      .width('100%')
      .textAlign(TextAlign.Start)
      .padding({ left: 14, top: 14, bottom: 8 })
  }

  @Builder
  toastView() {
    if (this.toastMsg.length > 0) {
      Text(this.toastMsg)
        .fontSize(13)
        .fontColor('#FFFFFFFF')
        .backgroundColor('#CC1F2A23')
        .borderRadius(18)
        .padding({ left: 18, right: 18, top: 9, bottom: 9 })
        .position({ x: '20%', y: '80%' })
    }
  }

  build() {
    Stack() {
      Column() {
        Column({ space: 2 }) {
          Text('设置')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.text)
          Text('外观 · 账号 · 存储')
            .fontSize(11)
            .fontColor(this.sub)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 12, bottom: 4 })

        List() {
          ListItem() {
            Column() {
              this.groupTitle('外观')
              Column({ space: 14 }) {
                Column({ space: 12 }) {
                  Row() {
                    Text('主题颜色')
                      .fontSize(14)
                      .fontColor(this.text)
                    Blank()
                    Text(this.presetName())
                      .fontSize(12)
                      .fontColor(this.sub)
                  }
                  .width('100%')

                  Grid() {
                    ForEach(THEME_PRESETS, (preset: ThemePreset): void => {
                      GridItem() {
                        Row() {
                          Stack() {
                            Circle({ width: 30, height: 30 })
                              .fill(preset.color)
                            if (this.primary === preset.color) {
                              Circle({ width: 10, height: 10 })
                                .fill('#FFFFFFFF')
                            }
                          }
                          .width(36)
                          .height(36)
                          .borderRadius(18)
                          .border({ width: this.primary === preset.color ? 2 : 0, color: this.primary })
                        }
                        .width('100%')
                        .justifyContent(FlexAlign.Center)
                      }
                      .onClick((): void => {
                        void Theme.setPrimary(preset.color);
                      })
                    }, (preset: ThemePreset): string => preset.color)
                  }
                  .columnsTemplate('1fr 1fr 1fr 1fr 1fr')
                  .rowsGap(10)
                  .width('100%')
                  .height(82)
                  .scrollBar(BarState.Off)
                  .edgeEffect(EdgeEffect.None)
                }
                .width('100%')

                Row() {
                  Column({ space: 2 }) {
                    Text('深色模式')
                      .fontSize(14)
                      .fontColor(this.text)
                    Text('关闭可切换为浅色外观')
                      .fontSize(11)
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
              }
              .width('100%')
              .padding(14)
              .backgroundColor(this.card)
              .borderRadius(14)
            }
            .width('100%')
          }

          ListItem() {
            Column() {
              this.groupTitle('播放')
              Row() {
                Column({ space: 2 }) {
                  Text('后台播放')
                    .fontSize(14)
                    .fontColor(this.text)
                  Text('切到后台或离开应用后继续播放')
                    .fontSize(11)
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
              .padding(14)
              .backgroundColor(this.card)
              .borderRadius(14)
            }
            .width('100%')
          }

          ListItem() {
            Column() {
              this.groupTitle('账号')
              Row({ space: 12 }) {
                Stack() {
                  Circle({ width: 40, height: 40 })
                    .fill(this.soft)
                  Text(this.userName.length > 0 ? this.userName.substring(0, 1) : 'B')
                    .fontSize(18)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.primary)
                }
                .width(40)
                .height(40)

                Column({ space: 2 }) {
                  Text(this.userName.length > 0 ? this.userName : '未登录')
                    .fontSize(14)
                    .fontColor(this.text)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.userName.length > 0 ? '已同步 B 站登录态' : '登录后可以观看更高清晰度')
                    .fontSize(11)
                    .fontColor(this.sub)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                if (this.userName.length > 0) {
                  Button('退出')
                    .fontSize(12)
                    .height(30)
                    .fontColor(this.sub)
                    .backgroundColor(this.cardAlt)
                    .borderRadius(15)
                    .padding({ left: 14, right: 14 })
                    .onClick((): void => {
                      void Session.logout().then((): void => {
                        this.userName = '';
                        void Blacklist.prepare(getContext(this), '', false);
                        this.showToast('已退出登录');
                      });
                    })
                } else {
                  Button('登录')
                    .fontSize(12)
                    .height(30)
                    .fontColor('#FF09100C')
                    .backgroundColor(this.primary)
                    .borderRadius(15)
                    .padding({ left: 14, right: 14 })
                    .onClick((): void => {
                      router.pushUrl({ url: 'pages/LoginPage' });
                    })
                }
              }
              .width('100%')
              .padding(14)
              .backgroundColor(this.card)
              .borderRadius(14)
            }
            .width('100%')
          }

          ListItem() {
            Column() {
              this.groupTitle('存储')
              Row() {
                Column({ space: 2 }) {
                  Text('清理缓存')
                    .fontSize(14)
                    .fontColor(this.text)
                  Text(`当前占用 ${this.cacheSize} · 播放不落盘`)
                    .fontSize(11)
                    .fontColor(this.sub)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                Button('清理')
                  .fontSize(12)
                  .height(30)
                  .fontColor(this.primary)
                  .backgroundColor(this.cardAlt)
                  .borderRadius(15)
                  .padding({ left: 14, right: 14 })
                  .onClick((): void => {
                    this.clearCache();
                  })
              }
              .width('100%')
              .padding(14)
              .backgroundColor(this.card)
              .borderRadius(14)
            }
            .width('100%')
          }

          ListItem() {
            Column() {
              this.groupTitle('关于')
              Row() {
                Column({ space: 3 }) {
                  Text('BiliLite')
                    .fontSize(14)
                    .fontColor(this.text)
                  Text('1.0 · 纯 ArkTS / ArkUI 原生构建')
                    .fontSize(11)
                    .fontColor(this.sub)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                Text('仅保留登录、搜索、播放')
                  .fontSize(11)
                  .fontColor(this.primary)
              }
              .width('100%')
              .padding(14)
              .backgroundColor(this.card)
              .borderRadius(14)
            }
            .width('100%')
            .padding({ bottom: 24 })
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
