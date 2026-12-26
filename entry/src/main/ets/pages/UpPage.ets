import { router, window } from '@kit.ArkUI';
import { getUpVideos, modifyRelation, getFollowed, setFollow, VideoItem } from '../common/BiliApi';
import { Theme, withAlpha } from '../common/Theme';
import { ChevronLeftIcon } from '../common/AppIcons';
import { Session } from '../common/Session';
import { Blacklist } from '../common/Blacklist';
import { formatPublishDate } from '../common/Formatters';

@Entry
@Component
struct UpPage {
  @StorageProp('thPrimary') primary: string = '#FF1DB954';
  @StorageProp('thSoft') soft: string = '#261DB954';
  @StorageProp('thBg') bg: string = '#FF0B100E';
  @StorageProp('thCard') card: string = '#FF151D19';
  @StorageProp('thCardAlt') cardAlt: string = '#FF1F2A24';
  @StorageProp('thText') text: string = '#FFE9F3ED';
  @StorageProp('thSub') sub: string = '#FF85988D';
  @StorageProp('thDanger') danger: string = '#FFFF6B6B';

  @State mid: string = '';
  @State name: string = '';
  @State videos: VideoItem[] = [];
  @State page: number = 1;
  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State hasMore: boolean = false;
  @State blocked: boolean = false;
  @State blockBusy: boolean = false;
  @State followed: boolean = false;
  @State followBusy: boolean = false;
  @State toastMsg: string = '';
  @State topInset: number = 0;
  @State bottomInset: number = 0;
  private toastTimer: number = 0;
  private win: window.Window | null = null;

