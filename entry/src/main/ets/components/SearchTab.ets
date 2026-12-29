import { router } from '@kit.ArkUI';
import { checkLogin, warmUpStartup, searchVideos, searchUsers, VideoItem, UpUser } from '../common/BiliApi';
import { Session } from '../common/Session';
import { Theme } from '../common/Theme';
import { Blacklist } from '../common/Blacklist';
import { formatCount, formatPublishDate } from '../common/Formatters';
import { ChevronRightIcon } from '../common/AppIcons';
import { glassSurface } from '../common/Material';
import { ArrayDataSource } from '../common/ArrayDataSource';
import { imageThumb } from '../common/ImageUrl';
import { AccessCornerBadge, AccessTag } from './AccessBadge';

@Component
export struct SearchTab {
  @StorageProp('thPrimary') primary: string = '#FF1DB954';
  @StorageProp('thSoft') soft: string = '#261DB954';
  @StorageProp('thBg') bg: string = '#FF0B100E';
  @StorageProp('thCard') card: string = '#FF151D19';
  @StorageProp('thCardAlt') cardAlt: string = '#FF1F2A24';
  @StorageProp('thInput') inputBg: string = '#FF101713';
  @StorageProp('thText') text: string = '#FFE9F3ED';
  @StorageProp('thSub') sub: string = '#FF85988D';
  @StorageProp('thBorder') thBorder: string = '#FF26332C';
  @StorageProp('thDanger') danger: string = '#FFFF6B6B';
  @StorageProp('thDark') dark: boolean = true;
  @StorageProp('homeTopInset') topInset: number = 0;
  @StorageProp('homeBottomInset') bottomInset: number = 0;

