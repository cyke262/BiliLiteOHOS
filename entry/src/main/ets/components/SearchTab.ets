import { router } from '@kit.ArkUI';
import { ensureBuvid, checkLogin, searchVideos, searchUsers, VideoItem, UpUser } from '../common/BiliApi';
import { Session } from '../common/Session';
import { Theme } from '../common/Theme';
import { Blacklist } from '../common/Blacklist';
import { formatCount, formatPublishDate } from '../common/Formatters';
import { ChevronRightIcon, SearchIcon } from '../common/AppIcons';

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

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
    await Session.init(getContext(this));
    this.userName = Session.user.name;
    void ensureBuvid();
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
        } else {
          this.rawResults = this.rawResults.concat(raw);
          this.page = targetPage;
        }
        this.applyBlacklistFilter();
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
        } else {
          this.rawUsers = this.rawUsers.concat(raw);
          this.page = targetPage;
        }
        this.applyBlacklistFilter();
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
    Column({ space: 9 }) {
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
            .align(Alignment.Start)
            .width('100%')

          Text(item.pubdate > 0 ? `${formatPublishDate(item.pubdate)} · ${item.author}` : item.author)
            .fontSize(11)
            .fontColor(this.sub)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Row({ space: 5 }) {
            Circle({ width: 4, height: 4 }).fill(this.primary)
            Text(`${this.formatPlay(item.play)} 播放`)
              .fontSize(11)
              .fontColor(this.primary)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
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
  userView(user: UpUser) {
    Row({ space: 12 }) {
      Image(user.face)
        .width(60)
        .height(60)
        .borderRadius(30)
        .objectFit(ImageFit.Cover)
        .backgroundColor(this.cardAlt)

      Column({ space: 5 }) {
        Row({ space: 6 }) {
          Text(user.name)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)

          if (user.verify.length > 0) {
            Text('认证')
              .fontSize(9)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.primary)
              .backgroundColor(this.soft)
              .borderRadius(4)
              .padding({ left: 4, right: 4, top: 2, bottom: 2 })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(user.sign.length > 0 ? user.sign : '这个人很神秘，什么都没写')
          .fontSize(11)
          .fontColor(this.sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 6 }) {
          Text(`${formatCount(user.fans)} 粉丝`)
            .fontSize(11)
            .fontColor(this.primary)
          Circle({ width: 3, height: 3 }).fill(this.sub)
          Text(`${formatCount(user.videos)} 投稿`)
            .fontSize(11)
            .fontColor(this.primary)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      ChevronRightIcon({ tint: this.sub, iconSize: 16 })
    }
    .width('100%')
    .padding(10)
    .backgroundColor(this.card)
    .borderRadius(14)
    .margin({ top: 5, bottom: 5 })
    .alignItems(VerticalAlign.Center)
    .onClick((): void => {
      router.pushUrl({ url: 'pages/UpPage', params: { mid: user.mid, name: user.name } });
    })
  }

  @Builder
  emptyView() {
    Column({ space: 12 }) {
      Stack() {
        Column()
          .width(72)
          .height(72)
          .borderRadius(36)
          .backgroundColor(this.soft)
        SearchIcon({ tint: this.primary, iconSize: 38 })
      }
      .width(72)
      .height(72)

      Text('找点视频看看')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.text)
      Text('输入关键词或 BV 号，直接开始播放')
        .fontSize(12)
        .fontColor(this.sub)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 110 })
  }

  @Builder
  noResultView() {
    Column({ space: 10 }) {
      Stack() {
        Column()
          .width(60)
          .height(60)
          .borderRadius(30)
          .backgroundColor(this.soft)
        SearchIcon({ tint: this.primary, iconSize: 30 })
      }
      .width(60)
      .height(60)

      Text(this.tab === 0 ? '没有找到相关视频' : '没有找到相关 UP 主')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.text)
      Text('换个关键词试试')
        .fontSize(12)
        .fontColor(this.sub)
    }
    .width('100%')
    .padding({ top: 88 })
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text('BiliLite')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.primary)
          Text('极简 · 只保留看视频')
            .fontSize(11)
            .fontColor(this.sub)
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        Button(this.userName.length > 0 ? this.userName : '登录')
          .fontSize(13)
          .fontColor(this.userName.length > 0 ? this.text : '#FF09100C')
          .backgroundColor(this.userName.length > 0 ? this.cardAlt : this.primary)
          .height(34)
          .borderRadius(17)
          .padding({ left: 14, right: 14 })
          .onClick((): void => {
            router.pushUrl({ url: 'pages/LoginPage' });
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 10 })

      Row({ space: 8 }) {
        Row({ space: 8 }) {
          SearchIcon({ tint: this.sub, iconSize: 22 })
          TextInput({
            placeholder: this.tab === 0 ? '搜索视频，或直接输入 BV 号' : '搜索 UP 主昵称',
            text: this.keyword
          })
            .layoutWeight(1)
            .height(44)
            .fontSize(14)
            .fontColor(this.text)
            .placeholderColor(this.sub)
            .caretColor(this.primary)
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 0 })
            .onChange((value: string): void => {
              this.keyword = value;
            })
            .onSubmit((): void => {
              void this.doSearch(true);
            })
        }
        .layoutWeight(1)
        .height(46)
        .padding({ left: 12, right: 8 })
        .backgroundColor(this.inputBg)
        .border({ width: 1, color: this.thBorder })
        .borderRadius(14)

        Button('搜索')
          .height(46)
          .width(68)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FF09100C')
          .backgroundColor(this.primary)
          .borderRadius(14)
          .onClick((): void => {
            void this.doSearch(true);
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 10 })

      Row({ space: 8 }) {
        ForEach(this.searchTabs, (name: string, index: number): void => {
          Text(name)
            .fontSize(13)
            .fontWeight(this.tab === index ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.tab === index ? '#FF09100C' : this.sub)
            .backgroundColor(this.tab === index ? this.primary : this.card)
            .borderRadius(16)
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .onClick((): void => {
              this.onTab(index);
            })
        }, (name: string): string => name)
        Blank()
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 8 })
      .alignItems(VerticalAlign.Center)

      if (this.errorMsg.length > 0) {
        Text(this.errorMsg)
          .fontSize(12)
          .fontColor(this.danger)
          .padding({ left: 16, right: 16, top: 2, bottom: 6 })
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
              .fontSize(12)
              .fontColor(this.sub)
              .width('100%')
              .textAlign(TextAlign.Start)
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.history, (word: string): void => {
                Text(word)
                  .fontSize(12)
                  .fontColor(this.text)
                  .backgroundColor(this.cardAlt)
                  .borderRadius(15)
                  .margin({ right: 8, bottom: 8 })
                  .padding({ left: 13, right: 13, top: 7, bottom: 7 })
                  .onClick((): void => {
                    this.keyword = word;
                    void this.doSearch(true);
                  })
              }, (word: string): string => word)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8 })
        } else {
          this.emptyView()
        }
      }

      if (this.loading) {
        LoadingProgress()
          .width(32)
          .height(32)
          .color(this.primary)
          .margin({ top: 28 })
      }

      List() {
        if (this.tab === 0) {
          ForEach(this.results, (item: VideoItem): void => {
            ListItem() {
              this.itemView(item)
            }
          }, (item: VideoItem): string => item.bvid)
        } else {
          ForEach(this.users, (item: UpUser): void => {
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
              .borderRadius(12)
              .margin({ top: 6, bottom: 16 })
              .onClick((): void => {
                void this.doSearch(false);
              })
          }
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.bg)
  }
}
