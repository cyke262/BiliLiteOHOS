import { router } from '@kit.ArkUI';
import {
  checkLogin,
  warmUpStartup,
  getFollowFeed,
  getFollowings,
  getHistory,
  getFavFolders,
  getFavVideos,
  FeedItem,
  FeedPage,
  FollowUser,
  HistoryItem,
  HistoryPage,
  FavFolder,
  FavFolderPage,
  FavVideo,
  FavVideoPage
} from '../common/BiliApi';
import { Session } from '../common/Session';
import { Theme } from '../common/Theme';
import {
  PersonIcon,
  ClockIcon,
  StarIcon,
  ChevronLeftIcon,
  ChevronRightIcon
} from '../common/AppIcons';
import { formatCount, formatDurationSec, formatHistoryTime } from '../common/Formatters';
import { ArrayDataSource } from '../common/ArrayDataSource';
import { imageThumb } from '../common/ImageUrl';
import { AccessCornerBadge, AccessTag } from './AccessBadge';

@Component
export struct MineTab {
  @StorageProp('thPrimary') primary: string = '#FF1DB954';
  @StorageProp('thSoft') soft: string = '#261DB954';
  @StorageProp('thBg') bg: string = '#FF0B100E';
  @StorageProp('thCard') card: string = '#FF151D19';
  @StorageProp('thCardAlt') cardAlt: string = '#FF1F2A24';
  @StorageProp('thText') text: string = '#FFE9F3ED';
  @StorageProp('thSub') sub: string = '#FF85988D';
  @StorageProp('thDanger') danger: string = '#FFFF6B6B';
  @StorageProp('thBorder') thBorder: string = '#FF26332C';
  @StorageProp('homeTopInset') topInset: number = 0;
  @StorageProp('homeBottomInset') bottomInset: number = 0;
  @StorageProp('sessionVersion') @Watch('onSessionChanged') sessionVersion: number = 0;
  @StorageProp('historyVersion') @Watch('onHistoryVersion') historyVersion: number = 0;

  @State loggedIn: boolean = false;
  @State userName: string = '';
  @State userFace: string = '';
  @State userMid: string = '';
  @State subTab: number = 0;

  @State feedItems: FeedItem[] = [];
  @State feedOffset: string = '';
  @State feedHasMore: boolean = false;
  @State feedLoading: boolean = false;
  @State feedError: string = '';
  @State feedType: string = '';

  @State followList: FollowUser[] = [];
  @State followPage: number = 1;
  @State followHasMore: boolean = false;
  @State followLoading: boolean = false;
  @State followError: string = '';
  @State followLoaded: boolean = false;

  @State historyItems: HistoryItem[] = [];
  @State historyHasMore: boolean = false;
  @State historyLoading: boolean = false;
  @State historyError: string = '';
  @State historyLoaded: boolean = false;

  @State favFolders: FavFolder[] = [];
  @State favFolderPage: number = 1;
  @State favFolderHasMore: boolean = false;
  @State favFolderLoading: boolean = false;
  @State favFolderError: string = '';
  @State favFolderLoaded: boolean = false;
  @State selectedFolder: FavFolder | null = null;
  @State favVideos: FavVideo[] = [];
  @State favVideoPage: number = 1;
  @State favVideoHasMore: boolean = false;
  @State favVideoLoading: boolean = false;
  @State favVideoError: string = '';
  @State favVideoLoaded: boolean = false;

  private feedEpoch: number = 0;
  private followEpoch: number = 0;
  private historyEpoch: number = 0;
  private favFolderEpoch: number = 0;
  private favVideoEpoch: number = 0;
  private historyMax: number = 0;
  private historyViewAt: number = 0;
  private verifying: boolean = false;
  private feedSource: ArrayDataSource<FeedItem> = new ArrayDataSource<FeedItem>();
  private followSource: ArrayDataSource<FollowUser> = new ArrayDataSource<FollowUser>();
  private historySource: ArrayDataSource<HistoryItem> = new ArrayDataSource<HistoryItem>();
  private favFolderSource: ArrayDataSource<FavFolder> = new ArrayDataSource<FavFolder>();
  private favVideoSource: ArrayDataSource<FavVideo> = new ArrayDataSource<FavVideo>();