  // 进入本页时改为沉浸式铺满整屏，让列表和底色延伸到屏幕最底部，
  // 不额外留出小白条安全区形成的一条空带
  private async enterEdgeToEdge(): Promise<void> {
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
      // 状态栏/导航条背景透明，底部露出的是本页自己的底色
      const contentColor: string = Theme.dark ? '#FFE9F3ED' : '#FF14201A';
      await w.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        statusBarContentColor: contentColor,
        navigationBarColor: '#00000000',
        navigationBarContentColor: contentColor
      });
    } catch (e) {
      console.info('BiliLite', `up page edge-to-edge failed: ${JSON.stringify(e)}`);
    }
  }

  private async leaveEdgeToEdge(): Promise<void> {
    if (this.win === null) {
      return;
    }
    try {
      await this.win.setWindowLayoutFullScreen(false);
    } catch (e) {
      console.info('BiliLite', `up page restore layout failed: ${JSON.stringify(e)}`);
    }
    await Theme.applySystemBar();
  }

  onPageShow(): void {
    void this.enterEdgeToEdge();
  }

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
    await Session.init(getContext(this));
    const params: Record<string, string> = router.getParams() as Record<string, string>;
    this.mid = params?.mid ?? '';
    this.name = params?.name ?? 'UP 主';
    if (this.mid.length === 0) {
      this.errorMsg = '缺少 UP 主 ID';
      return;
    }
    // 只读本地黑名单缓存，立即显示拉黑状态；后台同步不阻塞页面
    await Blacklist.prepare(getContext(this), Session.user.mid, Session.isLoggedIn);
    this.blocked = Blacklist.contains(this.mid);
    void this.loadFollowState();
    await this.load(true);
  }

  private async loadFollowState(): Promise<void> {
    if (!Session.isLoggedIn || this.mid.length === 0) {
      this.followed = false;
      return;
    }
    const state: boolean = await getFollowed(this.mid);
    this.followed = state;
  }

  private async toggleFollow(): Promise<void> {
    if (this.followBusy || this.mid.length === 0) {
      return;
    }
    if (!Session.isLoggedIn) {
      this.showToast('请先登录后再关注');
      return;
    }
    const target: boolean = !this.followed;
    this.followBusy = true;
    try {
      await setFollow(this.mid, target);
      this.followed = target;
      this.showToast(target ? '已关注' : '已取消关注');
    } catch (e) {
      const err: Error = e as Error;
      const msg: string = err.message ?? '';
      this.showToast(`${target ? '关注' : '取消关注'}失败：${msg.length > 0 ? msg : '请稍后重试'}`);
    } finally {
      this.followBusy = false;
    }
  }

  aboutToDisappear(): void {
    void this.leaveEdgeToEdge();
    if (this.toastTimer > 0) {
      clearTimeout(this.toastTimer);
      this.toastTimer = 0;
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
    }, 2200);
  }

  private async toggleBlock(): Promise<void> {
    if (this.blockBusy) {
      return;
    }
    if (!Session.isLoggedIn) {
      this.showToast('请先登录后再拉黑');
      return;
    }
    const targetBlocked: boolean = !this.blocked;
    this.blockBusy = true;
    try {
      await modifyRelation(this.mid, targetBlocked ? 5 : 6);
      if (targetBlocked) {
        await Blacklist.add(this.mid);
      } else {
        await Blacklist.remove(this.mid);
      }
      this.blocked = targetBlocked;
      this.showToast(targetBlocked ? '已拉黑，搜索中不再显示 ta' : '已取消拉黑');
    } catch (e) {
      const err: Error = e as Error;
      const msg: string = err.message ?? '';
      this.showToast(`${targetBlocked ? '拉黑' : '取消拉黑'}失败：${msg.length > 0 ? msg : '请稍后重试'}`);
    } finally {
      this.blockBusy = false;
    }
  }

  private async load(reset: boolean): Promise<void> {
    if (this.loading) {
      return;
    }
    if (!reset && !this.hasMore) {
      return;
    }
    this.loading = true;
    this.errorMsg = '';
    const targetPage: number = reset ? 1 : this.page + 1;
    try {
      const items: VideoItem[] = await getUpVideos(this.mid, targetPage);
      this.videos = reset ? items : this.videos.concat(items);
      this.page = targetPage;
      this.hasMore = items.length >= 30;
    } catch (e) {
      const err: Error = e as Error;
      this.errorMsg = err.message.length > 0 ? err.message : '加载失败';
    } finally {
      this.loading = false;
    }
  }

  private formatPlay(play: number): string {
    if (play >= 100000000) {
      return `${(play / 100000000).toFixed(1)}亿`;
    }
    if (play >= 10000) {
      return `${(play / 10000).toFixed(1)}万`;
    }
    return String(play);
  }

  @Builder
  videoCard(item: VideoItem) {
    Row({ space: 12 }) {
      Stack() {
        Image(item.pic)
          .width(128)
          .height(80)
          .borderRadius(8)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.cardAlt)
        Text(item.duration)
          .fontSize(10)
          .fontColor('#FFFFFFFF')
          .backgroundColor('#B3000000')
          .borderRadius(4)
          .padding({ left: 5, right: 5, top: 2, bottom: 2 })
          .position({ right: 5, bottom: 5 })
      }
      .width(128)
      .height(80)

      Column({ space: 7 }) {
        Text(item.title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.text)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(item.pubdate > 0 ? `${formatPublishDate(item.pubdate)} · ${this.name}` : this.name)
          .fontSize(11)
          .fontColor(this.sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: 5 }) {
          Circle({ width: 4, height: 4 })
            .fill(this.primary)
          Text(`${this.formatPlay(item.play)} 播放`)
            .fontSize(11)
            .fontColor(this.primary)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(10)
    .backgroundColor(this.card)
    .borderRadius(14)
    .margin({ top: 5, bottom: 5 })
    .onClick((): void => {
      router.pushUrl({ url: 'pages/VideoPage', params: { bvid: item.bvid } });
    })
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
        .margin({ bottom: 88 + this.bottomInset })
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
      Row({ space: 8 }) {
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

        Column({ space: 2 }) {
          Text(this.name)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('投稿视频')
            .fontSize(11)
            .fontColor(this.sub)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button(this.followBusy ? '处理中' : (this.followed ? '已关注' : '关注'))
          .height(34)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.followed ? this.sub : '#FF09100C')
          .backgroundColor(this.followed ? this.cardAlt : this.primary)
          .borderRadius(17)
          .padding({ left: 12, right: 12 })
          .enabled(!this.followBusy)
          .opacity(this.followBusy ? 0.6 : 1)
          .onClick((): void => {
            void this.toggleFollow();
          })

        Button(this.blockBusy ? '处理中' : (this.blocked ? '已拉黑' : '拉黑'))
          .height(34)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.blocked ? this.sub : this.danger)
          .backgroundColor(this.blocked ? this.cardAlt : withAlpha(this.danger, '26'))
          .borderRadius(17)
          .padding({ left: 12, right: 12 })
          .enabled(!this.blockBusy)
          .opacity(this.blockBusy ? 0.6 : 1)
          .onClick((): void => {
            void this.toggleBlock();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12 + this.topInset, bottom: 10 })

      if (this.videos.length === 0) {
        if (this.loading) {
          Column({ space: 10 }) {
            LoadingProgress()
              .width(32)
              .height(32)
              .color(this.primary)
            Text('加载中...')
              .fontSize(12)
              .fontColor(this.sub)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.errorMsg.length > 0) {
          Column({ space: 12 }) {
            Text(this.errorMsg)
              .fontSize(13)
              .fontColor(this.danger)
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
            Button('重试')
              .fontSize(13)
              .fontColor('#FF09100C')
              .backgroundColor(this.primary)
              .borderRadius(16)
              .height(34)
              .padding({ left: 20, right: 20 })
              .onClick((): void => {
                void this.load(true);
              })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Text('这位 UP 主还没有投稿视频')
            .fontSize(13)
            .fontColor(this.sub)
            .width('100%')
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
        }
      } else {
        List() {
          if (this.errorMsg.length > 0) {
            ListItem() {
              Text(this.errorMsg)
                .fontSize(12)
                .fontColor(this.danger)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 6, bottom: 6 })
            }
          }
          ForEach(this.videos, (item: VideoItem): void => {
            ListItem() {
              this.videoCard(item)
            }
          }, (item: VideoItem): string => item.bvid)

          ListItem() {
            if (this.loading) {
              Row({ space: 8 }) {
                LoadingProgress()
                  .width(18)
                  .height(18)
                  .color(this.primary)
                Text('加载中...')
                  .fontSize(12)
                  .fontColor(this.sub)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 12, bottom: 18 + this.bottomInset })
            } else if (this.hasMore) {
              Button('加载更多')
                .width('100%')
                .height(40)
                .fontSize(13)
                .fontColor(this.primary)
                .backgroundColor(this.card)
                .borderRadius(12)
                .margin({ top: 6, bottom: 18 + this.bottomInset })
                .onClick((): void => {
                  void this.load(false);
                })
            } else {
              Text('没有更多了')
                .fontSize(11)
                .fontColor(this.sub)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 10, bottom: 20 + this.bottomInset })
            }
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16 })
      }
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
