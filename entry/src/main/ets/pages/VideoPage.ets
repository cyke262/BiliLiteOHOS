import { media } from '@kit.MediaKit';
import { display, router, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { getVideoInfo, getPlayUrl, reportHeartbeat, modifyRelation, getFollowed, setFollow, PlaySource,
  VideoDetail, VideoPart, UgcSeason, SeasonEpisode, SeasonSection } from '../common/BiliApi';
import { Session } from '../common/Session';
import { Blacklist } from '../common/Blacklist';
import { StreamProxy } from '../common/StreamProxy';
import { CdnPicker } from '../common/CdnPicker';
import { Theme } from '../common/Theme';
import { PlaySettings } from '../common/PlaySettings';
import { PlaybackProgress, ProgressEntry } from '../common/PlaybackProgress';
import { MediaSession } from '../common/MediaSession';
import { formatDurationSec, formatPublishDateTime } from '../common/Formatters';
import { ChevronLeftIcon, ChevronRightIcon, ClockIcon, PersonIcon } from '../common/AppIcons';
import { imageThumb } from '../common/ImageUrl';
import { AccessBadge } from '../components/AccessBadge';

const QUALITY_LIST: number[] = [64, 32, 16];
const HIDE_DELAY_MS: number = 3200;
// 心跳、进度落盘、进度 UI 刷新节流：降低长时间播放时的网络、磁盘和渲染开销
const HEARTBEAT_INTERVAL_SEC: number = 15;
const PROGRESS_SAVE_INTERVAL_MS: number = 15000;
const UI_TIME_SYNC_INTERVAL_MS: number = 500;
// 分P 网格：两列，最多展示 4 行，超出在卡片内滚动
const PART_GRID_GAP: number = 8;
const PART_CARD_HEIGHT: number = 50;
const PART_GRID_MAX_ROWS: number = 4;
// 合集列表：单行高度与列表最大高度，超出在卡片内滚动
const SEASON_ROW_HEIGHT: number = 44;
const SEASON_HEADER_HEIGHT: number = 32;
const SEASON_LIST_MAX_HEIGHT: number = 304;

interface SeasonDisplayRow {
  isHeader: boolean;
  key: string;
  text: string;
  label: string;
  duration: number;
  episodeIndex: number;
  rowHeight: number;
}

@Entry
@Component
struct VideoPage {
  @StorageProp('thPrimary') primary: string = '#FF1DB954';
  @StorageProp('thSoft') soft: string = '#261DB954';
  @StorageProp('thBg') bg: string = '#FF0B100E';
  @StorageProp('thCard') card: string = '#FF151D19';
  @StorageProp('thCardAlt') cardAlt: string = '#FF1F2A24';
  @StorageProp('thText') text: string = '#FFE9F3ED';
  @StorageProp('thSub') sub: string = '#FF85988D';
  @StorageProp('thBorder') thBorder: string = '#FF26332C';
  @StorageProp('thDanger') danger: string = '#FFFF6B6B';

  @State bvid: string = '';
  @State detail: VideoDetail | null = null;
  @State errorMsg: string = '';
  @State loading: boolean = true;
  @State isPlaying: boolean = false;
  @State durationMs: number = 0;
  @State currentMs: number = 0;
  @State qualityIndex: number = 0;
  @State surfaceReady: boolean = false;
  @State showControls: boolean = true;
  @State fullscreen: boolean = false;
  @State dragging: boolean = false;
  @State dragMs: number = 0;
  @State parts: VideoPart[] = [];
  @State partIndex: number = 0;
  @State season: UgcSeason | null = null;
  @State seasonIndex: number = 0;
  @State seasonExpanded: boolean = false;
  @State partExpanded: boolean = false;
  @State speedBoost: boolean = false;
  @State fullscreenFitCrop: boolean = false;
  @State isVerticalVideo: boolean = false;
  @State pageWidth: number = 360;
  @State pageHeight: number = 780;
  @State blockBusy: boolean = false;
  @State blocked: boolean = false;
  @State followed: boolean = false;
  @State followBusy: boolean = false;
  @State toastMsg: string = '';
  @State topInset: number = 0;
  @State bottomInset: number = 0;
  // 待播状态显示视频封面；开始播放后才揭掉封面露出播放器画面
  @State showCover: boolean = true;
  // 视频类型标识：0 普通、1 充电专属、2 大会员专享、3 付费视频
  @State accessType: number = 0;

  private controller: XComponentController = new XComponentController();
  private avPlayer: media.AVPlayer | null = null;
  private playerInitialized: boolean = false;
  // 是否已经点击播放、开始拉流加载视频
  private mediaStarted: boolean = false;
  private proxy: StreamProxy = new StreamProxy();
  private loadEpoch: number = 0;
  private hideTimer: number = -1;
  private completedFlag: boolean = false;
  // 首次进入详情页不自动播放；主动选集/换P/重试时才在资源就绪后起播
  private autoPlayOnPrepared: boolean = false;
  // 轻量性能埋点：点击播放到首帧各阶段耗时（仅开始播放时打印几次日志）
  private playFlowStartAt: number = 0;
  private playFlowActive: boolean = false;
  private keepScreenOn: boolean = false;
  private win: window.Window | null = null;
  private media: MediaSession = new MediaSession();
  private mediaInitChain: Promise<void> | null = null;
  private mediaSessionBvid: string = '';
  private bgContext: common.UIAbilityContext | null = null;
  private currentCid: number = 0;
  private routeCid: number = 0;
  private routePage: number = 0;
  private routePic: string = '';
  private routeTitle: string = '';
  private routeApplied: boolean = false;
  private partScroller: Scroller = new Scroller();
  private seasonScroller: Scroller = new Scroller();
  private lastHeartbeatSec: number = -1;
  private pendingResumeMs: number = 0;
  private lastProgressSaveAt: number = 0;
  // 最新播放位置（普通字段，不触发 UI 刷新）；currentMs 仅按节流频率同步给界面
  private liveMs: number = 0;
  private lastUiSyncAt: number = 0;
  private toastTimer: number = 0;
  private metaDimensionKnown: boolean = false;
  private onAppBackground: () => void = (): void => {
    // 退到后台时立即落盘一次进度，避免后台被系统回收丢失
    this.saveProgress(false);
    void PlaybackProgress.flush();
    if (!PlaySettings.isBackgroundPlayEnabled() && this.avPlayer !== null && this.isPlaying) {
      this.avPlayer.pause();
    }
  };

  async aboutToAppear(): Promise<void> {
    await Theme.init(getContext(this));
    await Session.init(getContext(this));
    await PlaySettings.init(getContext(this));
    await PlaybackProgress.init(getContext(this));
    await Blacklist.prepare(getContext(this), Session.user.mid, Session.isLoggedIn);
    this.refreshDisplaySize();
    void this.refreshSafeInsets();
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    this.bgContext = ctx;
    ctx.eventHub.on('biliAppBackground', this.onAppBackground);
    this.cleanLegacyCache();
    const params: Record<string, string> = router.getParams() as Record<string, string>;
    this.bvid = params?.bvid ?? '';
    this.routeCid = Number(params?.cid ?? '0');
    this.routePage = Number(params?.page ?? '0');
    this.routePic = params?.cover ?? '';
    this.routeTitle = params?.title ?? '';
    this.accessType = Number(params?.access ?? '0');
    if (this.bvid.length === 0) {
      this.errorMsg = '缺少 BV 号';
      this.loading = false;
      return;
    }
    await this.loadVideo();
  }

  aboutToDisappear(): void {
    this.saveProgress(this.completedFlag);
    void PlaybackProgress.flush();
    this.reportCurrent(false);
    // 离开播放页后再通知“我的”页刷新观看历史，避免进出其他页面也触发列表重载
    AppStorage.setOrCreate('historyVersion', Date.now());
    this.updateKeepScreenOn(false);
    this.stopSpeedBoost();
    this.loadEpoch++;
    this.clearHideTimer();
    if (this.toastTimer > 0) {
      clearTimeout(this.toastTimer);
      this.toastTimer = 0;
    }
    if (this.bgContext !== null) {
      this.bgContext.eventHub.off('biliAppBackground', this.onAppBackground);
      this.bgContext = null;
    }
    if (this.fullscreen) {
      this.fullscreen = false;
      // 退场时只恢复竖屏与系统栏显示，窗口保持全应用统一的沉浸模式
      void this.restoreWindow(true);
    }
    this.releasePlayer();
    void this.proxy.stop();
    void this.media.release();
  }

  onBackPress(): boolean {
    if (this.fullscreen) {
      void this.exitFullscreen();
      return true;
    }
    return false;
  }

  onPageShow(): void {
    void Theme.setChrome('immersive');
    void this.refreshSafeInsets();
  }

  // 清理旧版「整文件下载」可能残留的缓存，新版边下边播不落盘
  private cleanLegacyCache(): void {
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    try {
      const names: string[] = fileIo.listFileSync(context.cacheDir);
      for (let i: number = 0; i < names.length; i++) {
        if (names[i].startsWith('bili_') && names[i].endsWith('.mp4')) {
          fileIo.unlinkSync(`${context.cacheDir}/${names[i]}`);
        }
      }
    } catch (e) {
      console.info('BiliLite', `clean legacy cache failed: ${JSON.stringify(e)}`);
    }
  }

  private formatTime(ms: number): string {
    const total: number = Math.floor(ms / 1000);
    const min: number = Math.floor(total / 60);
    const sec: number = total % 60;
    return `${min.toString().padStart(2, '0')}:${sec.toString().padStart(2, '0')}`;
  }

  private clearHideTimer(): void {
    if (this.hideTimer >= 0) {
      clearTimeout(this.hideTimer);
      this.hideTimer = -1;
    }
  }

  private scheduleHide(): void {
    this.clearHideTimer();
    if (this.isPlaying && !this.loading && this.errorMsg.length === 0) {
      this.hideTimer = setTimeout((): void => {
        this.hideTimer = -1;
        if (this.isPlaying) {
          this.showControls = false;
        }
      }, HIDE_DELAY_MS);
    }
  }

  private onVideoTap(): void {
    this.showControls = !this.showControls;
    if (this.showControls) {
      // 控制栏重新出现时补齐当前进度，避免显示隐藏期间的旧时间
      if (!this.dragging) {
        this.currentMs = this.liveMs;
        this.lastUiSyncAt = Date.now();
      }
      this.scheduleHide();
    } else {
      this.clearHideTimer();
    }
  }

  // 双击视频区域：暂停 / 继续播放（播完时从头重播）
  private onDoubleTapVideo(): void {
    if (this.loading || this.errorMsg.length > 0) {
      return;
    }
    this.togglePlay();
  }

  // 长按视频区域：临时 3 倍速播放，松手恢复 1 倍速
  private startSpeedBoost(): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (!this.isPlaying || player === null || this.speedBoost) {
      return;
    }
    try {
      player.setSpeed(media.PlaybackSpeed.SPEED_FORWARD_3_00_X);
      this.speedBoost = true;
      console.info('BiliLite', 'speed boost start 3.0x');
    } catch (e) {
      console.info('BiliLite', `setSpeed 3x failed: ${JSON.stringify(e)}`);
    }
  }

  private stopSpeedBoost(): void {
    if (!this.speedBoost) {
      return;
    }
    this.speedBoost = false;
    console.info('BiliLite', 'speed boost stop 1.0x');
    const player: media.AVPlayer | null = this.avPlayer;
    if (player !== null) {
      try {
        player.setSpeed(media.PlaybackSpeed.SPEED_FORWARD_1_00_X);
      } catch (e) {
        console.info('BiliLite', `setSpeed 1x failed: ${JSON.stringify(e)}`);
      }
    }
  }

  // 播放期间保持屏幕常亮，暂停 / 播完 / 离开页面时恢复系统自动息屏
  private updateKeepScreenOn(keep: boolean): void {
    if (this.keepScreenOn === keep) {
      return;
    }
    this.keepScreenOn = keep;
    void this.applyKeepScreenOn(keep);
  }

  private async applyKeepScreenOn(keep: boolean): Promise<void> {
    const win: window.Window | null = await this.acquireWindow();
    if (win === null) {
      return;
    }
    try {
      await win.setWindowKeepScreenOn(keep);
      console.info('BiliLite', `keepScreenOn=${keep}`);
    } catch (e) {
      console.info('BiliLite', `setWindowKeepScreenOn failed: ${JSON.stringify(e)}`);
    }
  }

  private async acquireWindow(): Promise<window.Window | null> {
    if (this.win !== null) {
      return this.win;
    }
    try {
      this.win = await window.getLastWindow(getContext(this));
    } catch (e) {
      console.info('BiliLite', `getLastWindow failed: ${JSON.stringify(e)}`);
    }
    return this.win;
  }

  // 全应用沉浸布局下，页面自己读取状态栏/底部导航条高度作为安全区留白
  private async refreshSafeInsets(): Promise<void> {
    const win: window.Window | null = await this.acquireWindow();
    if (win === null) {
      return;
    }
    try {
      const sysArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.topInset = px2vp(sysArea.topRect.height);
      this.bottomInset = px2vp(navArea.bottomRect.height);
    } catch (e) {
      console.info('BiliLite', `video safe inset failed: ${JSON.stringify(e)}`);
    }
  }

  // 屏幕逻辑尺寸（vp），用于计算竖屏 / 横屏播放器容器高度
  private refreshDisplaySize(): void {
    try {
      const d: display.Display = display.getDefaultDisplaySync();
      if (d.width > 0 && d.height > 0 && d.densityPixels > 0) {
        this.pageWidth = d.width / d.densityPixels;
        this.pageHeight = d.height / d.densityPixels;
      }
    } catch (e) {
      console.info('BiliLite', `display size failed: ${JSON.stringify(e)}`);
    }
  }

  // 根据视频实际显示尺寸判断横竖屏；下述元数据与播放器解析结果共用
  private applyVideoDimensions(width: number, height: number): void {
    if (width <= 0 || height <= 0) {
      return;
    }
    const vertical: boolean = height > width;
    if (this.isVerticalVideo !== vertical) {
      this.isVerticalVideo = vertical;
      console.info('BiliLite',
        `video orientation=${vertical ? 'vertical' : 'horizontal'} ${width}x${height}`);
    }
  }

  private applyPartDimensions(index: number): void {
    const detail: VideoDetail | null = this.detail;
    let w: number = detail !== null ? detail.width : 0;
    let h: number = detail !== null ? detail.height : 0;
    if (index >= 0 && index < this.parts.length) {
      const part: VideoPart = this.parts[index];
      if (part.width > 0 && part.height > 0) {
        w = part.width;
        h = part.height;
      }
    }
    this.metaDimensionKnown = w > 0 && h > 0;
    this.applyVideoDimensions(w, h);
  }

  // 竖屏视频使用占屏 65% 的高容器（参考 PiliPlus：max(长边*0.65, 短边)），横屏仍为 16:9
  private playerBoxHeight(): number {
    if (this.isVerticalVideo) {
      const longest: number = Math.max(this.pageWidth, this.pageHeight);
      const shortest: number = Math.min(this.pageWidth, this.pageHeight);
      return Math.max(longest * 0.65, shortest);
    }
    return this.pageWidth * 9 / 16;
  }

  // 全屏「铺满」：使用裁剪铺满（FIT_CROP），「适应」：保持完整画面（SCALED_ASPECT）
  private applyVideoScaleType(): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (player === null) {
      return;
    }
    try {
      player.videoScaleType = (this.fullscreen && this.fullscreenFitCrop)
        ? media.VideoScaleType.VIDEO_SCALE_TYPE_FIT_CROP
        : media.VideoScaleType.VIDEO_SCALE_TYPE_SCALED_ASPECT;
    } catch (e) {
      console.info('BiliLite', `videoScaleType failed: ${JSON.stringify(e)}`);
    }
  }

  private toggleFullscreenFit(): void {
    if (!this.fullscreen) {
      return;
    }
    this.fullscreenFitCrop = !this.fullscreenFitCrop;
    this.applyVideoScaleType();
    console.info('BiliLite', `fullscreen fit=${this.fullscreenFitCrop ? 'crop' : 'contain'}`);
    this.showControls = true;
    this.scheduleHide();
  }

  private async enterFullscreen(): Promise<void> {
    if (this.fullscreen) {
      return;
    }
    this.fullscreen = true;
    this.showControls = true;
    this.applyVideoScaleType();
    const win: window.Window | null = await this.acquireWindow();
    if (win !== null) {
      // 竖屏视频全屏保持竖向铺满，横屏视频全屏才转横屏
      const targetOrientation: window.Orientation = this.isVerticalVideo
        ? window.Orientation.PORTRAIT
        : window.Orientation.LANDSCAPE;
      try {
        await win.setPreferredOrientation(targetOrientation);
        console.info('BiliLite',
          `fullscreen orientation=${this.isVerticalVideo ? 'portrait' : 'landscape'}`);
      } catch (e) {
        console.info('BiliLite', `set orientation failed: ${JSON.stringify(e)}`);
      }
      try {
        await Theme.setChrome('immersive');
      } catch (e) {
        console.info('BiliLite', `layoutFullScreen failed: ${JSON.stringify(e)}`);
      }
      try {
        await win.setSpecificSystemBarEnabled('status', false);
      } catch (e) {
        console.info('BiliLite', `hide status bar failed: ${JSON.stringify(e)}`);
      }
      try {
        await win.setSpecificSystemBarEnabled('navigationIndicator', false);
      } catch (e) {
        console.info('BiliLite', `hide nav indicator failed: ${JSON.stringify(e)}`);
      }
    }
    this.scheduleHide();
  }

  private async restoreWindow(portrait: boolean): Promise<void> {
    const win: window.Window | null = await this.acquireWindow();
    if (win !== null) {
      try {
        await win.setSpecificSystemBarEnabled('status', true);
      } catch (e) {
        console.info('BiliLite', `show status bar failed: ${JSON.stringify(e)}`);
      }
      try {
        await win.setSpecificSystemBarEnabled('navigationIndicator', true);
      } catch (e) {
        console.info('BiliLite', `show nav indicator failed: ${JSON.stringify(e)}`);
      }
      if (portrait) {
        try {
          await win.setPreferredOrientation(window.Orientation.PORTRAIT);
        } catch (e) {
          console.info('BiliLite', `portrait failed: ${JSON.stringify(e)}`);
        }
      }
    }
  }

  private async exitFullscreen(): Promise<void> {
    if (!this.fullscreen) {
      return;
    }
    this.fullscreen = false;
    this.showControls = true;
    this.applyVideoScaleType();
    await this.restoreWindow(true);
    this.refreshDisplaySize();
    // 转回竖屏可能稍晚生效，再补一次尺寸刷新
    setTimeout((): void => {
      this.refreshDisplaySize();
    }, 300);
    this.scheduleHide();
  }

  private toggleFullscreen(): void {
    if (this.fullscreen) {
      void this.exitFullscreen();
    } else {
      void this.enterFullscreen();
    }
  }

  private releasePlayer(): void {
    this.playerInitialized = false;
    this.completedFlag = false;
    this.speedBoost = false;
    if (this.avPlayer !== null) {
      const player: media.AVPlayer = this.avPlayer;
      this.avPlayer = null;
      try {
        player.release();
      } catch (e) {
        console.info('BiliLite', `release failed: ${JSON.stringify(e)}`);
      }
    }
  }

  // 观看进度上报：让 B 站历史记录能记录在应用内观看的视频及进度
  private sendHeartbeat(sec: number, finished: boolean): void {
    if (!Session.isLoggedIn || this.bvid.length === 0 || this.currentCid <= 0) {
      return;
    }
    const aid: number = this.detail?.aid ?? 0;
    void reportHeartbeat(this.bvid, aid, this.currentCid, sec, finished);
  }

  private reportPlaying(timeMs: number): void {
    const sec: number = Math.floor(timeMs / 1000);
    if (sec <= 0 || sec === this.lastHeartbeatSec || sec < HEARTBEAT_INTERVAL_SEC) {
      return;
    }
    if (this.lastHeartbeatSec >= 0 && sec > this.lastHeartbeatSec && sec - this.lastHeartbeatSec < HEARTBEAT_INTERVAL_SEC) {
      return;
    }
    this.lastHeartbeatSec = sec;
    this.sendHeartbeat(sec, false);
  }

  private openOwnerPage(): void {
    const detail: VideoDetail | null = this.detail;
    if (detail === null || detail.ownerMid <= 0) {
      this.showToast('未获取到 UP 主信息');
      return;
    }
    router.pushUrl({
      url: 'pages/UpPage',
      params: { mid: String(detail.ownerMid), name: detail.ownerName }
    });
  }

  private async loadFollowState(mid: number): Promise<void> {
    if (mid <= 0 || !Session.isLoggedIn) {
      this.followed = false;
      return;
    }
    const state: boolean = await getFollowed(String(mid));
    if (this.detail !== null && this.detail.ownerMid === mid) {
      this.followed = state;
    }
  }

  private async toggleFollow(): Promise<void> {
    const detail: VideoDetail | null = this.detail;
    if (detail === null || detail.ownerMid <= 0 || this.followBusy) {
      return;
    }
    if (!Session.isLoggedIn) {
      this.showToast('请先登录后再关注');
      return;
    }
    const target: boolean = !this.followed;
    this.followBusy = true;
    try {
      await setFollow(String(detail.ownerMid), target);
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

  // 保存当前播放进度；finished 为 true 时清除断点
  private saveProgress(finished: boolean): void {
    if (this.bvid.length === 0 || this.currentCid <= 0) {
      return;
    }
    const durMs: number = this.durationMs > 0 ? this.durationMs : (this.detail?.duration ?? 0) * 1000;
    PlaybackProgress.save(this.bvid, this.currentCid, this.liveMs, durMs, finished);
  }

  private reportCurrent(force: boolean): void {
    if (this.completedFlag) {
      return;
    }
    const sec: number = Math.floor(this.liveMs / 1000);
    if (sec <= 0) {
      return;
    }
    if (!force && sec === this.lastHeartbeatSec) {
      return;
    }
    this.lastHeartbeatSec = sec;
    this.sendHeartbeat(sec, false);
  }

  private reportFinished(): void {
    const sec: number = Math.floor(this.liveMs / 1000);
    this.lastHeartbeatSec = sec;
    this.sendHeartbeat(sec, true);
  }

  // 媒体会话延迟到真正开始加载视频时才初始化：只看封面时既不创建 AVSession 也不下载通知封面
  // 首次初始化与取播放地址/起代理/建播放器并行执行，初始化完成后补发最新播放状态
  private ensureMediaSession(): Promise<void> {
    const detail: VideoDetail | null = this.detail;
    if (detail === null) {
      return Promise.resolve();
    }
    if (this.mediaSessionBvid === detail.bvid && this.mediaInitChain !== null) {
      return this.mediaInitChain;
    }
    this.mediaSessionBvid = detail.bvid;
    const bvid: string = detail.bvid;
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const run = async (): Promise<void> => {
      const runStart: number = Date.now();
      await this.media.init(
        ctx,
        detail.bvid,
        detail.title,
        detail.ownerName,
        detail.duration * 1000,
        detail.pic,
        (): void => {
          this.togglePlay();
        },
        (): void => {
          if (this.avPlayer !== null) {
            this.avPlayer.pause();
          }
        },
        (timeMs: number): void => {
          this.seekTo(timeMs);
        },
        (): void => {
          if (this.avPlayer !== null) {
            this.avPlayer.pause();
          }
          void this.media.stopBackgroundTask();
        }
      );
      console.info('BiliLite', `[perf] media-session ready ${Date.now() - runStart}ms bvid=${bvid}`);
    };
    const previous: Promise<void> = this.mediaInitChain ?? Promise.resolve();
    const next: Promise<void> = previous.then(run).catch((e: Error): void => {
      console.info('BiliLite', `media session init failed: ${JSON.stringify(e)}`);
    });
    this.mediaInitChain = next;
    return next;
  }

  private beginPlayFlow(trigger: string): void {
    this.playFlowStartAt = Date.now();
    this.playFlowActive = true;
    console.info('BiliLite', `[perf] play-flow start trigger=${trigger}`);
  }

  private playElapsed(): number {
    return this.playFlowActive ? Date.now() - this.playFlowStartAt : -1;
  }

  private async loadVideo(autoPlay: boolean = false): Promise<void> {
    const loadStartAt: number = Date.now();
    console.info('BiliLite', `[perf] detail start bvid=${this.bvid}`);
    this.autoPlayOnPrepared = autoPlay;
    this.mediaStarted = false;
    this.showCover = true;
    this.loadEpoch++;
    this.loading = true;
    this.errorMsg = '';
    this.isPlaying = false;
    this.durationMs = 0;
    this.currentMs = 0;
    this.liveMs = 0;
    this.lastUiSyncAt = 0;
    this.dragging = false;
    this.showControls = true;
    this.clearHideTimer();
    this.lastHeartbeatSec = -1;
    this.pendingResumeMs = 0;
    this.lastProgressSaveAt = 0;
    this.fullscreenFitCrop = false;
    this.metaDimensionKnown = false;
    this.followed = false;
    this.followBusy = false;
    try {
      this.detail = await getVideoInfo(this.bvid);
      if (this.detail.pic.length > 0) {
        this.routePic = this.detail.pic;
      }
      if (this.detail.title.length > 0) {
        this.routeTitle = this.detail.title;
      }
      this.accessType = this.detail.access;
      console.info('BiliLite', `[perf] video-info ${Date.now() - loadStartAt}ms bvid=${this.bvid}`);
      this.blocked = this.detail.ownerMid > 0 && Blacklist.contains(this.detail.ownerMid);
      void this.loadFollowState(this.detail.ownerMid);
      this.parts = this.detail.parts;
      this.season = this.detail.season;
      this.seasonIndex = this.resolveSeasonIndex(this.detail.season);
      let targetIndex: number = 0;
      if (!this.routeApplied) {
        this.routeApplied = true;
        if (this.parts.length > 1) {
          if (this.routeCid > 0) {
            const found: number = this.parts.findIndex((part: VideoPart): boolean => part.cid === this.routeCid);
            if (found >= 0) {
              targetIndex = found;
            } else if (this.routePage >= 1 && this.routePage <= this.parts.length) {
              targetIndex = this.routePage - 1;
            }
          } else if (this.routePage >= 1 && this.routePage <= this.parts.length) {
            targetIndex = this.routePage - 1;
          } else {
            // 未指定分P时，优先回到上次观看的分P
            const last: ProgressEntry | null = PlaybackProgress.lastEntryForBvid(this.bvid);
            if (last !== null) {
              const lastIdx: number = this.parts.findIndex((part: VideoPart): boolean => part.cid === last.cid);
              if (lastIdx >= 0) {
                targetIndex = lastIdx;
              }
            }
          }
        }
      } else if (this.partIndex >= this.parts.length) {
        targetIndex = 0;
      } else {
        targetIndex = this.partIndex;
      }
      this.partIndex = targetIndex;
      this.currentCid = this.parts.length > 0 ? this.parts[targetIndex].cid : this.detail.cid;
      this.pendingResumeMs = PlaybackProgress.resumePosition(this.currentCid);
      this.applyPartDimensions(targetIndex);
      this.qualityIndex = 0;
      if (autoPlay) {
        // 主动切换合集剧集 / 重试：直接加载并起播
        await this.startFromQuality(0);
      } else {
        // 首次进入只展示封面与详情，不请求播放地址、不创建播放器、不初始化媒体会话
        this.loading = false;
        this.showControls = true;
        const part: VideoPart | null = this.currentPart();
        const durSec: number = part !== null && part.duration > 0 ? part.duration : (this.detail.duration ?? 0);
        this.durationMs = durSec * 1000;
        console.info('BiliLite', `[perf] cover-ready ${Date.now() - loadStartAt}ms`);
      }
      if (this.partExpanded && this.parts.length > 1 && targetIndex > 0) {
        setTimeout((): void => {
          try {
            this.partScroller.scrollToIndex(targetIndex);
          } catch (e) {
            console.info('BiliLite', `part scroll failed: ${JSON.stringify(e)}`);
          }
        }, 150);
      }
      if (this.seasonExpanded && this.seasonTotal() > 1) {
        setTimeout((): void => {
          try {
            this.seasonScroller.scrollToIndex(this.seasonCurrentRow());
          } catch (e) {
            console.info('BiliLite', `season scroll failed: ${JSON.stringify(e)}`);
          }
        }, 150);
      }
    } catch (e) {
      this.errorMsg = `加载失败：${JSON.stringify(e)}`;
      this.loading = false;
    }
  }

  private currentPart(): VideoPart | null {
    if (this.partIndex < 0 || this.partIndex >= this.parts.length) {
      return null;
    }
    return this.parts[this.partIndex];
  }

  private hasNextPart(): boolean {
    return this.partIndex + 1 < this.parts.length;
  }

  private nextPartLabel(): string {
    const nextIndex: number = this.partIndex + 1;
    if (nextIndex >= this.parts.length) {
      return '';
    }
    const next: VideoPart = this.parts[nextIndex];
    const title: string = next.part.length > 0 ? next.part : (this.detail?.title ?? '');
    return `下一P · ${title}`;
  }

  private coverPic(): string {
    const detail: VideoDetail | null = this.detail;
    if (detail !== null && detail.pic.length > 0) {
      return detail.pic;
    }
    return this.routePic;
  }

  private playerTitle(): string {
    const part: VideoPart | null = this.currentPart();
    if (this.parts.length > 1 && part !== null) {
      const name: string = part.part.length > 0 ? part.part : (this.detail?.title ?? '');
      return `P${part.page} · ${name}`;
    }
    return this.detail?.title ?? (this.routeTitle.length > 0 ? this.routeTitle : '加载中...');
  }

  // 当前视频在合集里的位置：优先按 bvid 匹配
  private resolveSeasonIndex(season: UgcSeason | null): number {
    if (season === null) {
      return 0;
    }
    const target: string = this.bvid.toUpperCase();
    const found: number = season.episodes.findIndex((ep: SeasonEpisode): boolean => {
      return ep.bvid.toUpperCase() === target;
    });
    return found >= 0 ? found : 0;
  }

  private seasonSections(): SeasonSection[] {
    const season: UgcSeason | null = this.season;
    return season === null ? [] : season.sections;
  }

  private seasonTitleText(): string {
    const season: UgcSeason | null = this.season;
    return season === null ? '' : season.title;
  }

  private seasonTotal(): number {
    const season: UgcSeason | null = this.season;
    return season === null ? 0 : season.episodes.length;
  }

  private episodeNumber(index: number): string {
    const n: number = index + 1;
    return n < 10 ? `0${n}` : String(n);
  }

  // 分P 网格最大 4 行，行数随分P数量收缩，超出内部滚动
  private partGridHeight(): number {
    const rows: number = Math.ceil(this.parts.length / 2);
    const shown: number = Math.min(rows, PART_GRID_MAX_ROWS);
    return shown * PART_CARD_HEIGHT + (shown - 1) * PART_GRID_GAP;
  }

  // 合集展开后的展示行：分节标题和剧集合成一张扁平行列表，便于定高滚动
  private seasonRows(): SeasonDisplayRow[] {
    const sections: SeasonSection[] = this.seasonSections();
    const multi: boolean = sections.length > 1;
    const rows: SeasonDisplayRow[] = [];
    for (let i: number = 0; i < sections.length; i++) {
      const section: SeasonSection = sections[i];
      if (multi && section.title.length > 0) {
        rows.push({
          isHeader: true,
          key: `header_${i}_${section.title}`,
          text: section.title,
          label: '',
          duration: 0,
          episodeIndex: -1,
          rowHeight: SEASON_HEADER_HEIGHT
        });
      }
      for (let j: number = 0; j < section.episodes.length; j++) {
        const ep: SeasonEpisode = section.episodes[j];
        rows.push({
          isHeader: false,
          key: `ep_${ep.bvid}_${ep.cid}_${ep.index}`,
          text: ep.title,
          label: this.episodeNumber(ep.index),
          duration: ep.duration,
          episodeIndex: ep.index,
          rowHeight: SEASON_ROW_HEIGHT
        });
      }
    }
    return rows;
  }

  // 合集展开区域高度 = 内容高度，封顶 SEASON_LIST_MAX_HEIGHT
  private seasonExpandedHeight(): number {
    const rows: SeasonDisplayRow[] = this.seasonRows();
    let total: number = 0;
    for (let i: number = 0; i < rows.length; i++) {
      total += rows[i].rowHeight;
    }
    return Math.min(total, SEASON_LIST_MAX_HEIGHT);
  }

  private seasonCurrentRow(): number {
    const rows: SeasonDisplayRow[] = this.seasonRows();
    for (let i: number = 0; i < rows.length; i++) {
      if (!rows[i].isHeader && rows[i].episodeIndex === this.seasonIndex) {
        return i;
      }
    }
    return 0;
  }

  private togglePartExpanded(): void {
    this.partExpanded = !this.partExpanded;
    if (this.partExpanded) {
      setTimeout((): void => {
        try {
          this.partScroller.scrollToIndex(this.partIndex);
        } catch (e) {
          console.info('BiliLite', `part scroll failed: ${JSON.stringify(e)}`);
        }
      }, 80);
    }
  }

  private toggleSeasonExpanded(): void {
    this.seasonExpanded = !this.seasonExpanded;
    if (this.seasonExpanded) {
      setTimeout((): void => {
        try {
          this.seasonScroller.scrollToIndex(this.seasonCurrentRow());
        } catch (e) {
          console.info('BiliLite', `season scroll failed: ${JSON.stringify(e)}`);
        }
      }, 80);
    }
  }

  // 切换合集剧集：换 bvid 重新拉详情并起播（新剧集的多 P 从第一 P 开始）
  private selectSeasonEpisode(index: number): void {
    const season: UgcSeason | null = this.season;
    if (this.loading || season === null || index < 0 || index >= season.episodes.length) {
      return;
    }
    const ep: SeasonEpisode = season.episodes[index];
    if (ep.bvid.length === 0) {
      return;
    }
    if (index === this.seasonIndex && ep.bvid.toUpperCase() === this.bvid.toUpperCase()) {
      return;
    }
    // 换集/换分P前先保存当前进度
    this.saveProgress(false);
    this.reportCurrent(false);
    this.stopSpeedBoost();
    this.updateKeepScreenOn(false);
    this.lastHeartbeatSec = -1;
    this.fullscreenFitCrop = false;
    this.partIndex = 0;
    this.parts = [];
    this.seasonIndex = index;
    this.bvid = ep.bvid;
    this.routePic = ep.cover;
    this.routeTitle = ep.title;
    this.accessType = 0;
    this.releasePlayer();
    void this.proxy.stop();
    this.beginPlayFlow('season');
    void this.loadVideo(true);
  }

  // 切换分P：不重新请求视频详情，直接换 cid 重新起播
  private selectPart(index: number): void {
    if (this.loading || index === this.partIndex || index < 0 || index >= this.parts.length) {
      return;
    }
    this.saveProgress(false);
    this.reportCurrent(false);
    this.lastHeartbeatSec = -1;
    this.fullscreenFitCrop = false;
    const part: VideoPart = this.parts[index];
    this.partIndex = index;
    this.currentCid = part.cid;
    this.pendingResumeMs = PlaybackProgress.resumePosition(this.currentCid);
    this.applyPartDimensions(index);
    this.loadEpoch++;
    this.durationMs = 0;
    this.currentMs = 0;
    this.liveMs = 0;
    this.lastUiSyncAt = 0;
    this.lastProgressSaveAt = 0;
    this.dragging = false;
    this.isPlaying = false;
    this.completedFlag = false;
    this.errorMsg = '';
    this.clearHideTimer();
    this.releasePlayer();
    this.autoPlayOnPrepared = true;
    this.beginPlayFlow('part');
    void this.startFromQuality(0);
  }

  private async startFromQuality(index: number): Promise<void> {
    const stepAt: number = Date.now();
    const epoch: number = this.loadEpoch;
    if (this.detail === null || this.currentCid <= 0 || index >= QUALITY_LIST.length) {
      this.errorMsg = '播放失败：没有可用的清晰度';
      this.loading = false;
      return;
    }
    this.qualityIndex = index;
    this.mediaStarted = true;
    this.showCover = true;
    this.errorMsg = '';
    this.loading = true;
    this.showControls = true;
    this.clearHideTimer();
    this.media.setPreparing();
    // 首播链路并行：媒体会话初始化、停止旧代理、取播放地址、创建播放器同时进行
    const sessionTask: Promise<void> = this.ensureMediaSession();
    const stopTask: Promise<void> = this.proxy.stop();
    let playerPromise: Promise<media.AVPlayer> | null = null;
    try {
      const created: Promise<media.AVPlayer> = media.createAVPlayer();
      playerPromise = created;
      const referer: string = `https://www.bilibili.com/video/${this.bvid}`;
      const source: PlaySource = await getPlayUrl(this.bvid, this.currentCid, QUALITY_LIST[index]);
      if (epoch !== this.loadEpoch) {
        this.disposePlayerPromise(created);
        return;
      }
      CdnPicker.rememberSource(source.url, referer);
      const playUrl: string = CdnPicker.apply(source.url);
      await stopTask;
      const urlAt: number = Date.now();
      const localUrl: string = await this.proxy.start(playUrl, referer);
      if (epoch !== this.loadEpoch) {
        this.disposePlayerPromise(created);
        await this.proxy.stop();
        return;
      }
      await sessionTask;
      console.info('BiliLite',
        `[perf] playurl=${urlAt - stepAt}ms proxy=${Date.now() - urlAt}ms total=${this.playElapsed()}ms cdn=${CdnPicker.getSelectedHost()}${CdnPicker.getSelectedHost().length > 0 ? '' : '(default)'}`);
      await this.openStreamPlayer(localUrl, epoch, created);
    } catch (e) {
      if (playerPromise !== null) {
        this.disposePlayerPromise(playerPromise);
      }
      console.info('BiliLite', `quality ${QUALITY_LIST[index]} failed: ${JSON.stringify(e)}`);
      await this.proxy.stop();
      if (epoch === this.loadEpoch) {
        await this.startFromQuality(index + 1);
      }
    }
  }

  // 提前创建的播放器如果没被播放流程接管，需要主动释放
  private disposePlayerPromise(playerPromise: Promise<media.AVPlayer>): void {
    playerPromise.then((player: media.AVPlayer): void => {
      if (this.avPlayer === player) {
        return;
      }
      try {
        player.release();
      } catch (e) {
        console.info('BiliLite', `release pending player failed: ${JSON.stringify(e)}`);
      }
    }).catch((): void => {});
  }

  private async openStreamPlayer(
    localUrl: string,
    epoch: number,
    playerPromise: Promise<media.AVPlayer>
  ): Promise<void> {
    this.releasePlayer();
    const player: media.AVPlayer = await playerPromise;
    this.avPlayer = player;

    player.on('stateChange', (state: media.AVPlayerState, reason: media.StateChangeReason): void => {
      console.info('BiliLite', `player state=${state} reason=${reason}`);
      if (epoch !== this.loadEpoch) {
        return;
      }
      if (state === 'initialized') {
        console.info('BiliLite', `[perf] player initialized ${this.playElapsed()}ms`);
        this.playerInitialized = true;
        if (this.surfaceReady) {
          player.surfaceId = this.controller.getXComponentSurfaceId();
          player.prepare();
        }
      } else if (state === 'prepared') {
        console.info('BiliLite', `[perf] player prepared ${this.playElapsed()}ms`);
        this.completedFlag = false;
        this.applyVideoScaleType();
        const resumeMs: number = this.pendingResumeMs;
        this.pendingResumeMs = 0;
        if (resumeMs > 0) {
          this.currentMs = resumeMs;
          this.liveMs = resumeMs;
          this.lastUiSyncAt = Date.now();
          this.lastProgressSaveAt = Date.now();
          try {
            player.seek(resumeMs);
            this.showToast(`已恢复上次进度 ${formatDurationSec(Math.floor(resumeMs / 1000))}`);
          } catch (e) {
            console.info('BiliLite', `resume seek failed: ${JSON.stringify(e)}`);
            this.currentMs = 0;
            this.liveMs = 0;
          }
        }
        if (this.autoPlayOnPrepared) {
          // 保持加载遮罩直到真正进入播放，避免 seek/起播间隙先露出封面再切走
          player.play();
        } else {
          // 等待用户点击播放：收起加载遮罩展示封面，并同步媒体会话为暂停态
          this.loading = false;
          this.showControls = true;
          this.clearHideTimer();
          this.updateKeepScreenOn(false);
          this.media.setPaused(this.liveMs, true);
        }
      } else if (state === 'playing') {
        if (this.playFlowActive) {
          console.info('BiliLite', `[perf] player playing ${this.playElapsed()}ms`);
        }
        this.loading = false;
        this.isPlaying = true;
        this.showCover = false;
        this.completedFlag = false;
        this.errorMsg = '';
        this.updateKeepScreenOn(true);
        this.media.setPlaying(this.liveMs, true);
        void this.media.ensureBackgroundTask();
        if (this.showControls) {
          this.scheduleHide();
        }
      } else if (state === 'paused') {
        this.isPlaying = false;
        this.currentMs = this.liveMs;
        this.lastUiSyncAt = Date.now();
        this.showControls = true;
        this.clearHideTimer();
        this.updateKeepScreenOn(false);
        this.stopSpeedBoost();
        this.media.setPaused(this.liveMs, true);
        void this.media.stopBackgroundTask();
        this.saveProgress(false);
        this.reportCurrent(false);
      } else if (state === 'completed') {
        this.isPlaying = false;
        this.completedFlag = true;
        this.showControls = true;
        this.clearHideTimer();
        this.updateKeepScreenOn(false);
        this.stopSpeedBoost();
        if (this.durationMs > 0) {
          this.currentMs = this.durationMs;
          this.liveMs = this.durationMs;
        }
        this.media.setCompleted(this.liveMs);
        void this.media.stopBackgroundTask();
        this.saveProgress(true);
        this.reportFinished();
      }
    });

    player.on('speedDone', (speed: number): void => {
      console.info('BiliLite', `player speed=${speed}`);
    });

    player.on('videoSizeChange', (width: number, height: number): void => {
      console.info('BiliLite', `player videoSize=${width}x${height}`);
      if (epoch !== this.loadEpoch) {
        return;
      }
      // 元数据缺失尺寸时，以播放器解析出的真实画面尺寸兜底
      if (!this.metaDimensionKnown) {
        this.applyVideoDimensions(width, height);
      }
    });

    player.on('durationUpdate', (duration: number): void => {
      this.durationMs = duration;
      this.media.setDuration(duration);
    });

    player.on('timeUpdate', (time: number): void => {
      if (this.dragging) {
        return;
      }
      this.liveMs = time;
      const now: number = Date.now();
      // 进度 UI 按需刷新：控制栏隐藏时不更新状态，显示时 500ms 合并一次
      if (this.showControls && now - this.lastUiSyncAt >= UI_TIME_SYNC_INTERVAL_MS) {
        this.lastUiSyncAt = now;
        this.currentMs = time;
      }
      if (this.isPlaying) {
        this.media.setPlaying(time, false);
        this.reportPlaying(time);
        // 进度落盘降频到 15 秒，暂停/切 P/退页/播完时仍会立即保存
        if (now - this.lastProgressSaveAt >= PROGRESS_SAVE_INTERVAL_MS) {
          this.lastProgressSaveAt = now;
          this.saveProgress(false);
        }
      }
    });

    player.on('error', (err: BusinessError): void => {
      console.error('BiliLite', `player error: ${err.code} ${err.message}`);
      if (epoch === this.loadEpoch) {
        this.isPlaying = false;
        this.showControls = true;
        this.clearHideTimer();
        this.updateKeepScreenOn(false);
        this.stopSpeedBoost();
        this.media.setPaused(this.liveMs, true);
        void this.media.stopBackgroundTask();
        this.releasePlayer();
        void this.proxy.stop();
        // 画质降级/重试时从当前进度续播
        if (this.liveMs > 3000) {
          this.pendingResumeMs = this.liveMs;
        }
        void this.startFromQuality(this.qualityIndex + 1);
      }
    });

    player.on('startRenderFrame', (): void => {
      if (epoch !== this.loadEpoch) {
        return;
      }
      if (this.playFlowActive) {
        console.info('BiliLite', `[perf] first-frame ${Date.now() - this.playFlowStartAt}ms`);
        this.playFlowActive = false;
      }
    });

    player.url = localUrl;
  }

  // 封面待播状态下点击播放：此时才开始拉取播放地址并加载视频
  private startPlayback(): void {
    if (this.mediaStarted || this.loading || this.errorMsg.length > 0 || this.detail === null) {
      return;
    }
    this.autoPlayOnPrepared = true;
    this.showControls = true;
    this.clearHideTimer();
    this.beginPlayFlow('tap');
    void this.startFromQuality(0);
  }

  private togglePlay(): void {
    if (!this.mediaStarted) {
      this.startPlayback();
      return;
    }
    const player: media.AVPlayer | null = this.avPlayer;
    if (player === null) {
      return;
    }
    if (this.completedFlag) {
      this.completedFlag = false;
      this.currentMs = 0;
      this.liveMs = 0;
      player.seek(0);
      player.play();
      return;
    }
    if (this.isPlaying) {
      player.pause();
    } else {
      player.play();
    }
  }

  private seekTo(timeMs: number): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (player !== null) {
      this.currentMs = timeMs;
      this.liveMs = timeMs;
      this.lastUiSyncAt = Date.now();
      player.seek(timeMs);
      if (this.isPlaying) {
        this.media.setPlaying(timeMs, true);
      } else {
        this.media.setPaused(timeMs, true);
      }
      this.saveProgress(false);
      this.reportCurrent(true);
    }
  }

  private shownMs(): number {
    return this.dragging ? this.dragMs : this.currentMs;
  }

  @Builder
  partPicker() {
    Column() {
      Row() {
        Text('选集')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.text)
        Text(`共 ${this.parts.length} P`)
          .fontSize(11)
          .fontColor(this.sub)
          .margin({ left: 8 })
        Blank()
        Text(`正在播放 P${this.partIndex + 1}`)
          .fontSize(11)
          .fontColor(this.primary)
        Text(this.partExpanded ? '收起' : '展开')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.primary)
          .margin({ left: 10 })
      }
      .width('100%')
      .height(32)
      .alignItems(VerticalAlign.Center)
      .onClick((): void => {
        this.togglePartExpanded();
      })

      if (this.partExpanded) {
        Grid() {
          ForEach(this.parts, (part: VideoPart, index: number): void => {
            GridItem() {
              Column({ space: 3 }) {
                Row() {
                  Text(`P${part.page > 0 ? part.page : index + 1}`)
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(index === this.partIndex ? this.primary : this.sub)
                  Blank()
                  if (part.duration > 0) {
                    Text(formatDurationSec(part.duration))
                      .fontSize(10)
                      .fontColor(index === this.partIndex ? this.primary : this.sub)
                  }
                }
                .width('100%')

                Text(part.part.length > 0 ? part.part : `第 ${index + 1} 部分`)
                  .fontSize(12)
                  .fontWeight(index === this.partIndex ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(index === this.partIndex ? this.primary : this.text)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .width('100%')
              .height(PART_CARD_HEIGHT)
              .padding({ left: 10, right: 10, top: 6, bottom: 5 })
              .alignItems(HorizontalAlign.Start)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(index === this.partIndex ? this.soft : this.cardAlt)
              .borderRadius(12)
              .border({ width: index === this.partIndex ? 1 : 0, color: this.primary })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick((): void => {
                this.selectPart(index);
              })
            }
          }, (part: VideoPart, index: number): string => `${part.cid}_${index}`)
        }
        .columnsTemplate('1fr 1fr')
        .columnsGap(PART_GRID_GAP)
        .rowsGap(PART_GRID_GAP)
        .width('100%')
        .height(this.partGridHeight())
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .margin({ top: 10 })
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.card)
    .borderRadius(20)
    .border({ width: 1, color: this.thBorder })
  }

  @Builder
  seasonCard() {
    if (this.season !== null && this.seasonTotal() > 1) {
      Column() {
        Row() {
          Text('合集')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FF09100C')
            .padding({ left: 7, right: 7, top: 3, bottom: 3 })
            .backgroundColor(this.primary)
            .borderRadius(8)

          Text(this.seasonTitleText())
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ left: 8 })
            .layoutWeight(1)

          Text(`第 ${this.seasonIndex + 1}/${this.seasonTotal()} 集`)
            .fontSize(11)
            .fontColor(this.sub)
            .margin({ left: 8 })

          Text(this.seasonExpanded ? '收起' : '展开')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.primary)
            .margin({ left: 8 })
        }
        .width('100%')
        .height(32)
        .alignItems(VerticalAlign.Center)
        .onClick((): void => {
          this.toggleSeasonExpanded();
        })

        if (this.seasonExpanded) {
          // 固定最大高度，剧集再多也只在卡片内滚动
          List({ scroller: this.seasonScroller }) {
            ForEach(this.seasonRows(), (row: SeasonDisplayRow): void => {
              ListItem() {
                if (row.isHeader) {
                  Row({ space: 6 }) {
                    Row() {
                    }
                    .width(3)
                    .height(11)
                    .backgroundColor(this.primary)
                    .borderRadius(2)

                    Text(row.text)
                      .fontSize(11)
                      .fontColor(this.sub)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .height('100%')
                  .padding({ left: 2 })
                  .alignItems(VerticalAlign.Center)
                } else {
                  Row({ space: 8 }) {
                    Text(row.label)
                      .fontSize(11)
                      .fontWeight(row.episodeIndex === this.seasonIndex ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(row.episodeIndex === this.seasonIndex ? this.primary : this.sub)
                      .width(24)
                      .textAlign(TextAlign.Center)

                    Text(row.text)
                      .fontSize(12)
                      .fontWeight(row.episodeIndex === this.seasonIndex ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(row.episodeIndex === this.seasonIndex ? this.primary : this.text)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)

                    if (row.duration > 0) {
                      Text(formatDurationSec(row.duration))
                        .fontSize(10)
                        .fontColor(row.episodeIndex === this.seasonIndex ? this.primary : this.sub)
                    }
                  }
                  .width('100%')
                  .height(SEASON_ROW_HEIGHT - 4)
                  .padding({ left: 6, right: 10 })
                  .margin({ bottom: 4 })
                  .backgroundColor(row.episodeIndex === this.seasonIndex ? this.soft : '#00000000')
                  .borderRadius(10)
                  .border({ width: row.episodeIndex === this.seasonIndex ? 1 : 0, color: this.primary })
                  .alignItems(VerticalAlign.Center)
                  .onClick((): void => {
                    this.selectSeasonEpisode(row.episodeIndex);
                  })
                }
              }
              .width('100%')
              .height(row.rowHeight)
            }, (row: SeasonDisplayRow): string => row.key)
          }
          .width('100%')
          .height(this.seasonExpandedHeight())
          .margin({ top: 8 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
      .width('100%')
      .padding(12)
      .backgroundColor(this.card)
      .borderRadius(20)
      .border({ width: 1, color: this.thBorder })
    }
  }

  @Builder
  infoCard() {
    Column({ space: 10 }) {
      Text(this.detail?.title ?? '')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.text)
        .width('100%')
      if (this.accessType !== 0) {
        AccessBadge({ access: this.accessType, large: true })
      }
      Row({ space: 8 }) {
        Row({ space: 10 }) {
          if ((this.detail?.ownerFace ?? '').length > 0) {
            Image(imageThumb(this.detail?.ownerFace ?? '', 120, 120))
              .width(40)
              .height(40)
              .borderRadius(20)
              .objectFit(ImageFit.Cover)
              .backgroundColor(this.card)
          } else {
            Stack() {
              PersonIcon({ tint: this.sub, iconSize: 22 })
            }
            .width(40)
            .height(40)
            .borderRadius(20)
            .backgroundColor(this.card)
          }

          Column({ space: 3 }) {
            Text(this.detail?.ownerName ?? '')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.text)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text('查看 TA 的投稿')
              .fontSize(11)
              .fontColor(this.sub)
              .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          ChevronRightIcon({ tint: this.sub, iconSize: 15 })
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick((): void => {
          this.openOwnerPage();
        })

        Button(this.followBusy ? '处理中' : (this.followed ? '已关注' : '关注'), { type: ButtonType.Capsule })
          .height(34)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.followed ? this.sub : '#FF09100C')
          .backgroundColor(this.followed ? this.card : this.primary)
          .border({ width: 1, color: this.followed ? this.thBorder : Color.Transparent })
          .padding({ left: 14, right: 14 })
          .enabled(!this.followBusy)
          .opacity(this.followBusy ? 0.6 : 1)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick((): void => {
            void this.toggleFollow();
          })
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 9, bottom: 9 })
      .backgroundColor(this.cardAlt)
      .borderRadius(16)
      .alignItems(VerticalAlign.Center)

      Row({ space: 5 }) {
        if ((this.detail?.pubdate ?? 0) > 0) {
          ClockIcon({ tint: this.sub, iconSize: 13 })
          Text(`发布于 ${formatPublishDateTime(this.detail?.pubdate ?? 0)}`)
            .fontSize(12)
            .fontColor(this.sub)
          Text('·')
            .fontSize(12)
            .fontColor(this.sub)
        }
        Text(this.bvid)
          .fontSize(12)
          .fontColor(this.sub)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.card)
    .borderRadius(20)
    .border({ width: 1, color: this.thBorder })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  playerContent() {
    XComponent({
      id: 'bili_video_surface',
      type: 'surface',
      controller: this.controller
    })
      .width('100%')
      .height('100%')
      .backgroundColor('#FF000000')
      .onLoad((): void => {
        this.surfaceReady = true;
        if (this.playerInitialized && this.avPlayer !== null) {
          this.avPlayer.surfaceId = this.controller.getXComponentSurfaceId();
          this.avPlayer.prepare();
        }
      })

    if (this.showCover && this.coverPic().length > 0) {
      Image(imageThumb(this.coverPic(), 1280, 720))
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
        .interpolation(ImageInterpolation.High)
        .draggable(false)
        .hitTestBehavior(HitTestMode.None)
    }

    if (this.loading) {
      Column({ space: 10 }) {
        LoadingProgress()
          .width(40)
          .height(40)
          .color(this.primary)
        Text('连接中...')
          .fontSize(13)
          .fontColor('#FFFFFFFF')
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .backgroundColor('#99000000')
    } else if (this.errorMsg.length > 0) {
      Column({ space: 10 }) {
        Text(this.errorMsg)
          .fontSize(13)
          .fontColor('#FFFFFFFF')
          .textAlign(TextAlign.Center)
          .padding({ left: 16, right: 16 })
        Button('重试', { type: ButtonType.Capsule })
          .fontSize(13)
          .fontColor('#FF09100C')
          .backgroundColor(this.primary)
          .height(38)
          .padding({ left: 22, right: 22 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick((): void => {
            this.beginPlayFlow('retry');
            void this.loadVideo(true);
          })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .backgroundColor('#CC000000')
    } else {
      // 透明手势层：单击切换控制栏，双击播放/暂停，长按 3 倍速
      Column() {
      }
      .width('100%')
      .height('100%')
      .gesture(GestureGroup(GestureMode.Exclusive,
        LongPressGesture({ repeat: false, duration: 500 })
          .onAction((): void => {
            this.startSpeedBoost();
          })
          .onActionEnd((): void => {
            this.stopSpeedBoost();
          })
          .onActionCancel((): void => {
            this.stopSpeedBoost();
          }),
        TapGesture({ count: 2 })
          .onAction((): void => {
            this.onDoubleTapVideo();
          }),
        TapGesture({ count: 1 })
          .onAction((): void => {
            this.onVideoTap();
          })
      ))

      if (this.showControls) {
        Column() {
          if (this.fullscreen) {
            Row({ space: 10 }) {
              Stack() {
                ChevronLeftIcon({ tint: '#FFFFFFFF', iconSize: 24 })
              }
              .width(36)
              .height(36)
              .borderRadius(18)
              .backgroundColor('#66000000')
              .onClick((): void => {
                this.toggleFullscreen();
              })

              Text(this.playerTitle())
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFFFF')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: this.isVerticalVideo ? 44 : 12 })
            .hitTestBehavior(HitTestMode.None)
          }

          Column({ space: 14 }) {
            Stack() {
              SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                .fontSize(34)
                .fontColor(['#FFFFFFFF'])
            }
            .width(64)
            .height(64)
            .borderRadius(32)
            .backgroundColor('#80000000')
            .gesture(GestureGroup(GestureMode.Exclusive,
              LongPressGesture({ repeat: false, duration: 500 })
                .onAction((): void => {
                  this.startSpeedBoost();
                })
                .onActionEnd((): void => {
                  this.stopSpeedBoost();
                })
                .onActionCancel((): void => {
                  this.stopSpeedBoost();
                }),
              TapGesture({ count: 2 })
                .onAction((): void => {
                  this.onDoubleTapVideo();
                }),
              TapGesture({ count: 1 })
                .onAction((): void => {
                  this.togglePlay();
                })
            ))

            // 播完当前分P后给出“下一P”入口，方便连续观看
            if (this.completedFlag && this.hasNextPart()) {
              Text(this.nextPartLabel())
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FF09100C')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 240 })
                .padding({ left: 16, right: 16, top: 9, bottom: 9 })
                .backgroundColor(this.primary)
                .borderRadius(20)
                .onClick((): void => {
                  this.selectPart(this.partIndex + 1);
                })
            }
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .hitTestBehavior(HitTestMode.None)

          Column() {
            Row({ space: 6 }) {
              Text(this.formatTime(this.shownMs()))
                .fontSize(11)
                .fontColor('#E6FFFFFF')

              Slider({
                value: this.shownMs(),
                min: 0,
                max: this.durationMs > 0 ? this.durationMs : 1,
                step: 1
              })
                .layoutWeight(1)
                .selectedColor(this.primary)
                .blockColor('#FFFFFFFF')
                .trackColor('#4DFFFFFF')
                .onChange((value: number, mode: SliderChangeMode): void => {
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    this.dragging = true;
                    this.dragMs = value;
                  } else if (mode === SliderChangeMode.End) {
                    this.dragging = false;
                    this.seekTo(value);
                  } else if (mode === SliderChangeMode.Click) {
                    this.dragging = false;
                    this.seekTo(value);
                  }
                })

              Text(this.formatTime(this.durationMs))
                .fontSize(11)
                .fontColor('#E6FFFFFF')

              if (this.fullscreen) {
                Text(this.fullscreenFitCrop ? '适应' : '铺满')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFFFF')
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .backgroundColor(this.fullscreenFitCrop ? '#CC1DB954' : '#66000000')
                  .borderRadius(14)
                  .margin({ right: 6 })
                  .onClick((): void => {
                    this.toggleFullscreenFit();
                  })
              }

              Stack() {
                SymbolGlyph(this.fullscreen ?
                  $r('sys.symbol.arrow_up_left_and_arrow_down_right') : $r('sys.symbol.fullscreen'))
                  .fontSize(22)
                  .fontColor(['#FFFFFFFF'])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor('#66000000')
              .onClick((): void => {
                this.toggleFullscreen();
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding({ left: 12, right: 8, top: 26, bottom: 6 })
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: [['#00000000', 0.0], ['#80000000', 0.55], ['#CC000000', 1.0]]
          })
          .hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
      }

      if (this.speedBoost) {
        Column() {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.play_fill'))
              .fontSize(13)
              .fontColor(['#FFFFFFFF'])
            Text('3.0x 倍速播放中')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFFFF')
          }
          .padding({ left: 14, right: 16, top: 8, bottom: 8 })
          .backgroundColor('#B3000000')
          .borderRadius(18)
          .hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Start)
        .alignItems(HorizontalAlign.Center)
        .padding({ top: this.fullscreen ? (this.isVerticalVideo ? 96 : 58) : 14 })
        .hitTestBehavior(HitTestMode.None)
      }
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

  // 右上角禁止按钮：只负责拉黑当前 UP，不提供解除拉黑
  private async blockOwner(): Promise<void> {
    if (this.blockBusy) {
      return;
    }
    if (this.blocked) {
      this.showToast('已拉黑该 UP 主');
      return;
    }
    if (!Session.isLoggedIn) {
      this.showToast('请先登录后再拉黑');
      return;
    }
    const mid: number = this.detail?.ownerMid ?? 0;
    if (mid <= 0) {
      this.showToast('未获取到 UP 主信息');
      return;
    }
    this.blockBusy = true;
    try {
      await modifyRelation(String(mid), 5);
      await Blacklist.add(mid);
      this.blocked = true;
      this.showToast('已拉黑，搜索中不再显示 ta');
    } catch (e) {
      const err: Error = e as Error;
      const msg: string = err.message ?? '';
      this.showToast(`拉黑失败：${msg.length > 0 ? msg : '请稍后重试'}`);
    } finally {
      this.blockBusy = false;
    }
  }

  // 自绘禁止图标（圆环 + 斜杠），保证不依赖系统符号资源
  @Builder
  blockIcon(color: string) {
    Stack() {
      Circle()
        .width(19)
        .height(19)
        .fillOpacity(0)
        .stroke(color)
        .strokeWidth(2)
      Row()
        .width(17)
        .height(2)
        .borderRadius(1)
        .backgroundColor(color)
        .rotate({ angle: -45 })
    }
    .width(22)
    .height(22)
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
        .margin({ bottom: 88 })
    }
  }

  build() {
    if (this.fullscreen) {
      Stack() {
        this.playerContent()
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#FF000000')
    } else {
      Stack({ alignContent: Alignment.Bottom }) {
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

            Text(this.playerTitle())
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.text)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Stack() {
              if (this.blockBusy) {
                LoadingProgress()
                  .width(20)
                  .height(20)
                  .color(this.sub)
              } else {
                this.blockIcon(this.blocked ? this.sub : this.danger)
              }
            }
            .width(40)
            .height(40)
            .borderRadius(20)
            .backgroundColor(this.blocked ? this.cardAlt : this.card)
            .border({ width: 1, color: this.thBorder })
            .opacity(this.blockBusy ? 0.7 : 1)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick((): void => {
              void this.blockOwner();
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 + this.topInset, bottom: 10 })

          Stack() {
            this.playerContent()
          }
          .width('100%')
          .height(this.playerBoxHeight())
          .backgroundColor('#FF000000')

          Scroll() {
            Column({ space: 12 }) {
              this.seasonCard()
              if (this.parts.length > 1) {
                this.partPicker()
              }
              this.infoCard()
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 32 + this.bottomInset })
          }
          .width('100%')
          .layoutWeight(1)
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
        .width('100%')
        .height('100%')

        this.toastView()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.bg)
    }
  }
}