  private readonly subTabs: string[] = ['动态', '视频', '关注', '历史', '收藏'];

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
    await Session.init(getContext(this));
    this.syncUser();
    void warmUpStartup();
    if (this.loggedIn) {
      void this.verifyLogin();
      this.loadCurrent();
    }
  }

  private syncUser(): void {
    this.loggedIn = Session.isLoggedIn;
    this.userName = Session.user.name;
    this.userFace = Session.user.face;
    this.userMid = Session.user.mid;
  }

  private onSessionChanged(): void {
    const prevMid: string = this.userMid;
    this.syncUser();
    if (!this.loggedIn) {
      this.resetData();
      return;
    }
    if (this.userMid !== prevMid) {
      this.resetData();
      void warmUpStartup();
      this.loadCurrent();
    }
  }

  private onHistoryVersion(): void {
    if (!this.loggedIn || this.subTab !== 3 || this.historyLoading) {
      return;
    }
    setTimeout((): void => {
      if (this.loggedIn && this.subTab === 3) {
        void this.loadHistory(true);
      }
    }, 900);
  }

  private resetData(): void {
    this.feedEpoch++;
    this.followEpoch++;
    this.historyEpoch++;
    this.favFolderEpoch++;
    this.favVideoEpoch++;
    this.feedItems = [];
    this.feedOffset = '';
    this.feedHasMore = false;
    this.feedLoading = false;
    this.feedError = '';
    this.feedType = '';
    this.followList = [];
    this.followPage = 1;
    this.followHasMore = false;
    this.followLoading = false;
    this.followError = '';
    this.followLoaded = false;
    this.historyItems = [];
    this.historyHasMore = false;
    this.historyLoading = false;
    this.historyError = '';
    this.historyLoaded = false;
    this.historyMax = 0;
    this.historyViewAt = 0;
    this.favFolders = [];
    this.favFolderPage = 1;
    this.favFolderHasMore = false;
    this.favFolderLoading = false;
    this.favFolderError = '';
    this.favFolderLoaded = false;
    this.selectedFolder = null;
    this.favVideos = [];
    this.favVideoPage = 1;
    this.favVideoHasMore = false;
    this.favVideoLoading = false;
    this.favVideoError = '';
    this.favVideoLoaded = false;
    this.feedSource.setItems([]);
    this.followSource.setItems([]);
    this.historySource.setItems([]);
    this.favFolderSource.setItems([]);
    this.favVideoSource.setItems([]);
  }

  private async verifyLogin(): Promise<void> {
    if (this.verifying) {
      return;
    }
    this.verifying = true;
    try {
      const ok: boolean = await checkLogin();
      if (!ok) {
        this.syncUser();
      } else if (Session.user.mid !== this.userMid) {
        this.syncUser();
      }
    } catch (e) {
      console.info('BiliLite', `verifyLogin failed: ${JSON.stringify(e)}`);
    } finally {
      this.verifying = false;
    }
  }

  private loadCurrent(): void {
    if (!this.loggedIn) {
      return;
    }
    if (this.subTab === 2) {
      if (!this.followLoaded && !this.followLoading) {
        void this.loadFollowings(true);
      }
    } else if (this.subTab === 3) {
      if (!this.historyLoaded && !this.historyLoading) {
        void this.loadHistory(true);
      }
    } else if (this.subTab === 4) {
      this.loadFavCurrent();
    } else {
      void this.loadFeed(true);
    }
  }

  private loadFavCurrent(): void {
    if (this.selectedFolder !== null) {
      if (!this.favVideoLoaded && !this.favVideoLoading) {
        void this.loadFavVideos(true);
      }
    } else if (!this.favFolderLoaded && !this.favFolderLoading) {
      void this.loadFavFolders(true);
    }
  }

  private onSubTab(index: number): void {
    if (this.subTab === index) {
      return;
    }
    this.subTab = index;
    if (!this.loggedIn) {
      return;
    }
    if (index === 2) {
      if (!this.followLoaded && !this.followLoading) {
        void this.loadFollowings(true);
      }
    } else if (index === 3) {
      void this.loadHistory(true);
    } else if (index === 4) {
      this.loadFavCurrent();
    } else {
      const wantType: string = index === 0 ? 'all' : 'video';
      if (this.feedType !== wantType) {
        void this.loadFeed(true);
      }
    }
  }

  private refreshCurrent(): void {
    if (!this.loggedIn) {
      return;
    }
    if (this.subTab === 2) {
      void this.loadFollowings(true);
    } else if (this.subTab === 3) {
      void this.loadHistory(true);
    } else if (this.subTab === 4) {
      if (this.selectedFolder !== null) {
        void this.loadFavVideos(true);
      } else {
        void this.loadFavFolders(true);
      }
    } else {
      void this.loadFeed(true);
    }
  }

  private async loadFeed(reset: boolean): Promise<void> {
    if (!this.loggedIn) {
      return;
    }
    if (!reset && this.feedLoading) {
      return;
    }
    const epoch: number = ++this.feedEpoch;
    const wantType: string = this.subTab === 0 ? 'all' : 'video';
    this.feedType = wantType;
    this.feedLoading = true;
    this.feedError = '';
    if (reset) {
      this.feedItems = [];
      this.feedSource.setItems([]);
      this.feedOffset = '';
      this.feedHasMore = false;
    }
    try {
      const page: FeedPage = await getFollowFeed(wantType, reset ? '' : this.feedOffset);
      if (epoch !== this.feedEpoch) {
        return;
      }
      this.feedItems = reset ? page.items : this.feedItems.concat(page.items);
      if (reset) {
        this.feedSource.setItems(this.feedItems);
      } else {
        this.feedSource.appendItems(page.items);
      }
      this.feedOffset = page.offset;
      this.feedHasMore = page.hasMore;
    } catch (e) {
      if (epoch !== this.feedEpoch) {
        return;
      }
      const err: Error = e as Error;
      this.feedError = err.message.length > 0 ? err.message : '加载失败';
    } finally {
      if (epoch === this.feedEpoch) {
        this.feedLoading = false;
      }
    }
  }

  private async loadFollowings(reset: boolean): Promise<void> {
    if (!this.loggedIn) {
      return;
    }
    if (!reset && this.followLoading) {
      return;
    }
    const epoch: number = ++this.followEpoch;
    this.followLoading = true;
    this.followError = '';
    if (reset) {
      this.followList = [];
      this.followSource.setItems([]);
      this.followPage = 1;
      this.followHasMore = false;
    }
    const targetPage: number = reset ? 1 : this.followPage + 1;
    try {
      const list: FollowUser[] = await getFollowings(this.userMid, targetPage);
      if (epoch !== this.followEpoch) {
        return;
      }
      this.followList = reset ? list : this.followList.concat(list);
      if (reset) {
        this.followSource.setItems(this.followList);
      } else {
        this.followSource.appendItems(list);
      }
      this.followPage = targetPage;
      this.followHasMore = list.length >= 50;
      this.followLoaded = true;
    } catch (e) {
      if (epoch !== this.followEpoch) {
        return;
      }
      const err: Error = e as Error;
      this.followError = err.message.length > 0 ? err.message : '加载失败';
    } finally {
      if (epoch === this.followEpoch) {
        this.followLoading = false;
      }
    }
  }

  private async loadHistory(reset: boolean): Promise<void> {
    if (!this.loggedIn) {
      return;
    }
    if (!reset && (this.historyLoading || !this.historyHasMore)) {
      return;
    }
    const epoch: number = ++this.historyEpoch;
    this.historyLoading = true;
    this.historyError = '';
    if (reset) {
      // 刷新时保留当前列表直到新数据返回，避免返回首页时页面闪一下空白
      this.historyError = '';
    }
    try {
      const page: HistoryPage = await getHistory(
        reset ? 0 : this.historyMax, reset ? 0 : this.historyViewAt);
      if (epoch !== this.historyEpoch) {
        return;
      }
      this.historyItems = reset ? page.items : this.historyItems.concat(page.items);
      if (reset) {
        this.historySource.setItems(this.historyItems);
      } else {
        this.historySource.appendItems(page.items);
      }
      this.historyMax = page.max;
      this.historyViewAt = page.viewAt;
      this.historyHasMore = page.hasMore;
      this.historyLoaded = true;
    } catch (e) {
      if (epoch !== this.historyEpoch) {
        return;
      }
      const err: Error = e as Error;
      this.historyError = err.message.length > 0 ? err.message : '加载失败';
      this.historyLoaded = true;
    } finally {
      if (epoch === this.historyEpoch) {
        this.historyLoading = false;
      }
    }
  }

  private async loadFavFolders(reset: boolean): Promise<void> {
    if (!this.loggedIn) {
      return;
    }
    if (!reset && (this.favFolderLoading || !this.favFolderHasMore)) {
      return;
    }
    const epoch: number = ++this.favFolderEpoch;
    this.favFolderLoading = true;
    this.favFolderError = '';
    if (reset) {
      this.favFolders = [];
      this.favFolderSource.setItems([]);
      this.favFolderPage = 1;
      this.favFolderHasMore = false;
    }
    const targetPage: number = reset ? 1 : this.favFolderPage + 1;
    try {
      const page: FavFolderPage = await getFavFolders(this.userMid, targetPage);
      if (epoch !== this.favFolderEpoch) {
        return;
      }
      this.favFolders = reset ? page.items : this.favFolders.concat(page.items);
      if (reset) {
        this.favFolderSource.setItems(this.favFolders);
      } else {
        this.favFolderSource.appendItems(page.items);
      }
      this.favFolderPage = page.page;
      this.favFolderHasMore = page.hasMore;
      this.favFolderLoaded = true;
    } catch (e) {
      if (epoch !== this.favFolderEpoch) {
        return;
      }
      const err: Error = e as Error;
      this.favFolderError = err.message.length > 0 ? err.message : '加载失败';
      this.favFolderLoaded = true;
    } finally {
      if (epoch === this.favFolderEpoch) {
        this.favFolderLoading = false;
      }
    }
  }

  private openFavFolder(folder: FavFolder): void {
    this.selectedFolder = folder;
    this.favVideos = [];
    this.favVideoSource.setItems([]);
    this.favVideoPage = 1;
    this.favVideoHasMore = false;
    this.favVideoLoaded = false;
    this.favVideoError = '';
    this.favVideoLoading = false;
    this.favVideoEpoch++;
    void this.loadFavVideos(true);
  }

  private backToFavFolders(): void {
    this.favVideoEpoch++;
    this.selectedFolder = null;
    this.favVideos = [];
    this.favVideoSource.setItems([]);
    this.favVideoPage = 1;
    this.favVideoHasMore = false;
    this.favVideoLoaded = false;
    this.favVideoLoading = false;
    this.favVideoError = '';
    if (!this.favFolderLoaded && !this.favFolderLoading) {
      void this.loadFavFolders(true);
    }
  }

  private async loadFavVideos(reset: boolean): Promise<void> {
    if (!this.loggedIn) {
      return;
    }
    const folder: FavFolder | null = this.selectedFolder;
    if (folder === null) {
      return;
    }
    if (!reset && (this.favVideoLoading || !this.favVideoHasMore)) {
      return;
    }
    const epoch: number = ++this.favVideoEpoch;
    this.favVideoLoading = true;
    this.favVideoError = '';
    if (reset) {
      this.favVideos = [];
      this.favVideoSource.setItems([]);
      this.favVideoPage = 1;
      this.favVideoHasMore = false;
    }
    const targetPage: number = reset ? 1 : this.favVideoPage + 1;
    try {
      const page: FavVideoPage = await getFavVideos(folder.id, targetPage);
      if (epoch !== this.favVideoEpoch) {
        return;
      }
      const current: FavFolder | null = this.selectedFolder;
      if (current === null || current.id !== folder.id) {
        return;
      }
      this.favVideos = reset ? page.items : this.favVideos.concat(page.items);
      if (reset) {
        this.favVideoSource.setItems(this.favVideos);
      } else {
        this.favVideoSource.appendItems(page.items);
      }
      this.favVideoPage = page.page;
      this.favVideoHasMore = page.hasMore;
      this.favVideoLoaded = true;
    } catch (e) {
      if (epoch !== this.favVideoEpoch) {
        return;
      }
      const err: Error = e as Error;
      this.favVideoError = err.message.length > 0 ? err.message : '加载失败';
      this.favVideoLoaded = true;
    } finally {
      if (epoch === this.favVideoEpoch) {
        this.favVideoLoading = false;
      }
    }
  }

  private logout(): void {
    void Session.logout().then((): void => {
      this.syncUser();
      this.resetData();
    });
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
  headerView() {
    Column({ space: 2 }) {
      Text('我的')
        .fontSize(28)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.text)
      Text('动态 · 视频 · 历史 · 收藏')
        .fontSize(12)
        .fontColor(this.sub)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 18, right: 16, top: 14 + this.topInset, bottom: 10 })
  }

  @Builder
  userCard() {
    Row({ space: 13 }) {
      if (this.loggedIn && this.userFace.length > 0) {
        Image(imageThumb(this.userFace, 192, 192))
          .width(56)
          .height(56)
          .borderRadius(28)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.cardAlt)
          .border({ width: 1, color: this.thBorder })
      } else {
        Stack() {
          Circle({ width: 56, height: 56 })
            .fill(this.soft)
          PersonIcon({ tint: this.primary, iconSize: 27, filled: true })
        }
        .width(56)
        .height(56)
      }

      Column({ space: 3 }) {
        Text(this.loggedIn ? this.userName : '未登录')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.loggedIn ? `UID ${this.userMid}` : '登录后查看关注的动态和视频')
          .fontSize(12)
          .fontColor(this.sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.loggedIn) {
        Button('退出', { type: ButtonType.Capsule })
          .fontSize(13)
          .height(34)
          .fontColor(this.sub)
          .backgroundColor(this.cardAlt)
          .padding({ left: 15, right: 15 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick((): void => {
            this.logout();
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
    .padding(16)
    .backgroundColor(this.card)
    .borderRadius(22)
    .border({ width: 1, color: this.thBorder })
  }

  @Builder
  subTabBar() {
    Row({ space: 8 }) {
      Row() {
        ForEach(this.subTabs, (name: string, index: number): void => {
          Text(name)
            .fontSize(13)
            .fontWeight(this.subTab === index ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.subTab === index ? '#FF09100C' : this.sub)
            .backgroundColor(this.subTab === index ? this.primary : Color.Transparent)
            .height(32)
            .padding({ left: 12, right: 12 })
            .borderRadius(16)
            .onClick((): void => {
              this.onSubTab(index);
            })
        }, (name: string): string => name)
      }
      .padding(4)
      .backgroundColor(this.card)
      .borderRadius(20)
      .border({ width: 1, color: this.thBorder })

      Blank()

      Stack() {
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(17)
          .fontColor([this.primary])
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .backgroundColor(this.card)
      .border({ width: 1, color: this.thBorder })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick((): void => {
        this.refreshCurrent();
      })
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  loadingView() {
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
  }

  @Builder
  errorView(message: string) {
    Column({ space: 12 }) {
      Text(message)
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
          this.refreshCurrent();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  emptyView(title: string, hint: string, kind: number) {
    Column({ space: 10 }) {
      Stack() {
        Circle({ width: 72, height: 72 })
          .fill(this.soft)
        if (kind === 1) {
          ClockIcon({ tint: this.primary, iconSize: 34 })
        } else if (kind === 2) {
          StarIcon({ tint: this.primary, iconSize: 34 })
        } else {
          PersonIcon({ tint: this.primary, iconSize: 34 })
        }
      }
      .width(72)
      .height(72)
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.text)
      Text(hint)
        .fontSize(12)
        .fontColor(this.sub)
        .textAlign(TextAlign.Center)
        .padding({ left: 32, right: 32 })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ bottom: 50 })
  }

  @Builder
  feedCard(item: FeedItem) {
    Column({ space: 9 }) {
      Row({ space: 8 }) {
        if (item.authorFace.length > 0) {
          Image(imageThumb(item.authorFace, 120, 120))
            .width(38)
            .height(38)
            .borderRadius(19)
            .objectFit(ImageFit.Cover)
            .backgroundColor(this.cardAlt)
        } else {
          Stack() {
            Circle({ width: 38, height: 38 })
              .fill(this.soft)
            Text(item.authorName.length > 0 ? item.authorName.substring(0, 1) : '?')
              .fontSize(15)
              .fontColor(this.primary)
          }
          .width(38)
          .height(38)
        }
        Column({ space: 1 }) {
          Text(item.authorName)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(item.pubTime)
            .fontSize(11)
            .fontColor(this.sub)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      if (item.text.length > 0) {
        Text(item.text)
          .fontSize(14)
          .lineHeight(21)
          .fontColor(this.text)
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (item.bvid.length > 0) {
        Row({ space: 10 }) {
          Stack() {
            Image(imageThumb(item.cover, 400, 256))
              .width(132)
              .height(84)
              .borderRadius(12)
              .objectFit(ImageFit.Cover)
              .backgroundColor(this.cardAlt)
            if (item.access !== 0) {
              AccessCornerBadge({ access: item.access })
                .position({ left: 0, top: 0 })
            }
            if (item.duration.length > 0) {
              Text(item.duration)
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFFFF')
                .backgroundColor('#99000000')
                .borderRadius(6)
                .padding({ left: 6, right: 6, top: 3, bottom: 3 })
                .position({ right: 6, bottom: 6 })
            }
          }
          .width(132)
          .height(84)

          Column({ space: 6 }) {
            Text(item.title)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.text)
              .lineHeight(19)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            if (item.access !== 0) {
              AccessTag({ access: item.access })
            }
            if (item.play.length > 0) {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(10)
                  .fontColor([this.primary])
                Text(`${item.play} 播放`)
                  .fontSize(12)
                  .fontColor(this.primary)
              }
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .padding(9)
        .backgroundColor(this.cardAlt)
        .borderRadius(14)
        .onClick((): void => {
          router.pushUrl({
            url: 'pages/VideoPage',
            params: {
          bvid: item.bvid,
          cover: item.cover,
          title: item.title,
          access: String(item.access)
        }
          });
        })
      }

      if (item.images.length > 0) {
        Row({ space: 6 }) {
          ForEach(item.images, (url: string, index: number): void => {
            Image(imageThumb(url, 360, 360))
              .layoutWeight(1)
              .aspectRatio(1)
              .borderRadius(12)
              .objectFit(ImageFit.Cover)
              .backgroundColor(this.cardAlt)
          }, (url: string, index: number): string => `${index}_${url}`)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.card)
    .borderRadius(22)
    .border({ width: 1, color: this.thBorder })
    .margin({ top: 5, bottom: 5 })
  }

  @Builder
  followRow(user: FollowUser) {
    Row({ space: 12 }) {
      if (user.face.length > 0) {
        Image(imageThumb(user.face, 144, 144))
          .width(44)
          .height(44)
          .borderRadius(22)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.cardAlt)
      } else {
        Stack() {
          Circle({ width: 44, height: 44 })
            .fill(this.cardAlt)
          Text(user.uname.length > 0 ? user.uname.substring(0, 1) : '?')
            .fontSize(16)
            .fontColor(this.primary)
        }
        .width(44)
        .height(44)
      }
      Column({ space: 3 }) {
        Text(user.uname)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(user.sign.length > 0 ? user.sign : '这个人很懒，什么都没写')
          .fontSize(11)
          .fontColor(this.sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('投稿 ›')
        .fontSize(12)
        .fontColor(this.primary)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.card)
    .borderRadius(22)
    .border({ width: 1, color: this.thBorder })
    .margin({ top: 5, bottom: 5 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick((): void => {
      router.pushUrl({ url: 'pages/UpPage', params: { mid: user.mid, name: user.uname } });
    })
  }

  @Builder
  feedList() {
    if (this.feedItems.length === 0) {
      if (this.feedLoading) {
        this.loadingView()
      } else if (this.feedError.length > 0) {
        this.errorView(this.feedError)
      } else {
        this.emptyView('还没有新的动态', '关注一些 UP 主就能在这里看到他们的动态和视频', 0)
      }
    } else {
      List() {
        if (this.feedError.length > 0) {
          ListItem() {
            Text(this.feedError)
              .fontSize(12)
              .fontColor(this.danger)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 6, bottom: 6 })
          }
        }
        LazyForEach(this.feedSource, (item: FeedItem): void => {
          ListItem() {
            this.feedCard(item)
          }
        }, (item: FeedItem): string => item.id)
        ListItem() {
          if (this.feedLoading) {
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
            .padding({ top: 12, bottom: 18 })
          } else if (this.feedHasMore) {
            Button('加载更多')
              .width('100%')
              .height(40)
              .fontSize(13)
              .fontColor(this.primary)
              .backgroundColor(this.card)
              .borderRadius(12)
              .margin({ top: 6, bottom: 18 })
              .onClick((): void => {
                void this.loadFeed(false);
              })
          } else {
            Text('没有更多了')
              .fontSize(11)
              .fontColor(this.sub)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 10, bottom: 20 })
          }
        }
        // 用列表尾部占位项代替容器 padding：padding 会把内容裁剪在悬浮底栏上方，形成底部空带
        ListItem() {
          Row()
            .width('100%')
            .height(104 + this.bottomInset)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16 })
    }
  }

  @Builder
  followListView() {
    if (this.followList.length === 0) {
      if (this.followLoading) {
        this.loadingView()
      } else if (this.followError.length > 0) {
        this.errorView(this.followError)
      } else {
        this.emptyView('还没有关注任何人', '在 B 站 App 里关注 UP 主后会显示在这里', 0)
      }
    } else {
      List() {
        if (this.followError.length > 0) {
          ListItem() {
            Text(this.followError)
              .fontSize(12)
              .fontColor(this.danger)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 6, bottom: 6 })
          }
        }
        LazyForEach(this.followSource, (user: FollowUser): void => {
          ListItem() {
            this.followRow(user)
          }
        }, (user: FollowUser): string => user.mid)
        ListItem() {
          if (this.followLoading) {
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
            .padding({ top: 12, bottom: 18 })
          } else if (this.followHasMore) {
            Button('加载更多')
              .width('100%')
              .height(40)
              .fontSize(13)
              .fontColor(this.primary)
              .backgroundColor(this.card)
              .borderRadius(12)
              .margin({ top: 6, bottom: 18 })
              .onClick((): void => {
                void this.loadFollowings(false);
              })
          } else {
            Text(`共关注 ${this.followList.length} 位 UP 主`)
              .fontSize(11)
              .fontColor(this.sub)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 10, bottom: 20 })
          }
        }
        ListItem() {
          Row()
            .width('100%')
            .height(104 + this.bottomInset)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16 })
    }
  }

  private historyProgressLabel(item: HistoryItem): string {
    if (item.progress < 0) {
      return '已看完';
    }
    if (item.duration > 0 && item.progress >= item.duration - 1) {
      return '已看完';
    }
    if (item.progress > 0) {
      return `看到 ${formatDurationSec(item.progress)}`;
    }
    return '';
  }

  private historyPercent(item: HistoryItem): string {
    if (item.duration <= 0) {
      return '0%';
    }
    if (item.progress < 0) {
      return '100%';
    }
    const p: number = Math.min(100, Math.max(0, item.progress / item.duration * 100));
    return `${p}%`;
  }

  @Builder
  historyCard(item: HistoryItem) {
    Row({ space: 12 }) {
      Stack() {
        Image(imageThumb(item.cover, 400, 256))
          .width(132)
          .height(84)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.cardAlt)
        if (item.access !== 0) {
          AccessCornerBadge({ access: item.access })
            .position({ left: 0, top: 0 })
        }
        if (item.duration > 0) {
          Text(formatDurationSec(item.duration))
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFFFF')
            .backgroundColor('#99000000')
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .position({ right: 6, bottom: 6 })
        }
        if (this.historyPercent(item) !== '0%') {
          Row()
            .width(this.historyPercent(item))
            .height(3)
            .backgroundColor(this.primary)
            .position({ left: 0, bottom: 0 })
        }
      }
      .width(132)
      .height(84)
      .borderRadius(14)
      .clip(true)
      .backgroundColor(this.cardAlt)

      Column({ space: 5 }) {
        Text(item.title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.text)
          .lineHeight(19)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: 6 }) {
          if (item.access !== 0) {
            AccessTag({ access: item.access })
          }
          Text(item.authorName.length > 0 ? item.authorName : 'B 站视频')
            .fontSize(12)
            .fontColor(this.sub)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        Row({ space: 6 }) {
          Text(formatHistoryTime(item.viewAt))
            .fontSize(10)
            .fontColor(this.sub)
          Blank()
          if (this.historyProgressLabel(item).length > 0) {
            Text(this.historyProgressLabel(item))
              .fontSize(10)
              .fontColor(this.primary)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.card)
    .borderRadius(20)
    .border({ width: 1, color: this.thBorder })
    .margin({ top: 5, bottom: 5 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick((): void => {
      router.pushUrl({
        url: 'pages/VideoPage',
        params: {
          bvid: item.bvid,
          cid: String(item.cid),
          page: String(item.page),
          cover: item.cover,
          title: item.title,
          access: String(item.access)
        }
      });
    })
  }

  @Builder
  historyListView() {
    if (this.historyItems.length === 0) {
      if (this.historyLoading) {
        this.loadingView()
      } else if (this.historyError.length > 0) {
        this.errorView(this.historyError)
      } else {
        this.emptyView('还没有观看记录', '在 B 站看过视频后会显示在这里', 1)
      }
    } else {
      List() {
        LazyForEach(this.historySource, (item: HistoryItem): void => {
          ListItem() {
            this.historyCard(item)
          }
        }, (item: HistoryItem): string => `${item.bvid}_${item.viewAt}_${item.cid}`)
        ListItem() {
          if (this.historyLoading) {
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
            .padding({ top: 12, bottom: 18 })
          } else if (this.historyError.length > 0) {
            Row({ space: 10 }) {
              Text(this.historyError)
                .fontSize(12)
                .fontColor(this.danger)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Button('重试')
                .fontSize(12)
                .height(30)
                .fontColor(this.primary)
                .backgroundColor(this.card)
                .borderRadius(15)
                .padding({ left: 14, right: 14 })
                .onClick((): void => {
                  void this.loadHistory(false);
                })
            }
            .width('100%')
            .padding({ top: 6, bottom: 18 })
          } else if (this.historyHasMore) {
            Button('加载更多')
              .width('100%')
              .height(40)
              .fontSize(13)
              .fontColor(this.primary)
              .backgroundColor(this.card)
              .borderRadius(12)
              .margin({ top: 6, bottom: 18 })
              .onClick((): void => {
                void this.loadHistory(false);
              })
          } else {
            Text('没有更多了')
              .fontSize(11)
              .fontColor(this.sub)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 10, bottom: 20 })
          }
        }
        ListItem() {
          Row()
            .width('100%')
            .height(104 + this.bottomInset)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16 })
    }
  }

  @Builder
  favFolderCard(folder: FavFolder) {
    Row({ space: 12 }) {
      if (folder.cover.length > 0) {
        Image(imageThumb(folder.cover, 360, 224))
          .width(112)
          .height(70)
          .borderRadius(14)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.cardAlt)
      } else {
        Stack() {
          StarIcon({ tint: this.primary, iconSize: 26 })
        }
        .width(112)
        .height(70)
        .borderRadius(14)
        .backgroundColor(this.cardAlt)
      }

      Column({ space: 4 }) {
        Text(folder.title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (folder.intro.length > 0) {
          Text(folder.intro)
            .fontSize(11)
            .fontColor(this.sub)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        Text(`${folder.mediaCount} 个视频`)
          .fontSize(11)
          .fontColor(this.primary)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      ChevronRightIcon({ tint: this.sub, iconSize: 18 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.card)
    .borderRadius(20)
    .border({ width: 1, color: this.thBorder })
    .margin({ top: 5, bottom: 5 })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick((): void => {
      this.openFavFolder(folder);
    })
  }

  @Builder
  favFolderListView() {
    if (this.favFolders.length === 0) {
      if (this.favFolderLoading) {
        this.loadingView()
      } else if (this.favFolderError.length > 0) {
        this.errorView(this.favFolderError)
      } else {
        this.emptyView('还没有收藏夹', '在 B 站创建或收藏视频后会显示在这里', 2)
      }
    } else {
      List() {
        LazyForEach(this.favFolderSource, (folder: FavFolder): void => {
          ListItem() {
            this.favFolderCard(folder)
          }
        }, (folder: FavFolder): string => `${folder.id}_${folder.mediaCount}`)
        ListItem() {
          if (this.favFolderLoading) {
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
            .padding({ top: 12, bottom: 18 })
          } else if (this.favFolderError.length > 0) {
            Row({ space: 10 }) {
              Text(this.favFolderError)
                .fontSize(12)
                .fontColor(this.danger)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Button('重试')
                .fontSize(12)
                .height(30)
                .fontColor(this.primary)
                .backgroundColor(this.card)
                .borderRadius(15)
                .padding({ left: 14, right: 14 })
                .onClick((): void => {
                  void this.loadFavFolders(false);
                })
            }
            .width('100%')
            .padding({ top: 6, bottom: 18 })
          } else if (this.favFolderHasMore) {
            Button('加载更多')
              .width('100%')
              .height(40)
              .fontSize(13)
              .fontColor(this.primary)
              .backgroundColor(this.card)
              .borderRadius(12)
              .margin({ top: 6, bottom: 18 })
              .onClick((): void => {
                void this.loadFavFolders(false);
              })
          } else {
            Text('没有更多了')
              .fontSize(11)
              .fontColor(this.sub)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 10, bottom: 20 })
          }
        }
        ListItem() {
          Row()
            .width('100%')
            .height(104 + this.bottomInset)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16 })
    }
  }

  @Builder
  favVideoCard(item: FavVideo) {
    Row({ space: 12 }) {
      Stack() {
        Image(imageThumb(item.cover, 400, 256))
          .width(132)
          .height(84)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.cardAlt)
        if (item.access !== 0) {
          AccessCornerBadge({ access: item.access })
            .position({ left: 0, top: 0 })
        }
        if (item.duration.length > 0) {
          Text(item.duration)
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFFFF')
            .backgroundColor('#99000000')
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 3, bottom: 3 })
            .position({ right: 6, bottom: 6 })
        }
      }
      .width(132)
      .height(84)
      .borderRadius(14)
      .clip(true)
      .backgroundColor(this.cardAlt)

      Column({ space: 6 }) {
        Text(item.title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.text)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(item.author)
          .fontSize(11)
          .fontColor(this.sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: 6 }) {
          Text(`${formatCount(item.play)} 播放`)
            .fontSize(11)
            .fontColor(this.primary)
          if (item.access !== 0) {
            AccessTag({ access: item.access })
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.card)
    .borderRadius(20)
    .border({ width: 1, color: this.thBorder })
    .margin({ top: 5, bottom: 5 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick((): void => {
      router.pushUrl({
        url: 'pages/VideoPage',
        params: {
          bvid: item.bvid,
          cover: item.cover,
          title: item.title,
          access: String(item.access)
        }
      });
    })
  }

  @Builder
  favDetailView() {
    Column() {
      Row({ space: 10 }) {
        Stack() {
          ChevronLeftIcon({ tint: this.primary, iconSize: 20 })
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.soft)
        .onClick((): void => {
          this.backToFavFolders();
        })

        Column({ space: 2 }) {
          Text(this.selectedFolder?.title ?? '收藏夹')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(`共 ${this.selectedFolder?.mediaCount ?? 0} 个视频`)
            .fontSize(11)
            .fontColor(this.sub)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 2, bottom: 8 })
      .alignItems(VerticalAlign.Center)

      if (this.favVideos.length === 0) {
        if (this.favVideoLoading) {
          this.loadingView()
        } else if (this.favVideoError.length > 0) {
          this.errorView(this.favVideoError)
        } else {
          this.emptyView('这个收藏夹还是空的', '在 B 站收藏视频后会显示在这里', 2)
        }
      } else {
        List() {
          LazyForEach(this.favVideoSource, (item: FavVideo): void => {
            ListItem() {
              this.favVideoCard(item)
            }
          }, (item: FavVideo): string => `${item.bvid}_${item.title}`)
          ListItem() {
            if (this.favVideoLoading) {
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
              .padding({ top: 12, bottom: 18 })
            } else if (this.favVideoError.length > 0) {
              Row({ space: 10 }) {
                Text(this.favVideoError)
                  .fontSize(12)
                  .fontColor(this.danger)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Button('重试')
                  .fontSize(12)
                  .height(30)
                  .fontColor(this.primary)
                  .backgroundColor(this.card)
                  .borderRadius(15)
                  .padding({ left: 14, right: 14 })
                  .onClick((): void => {
                    void this.loadFavVideos(false);
                  })
              }
              .width('100%')
              .padding({ top: 6, bottom: 18 })
            } else if (this.favVideoHasMore) {
              Button('加载更多')
                .width('100%')
                .height(40)
                .fontSize(13)
                .fontColor(this.primary)
                .backgroundColor(this.card)
                .borderRadius(12)
                .margin({ top: 6, bottom: 18 })
                .onClick((): void => {
                  void this.loadFavVideos(false);
                })
            } else {
              Text(`共 ${this.favVideos.length} 个视频`)
                .fontSize(11)
                .fontColor(this.sub)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 10, bottom: 20 })
            }
          }
          ListItem() {
            Row()
              .width('100%')
              .height(104 + this.bottomInset)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16 })
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  guestView() {
    Column({ space: 14 }) {
      Stack() {
        Circle({ width: 84, height: 84 })
          .fill(this.soft)
        PersonIcon({ tint: this.primary, iconSize: 40 })
      }
      .width(84)
      .height(84)
      Text('登录后查看关注与收藏')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.text)
      Text('可以查看关注的 UP 主动态、观看历史和收藏夹')
        .fontSize(12)
        .fontColor(this.sub)
        .textAlign(TextAlign.Center)
        .padding({ left: 40, right: 40 })
      Button('去登录', { type: ButtonType.Capsule })
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FF09100C')
        .backgroundColor(this.primary)
        .height(44)
        .padding({ left: 32, right: 32 })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick((): void => {
          router.pushUrl({ url: 'pages/LoginPage' });
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ bottom: 60 })
  }

  build() {
    Column() {
      this.headerView()
      Row() {
        this.userCard()
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 10 })
      if (!this.loggedIn) {
        this.guestView()
      } else {
        this.subTabBar()
        if (this.subTab === 2) {
          this.followListView()
        } else if (this.subTab === 3) {
          this.historyListView()
        } else if (this.subTab === 4) {
          if (this.selectedFolder !== null) {
            this.favDetailView()
          } else {
            this.favFolderListView()
          }
        } else {
          this.feedList()
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.bg)
  }
}