  @State keyword: string = '';
  @State tab: number = 0;
  @State results: VideoItem[] = [];
  @State users: UpUser[] = [];
  @State history: string[] = [];
  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State page: number = 1;
  @State searched: boolean = false;
  @State userName: string = '';
  @StorageProp('blacklistVersion') @Watch('onBlacklistChanged') blacklistVersion: number = 0;
  private readonly searchTabs: string[] = ['视频', 'UP主'];
  private searchEpoch: number = 0;
  private rawResults: VideoItem[] = [];
  private rawUsers: UpUser[] = [];
  private resultSource: ArrayDataSource<VideoItem> = new ArrayDataSource<VideoItem>();
  private userSource: ArrayDataSource<UpUser> = new ArrayDataSource<UpUser>();

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
    await Session.init(getContext(this));
    this.userName = Session.user.name;
    void warmUpStartup();
    if (Session.isLoggedIn) {
      void checkLogin().then((ok: boolean): void => {
        this.userName = ok ? Session.user.name : '';
      }).catch((): void => {});
    }
    void Blacklist.prepare(getContext(this), Session.user.mid, Session.isLoggedIn);
  }

  // 页内拉黑 / 取消拉黑、后台同步黑名单后，从完整结果重新派生可见列表
  onBlacklistChanged(): void {
    this.applyBlacklistFilter();
  }

  private applyBlacklistFilter(): void {
    this.results = this.rawResults.filter((it: VideoItem): boolean => !Blacklist.contains(it.mid));
    this.users = this.rawUsers.filter((it: UpUser): boolean => !Blacklist.contains(it.mid));
    this.resultSource.setItems(this.results);
    this.userSource.setItems(this.users);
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

  private currentCount(): number {
    return this.tab === 0 ? this.results.length : this.users.length;
  }

  private onTab(index: number): void {
    if (this.tab === index) {
      return;
    }
    this.tab = index;
    this.errorMsg = '';
    const kw: string = this.keyword.trim();
    const bvMatch: RegExpMatchArray | null = kw.match(/BV[0-9A-Za-z]{10}/);
    if (kw.length > 0 && !(bvMatch !== null && kw.length <= 16)) {
      void this.doSearch(true);
    } else {
      this.searchEpoch++;
      this.loading = false;
      this.searched = false;
      this.results = [];
      this.users = [];
      this.rawResults = [];
      this.rawUsers = [];
      this.resultSource.setItems([]);
      this.userSource.setItems([]);
      this.page = 1;
    }
  }

  private async doSearch(reset: boolean): Promise<void> {
    const kw: string = this.keyword.trim();
    if (kw.length === 0) {
      this.errorMsg = '请输入关键词或 BV 号';
      return;
    }
    const bvMatch: RegExpMatchArray | null = kw.match(/BV[0-9A-Za-z]{10}/);
    if (bvMatch !== null && kw.length <= 16) {
      this.saveHistory(bvMatch[0]);
      router.pushUrl({ url: 'pages/VideoPage', params: { bvid: bvMatch[0] } });
      return;
    }
    if (!reset && this.loading) {
      return;
    }
    const epoch: number = reset ? ++this.searchEpoch : this.searchEpoch;
    const tab: number = this.tab;
    this.loading = true;
    this.errorMsg = '';
    const targetPage: number = reset ? 1 : this.page + 1;
    try {
      // 只加载本地缓存，不等待网络；后台同步不阻塞搜索
      await Blacklist.prepare(getContext(this), Session.user.mid, Session.isLoggedIn);
      if (epoch !== this.searchEpoch || tab !== this.tab) {
        return;
      }
      if (tab === 0) {
        const raw: VideoItem[] = await searchVideos(kw, targetPage);
        const visible: VideoItem[] = raw.filter((it: VideoItem): boolean => !Blacklist.contains(it.mid));
        if (raw.length > visible.length) {
          console.info('BiliLite', `video search filtered=${raw.length - visible.length}`);
        }
        if (epoch !== this.searchEpoch || tab !== this.tab) {
          return;
        }
        if (reset) {
          this.rawResults = raw;
          this.page = 1;
          this.saveHistory(kw);
          this.applyBlacklistFilter();
        } else {
          this.rawResults = this.rawResults.concat(raw);
          this.page = targetPage;
          // 加载更多只追加新项，避免整个列表重载
          this.results = this.results.concat(visible);
          this.resultSource.appendItems(visible);
        }
      } else {
        const raw: UpUser[] = await searchUsers(kw, targetPage);
        const visible: UpUser[] = raw.filter((it: UpUser): boolean => !Blacklist.contains(it.mid));
        if (raw.length > visible.length) {
          console.info('BiliLite', `user search filtered=${raw.length - visible.length}`);
        }
        if (epoch !== this.searchEpoch || tab !== this.tab) {
          return;
        }
        if (reset) {
          this.rawUsers = raw;
          this.page = 1;
          this.saveHistory(kw);
          this.applyBlacklistFilter();
        } else {
          this.rawUsers = this.rawUsers.concat(raw);
          this.page = targetPage;
          this.users = this.users.concat(visible);
          this.userSource.appendItems(visible);
        }
      }
      if (reset) {
        this.searched = true;
      }
    } catch (e) {
      if (epoch === this.searchEpoch && tab === this.tab) {
        this.errorMsg = `搜索失败：${JSON.stringify(e)}`;
      }
    } finally {
      if (epoch === this.searchEpoch) {
        this.loading = false;
      }
    }
  }

  private saveHistory(word: string): void {
    if (!this.history.includes(word)) {
      this.history = [word, ...this.history].slice(0, 8);
    }
  }

  @Builder
  itemView(item: VideoItem) {
    Row({ space: 12 }) {
      Stack() {
        Image(imageThumb(item.pic, 400, 256))
          .width(134)
          .height(86)
          .borderRadius(14)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.cardAlt)
        if (item.access !== 0) {
          AccessCornerBadge({ access: item.access })
            .position({ left: 0, top: 0 })
        }
        Text(item.duration)
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFFFF')
          .backgroundColor('#99000000')
          .borderRadius(6)
          .padding({ left: 6, right: 6, top: 3, bottom: 3 })
          .position({ right: 6, bottom: 6 })
      }
      .width(134)
      .height(86)

      Column({ space: 6 }) {
        Text(item.title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.text)
          .lineHeight(20)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .align(Alignment.Start)
          .width('100%')

        Text(item.pubdate > 0 ? `${formatPublishDate(item.pubdate)} · ${item.author}` : item.author)
          .fontSize(12)
          .fontColor(this.sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.play_fill'))
            .fontSize(11)
            .fontColor([this.primary])
          Text(`${this.formatPlay(item.play)} 播放`)
            .fontSize(12)
            .fontColor(this.primary)
          if (item.access !== 0) {
            AccessTag({ access: item.access })
              .margin({ left: 4 })
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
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
        params: { bvid: item.bvid, cover: item.pic, title: item.title, access: String(item.access) }
      });
    })
  }

  @Builder
  userView(user: UpUser) {
    Row({ space: 13 }) {
      Image(imageThumb(user.face, 192, 192))
        .width(62)
        .height(62)
        .borderRadius(31)
        .objectFit(ImageFit.Cover)
        .backgroundColor(this.cardAlt)

      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(user.name)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)

          if (user.verify.length > 0) {
            Text('认证')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.primary)
              .backgroundColor(this.soft)
              .borderRadius(8)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(user.sign.length > 0 ? user.sign : '这个人很神秘，什么都没写')
          .fontSize(12)
          .fontColor(this.sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 10 }) {
          Text(`${formatCount(user.fans)} 粉丝`)
            .fontSize(12)
            .fontColor(this.primary)
          Text(`${formatCount(user.videos)} 投稿`)
            .fontSize(12)
            .fontColor(this.sub)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      ChevronRightIcon({ tint: this.sub, iconSize: 16 })
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.card)
    .borderRadius(20)
    .border({ width: 1, color: this.thBorder })
    .margin({ top: 5, bottom: 5 })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick((): void => {
      router.pushUrl({ url: 'pages/UpPage', params: { mid: user.mid, name: user.name } });
    })
  }

  @Builder
  emptyView() {
    Column({ space: 10 }) {
      Stack() {
        Circle({ width: 92, height: 92 })
          .fill(this.soft)
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(38)
          .fontColor([this.primary])
      }
      .width(92)
      .height(92)
      .margin({ bottom: 6 })

      Text('找点视频看看')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.text)
      Text('输入关键词或 BV 号，直接开始播放')
        .fontSize(13)
        .fontColor(this.sub)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 96 })
  }

  @Builder
  noResultView() {
    Column({ space: 10 }) {
      Stack() {
        Circle({ width: 76, height: 76 })
          .fill(this.soft)
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(30)
          .fontColor([this.primary])
      }
      .width(76)
      .height(76)
      .margin({ bottom: 4 })

      Text(this.tab === 0 ? '没有找到相关视频' : '没有找到相关 UP 主')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.text)
      Text('换个关键词试试')
        .fontSize(13)
        .fontColor(this.sub)
    }
    .width('100%')
    .padding({ top: 76 })
  }

  @Builder
  searchField() {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(20)
        .fontColor([this.sub])
        .margin({ left: 14 })

      TextInput({
        placeholder: this.tab === 0 ? '搜索视频，或直接输入 BV 号' : '搜索 UP 主昵称',
        text: this.keyword
      })
        .layoutWeight(1)
        .height(48)
        .fontSize(14)
        .fontColor(this.text)
        .placeholderColor(this.sub)
        .caretColor(this.primary)
        .backgroundColor(Color.Transparent)
        .padding({ left: 0, right: 0 })
        .enterKeyType(EnterKeyType.Search)
        .onChange((value: string): void => {
          this.keyword = value;
        })
        .onSubmit((): void => {
          void this.doSearch(true);
        })

      if (this.keyword.length > 0) {
        Stack() {
          Text('×')
            .fontSize(18)
            .fontColor(this.sub)
        }
        .width(26)
        .height(26)
        .borderRadius(13)
        .backgroundColor(this.cardAlt)
        .onClick((): void => {
          this.keyword = '';
          this.results = [];
          this.users = [];
          this.rawResults = [];
          this.rawUsers = [];
          this.resultSource.setItems([]);
          this.userSource.setItems([]);
          this.searched = false;
          this.errorMsg = '';
          this.searchEpoch++;
          this.loading = false;
        })
        .margin({ right: 4 })
      }

      Button('搜索')
        .height(38)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FF09100C')
        .backgroundColor(this.primary)
        .borderRadius(19)
        .padding({ left: 16, right: 16 })
        .margin({ right: 6 })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
        .onClick((): void => {
          void this.doSearch(true);
        })
    }
    .width('100%')
    .height(52)
    .borderRadius(26)
    .clip(true)
    .attributeModifier(glassSurface(this.dark ? '#CC151D19' : '#E6FFFFFF'))
    .border({ width: 1, color: this.thBorder })
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text('BiliLite')
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.primary)
          Text('极简 · 只保留看视频')
            .fontSize(12)
            .fontColor(this.sub)
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.person_fill'))
            .fontSize(15)
            .fontColor([this.userName.length > 0 ? this.primary : '#FF09100C'])
          Text(this.userName.length > 0 ? this.userName : '登录')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.userName.length > 0 ? this.text : '#FF09100C')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 110 })
        }
        .height(38)
        .padding({ left: 12, right: 14 })
        .borderRadius(19)
        .backgroundColor(this.userName.length > 0 ? this.card : this.primary)
        .border({ width: 1, color: this.userName.length > 0 ? this.thBorder : '#00000000' })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick((): void => {
          router.pushUrl({ url: 'pages/LoginPage' });
        })
      }
      .width('100%')
      .padding({ left: 18, right: 16, top: 14 + this.topInset, bottom: 12 })

      Column({ space: 12 }) {
        this.searchField()

        Row({ space: 10 }) {
          Row() {
            ForEach(this.searchTabs, (name: string, index: number): void => {
              Text(name)
                .fontSize(13)
                .fontWeight(this.tab === index ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.tab === index ? '#FF09100C' : this.sub)
                .backgroundColor(this.tab === index ? this.primary : Color.Transparent)
                .textAlign(TextAlign.Center)
                .height(32)
                .padding({ left: 20, right: 20 })
                .borderRadius(16)
                .onClick((): void => {
                  this.onTab(index);
                })
            }, (name: string): string => name)
          }
          .padding(4)
          .backgroundColor(this.card)
          .borderRadius(20)
          .border({ width: 1, color: this.thBorder })

          Blank()

          if (this.searched && this.currentCount() > 0) {
            Text(`共 ${this.currentCount()} 个结果`)
              .fontSize(12)
              .fontColor(this.sub)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 8 })

      if (this.errorMsg.length > 0) {
        Text(this.errorMsg)
          .fontSize(12)
          .fontColor(this.danger)
          .padding({ left: 18, right: 16, top: 2, bottom: 6 })
          .width('100%')
      }

      if (this.currentCount() === 0) {
        if (this.loading) {
          // 加载中只显示下方的转圈
        } else if (this.searched) {
          this.noResultView()
        } else if (this.errorMsg.length > 0) {
          // 出错时只显示错误信息
        } else if (this.history.length > 0) {
          Column({ space: 10 }) {
            Text('最近搜索')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.sub)
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.history, (word: string): void => {
                Text(word)
                  .fontSize(13)
                  .fontColor(this.text)
                  .backgroundColor(this.card)
                  .border({ width: 1, color: this.thBorder })
                  .borderRadius(17)
                  .margin({ right: 8, bottom: 8 })
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .onClick((): void => {
                    this.keyword = word;
                    void this.doSearch(true);
                  })
              }, (word: string): string => word)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 18, right: 16, top: 6 })
        } else {
          this.emptyView()
        }
      }

      if (this.loading) {
        LoadingProgress()
          .width(30)
          .height(30)
          .color(this.primary)
          .margin({ top: 24 })
      }

      List() {
        if (this.tab === 0) {
          LazyForEach(this.resultSource, (item: VideoItem): void => {
            ListItem() {
              this.itemView(item)
            }
          }, (item: VideoItem): string => item.bvid)
        } else {
          LazyForEach(this.userSource, (item: UpUser): void => {
            ListItem() {
              this.userView(item)
            }
          }, (item: UpUser): string => item.mid)
        }

        if (this.currentCount() > 0 && !this.loading) {
          ListItem() {
            Button('加载更多')
              .width('100%')
              .height(42)
              .fontSize(13)
              .fontColor(this.primary)
              .backgroundColor(this.card)
              .borderRadius(21)
              .border({ width: 1, color: this.thBorder })
              .margin({ top: 8, bottom: 10 })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick((): void => {
                void this.doSearch(false);
              })
          }
        }
        // 用列表尾部占位项代替容器 padding：padding 会把内容裁剪在悬浮底栏上方，形成底部空白带
        ListItem() {
          Row()
            .width('100%')
            .height(106 + this.bottomInset)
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
  }
}
