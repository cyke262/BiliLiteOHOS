import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import Want from '@ohos.app.ability.Want';
import { BusinessError } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';
import { Session } from './Session';
import { PlaySettings } from './PlaySettings';
import { imageThumb } from './ImageUrl';

export class MediaSession {
  private ctx: common.UIAbilityContext | null = null;
  private session: avSession.AVSession | null = null;
  private want: WantAgent | null = null;
  private taskRunning: boolean = false;
  private released: boolean = false;

  private assetId: string = '';
  private title: string = '';
  private artist: string = '';
  private coverUrl: string = '';
  private coverPm: image.PixelMap | null = null;
  private durationMs: number = 0;

  private playState: avSession.PlaybackState = avSession.PlaybackState.PLAYBACK_STATE_INITIAL;
  private positionMs: number = 0;
  private lastPushAt: number = 0;
  private coverEpoch: number = 0;

  private onPlay: () => void = (): void => {};
  private onPause: () => void = (): void => {};
  private onSeek: (timeMs: number) => void = (): void => {};
  private onStop: () => void = (): void => {};

  async init(
    ctx: common.UIAbilityContext,
    assetId: string,
    title: string,
    artist: string,
    durationMs: number,
    coverUrl: string,
    onPlay: () => void,
    onPause: () => void,
    onSeek: (timeMs: number) => void,
    onStop: () => void
  ): Promise<void> {
    this.ctx = ctx;
    const coverChanged: boolean = this.coverUrl !== coverUrl;
    this.assetId = assetId;
    this.title = title;
    this.artist = artist;
    this.durationMs = durationMs;
    this.coverUrl = coverUrl;
    this.onPlay = onPlay;
    this.onPause = onPause;
    this.onSeek = onSeek;
    this.onStop = onStop;

    if (this.session !== null) {
      // 切换合集剧集：封面换成新视频的，避免播控卡片还挂着上一集的封面
      if (coverChanged) {
        this.coverPm = null;
        if (coverUrl.length > 0) {
          this.loadCover(coverUrl);
        }
      }
      await this.applyMetadata();
      this.pushState(true);
      return;
    }

    if (this.released) {
      return;
    }
    try {
      this.want = await this.buildWantAgent(ctx);
    } catch (e) {
      console.info('BiliLite', `build wantAgent failed: ${JSON.stringify(e)}`);
    }
    try {
      const session: avSession.AVSession = await avSession.createAVSession(ctx, 'BiliLite', 'audio');
      if (this.released) {
        await session.destroy();
        return;
      }
      this.session = session;
      session.on('play', (): void => {
        this.onPlay();
      });
      session.on('pause', (): void => {
        this.onPause();
      });
      session.on('stop', (): void => {
        this.onStop();
      });
      session.on('seek', (timeMs: number): void => {
        this.onSeek(timeMs);
      });
      if (this.want !== null) {
        try {
          await session.setLaunchAbility(this.want);
        } catch (e) {
          console.info('BiliLite', `setLaunchAbility failed: ${JSON.stringify(e)}`);
        }
      }
      await this.applyMetadata();
      await session.activate();
      if (this.released) {
        this.session = null;
        try {
          await session.deactivate();
          await session.destroy();
        } catch (e) {
          console.info('BiliLite', `destroy released session failed: ${JSON.stringify(e)}`);
        }
        return;
      }
      console.info('BiliLite', 'avsession activated');
      // 初始化期间可能已更新过准备/播放状态，激活后补发当前状态
      this.pushState(true);
    } catch (e) {
      console.info('BiliLite', `avsession init failed: ${JSON.stringify(e)}`);
      this.session = null;
    }
    if (this.session !== null && !this.released && coverUrl.length > 0) {
      this.loadCover(coverUrl);
    }
  }

  private async buildWantAgent(ctx: common.UIAbilityContext): Promise<WantAgent> {
    const info: wantAgent.WantAgentInfo = {
      wants: [
        {
          bundleName: ctx.abilityInfo.bundleName,
          abilityName: ctx.abilityInfo.name
        } as Want
      ],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    return await wantAgent.getWantAgent(info);
  }

  private async applyMetadata(): Promise<void> {
    const session: avSession.AVSession | null = this.session;
    if (session === null) {
      return;
    }
    const meta: avSession.AVMetadata = {
      assetId: this.assetId,
      title: this.title,
      artist: this.artist,
      duration: this.durationMs
    };
    if (this.coverPm !== null) {
      meta.mediaImage = this.coverPm;
    }
    try {
      await session.setAVMetadata(meta);
    } catch (e) {
      console.info('BiliLite', `setAVMetadata failed: ${JSON.stringify(e)}`);
    }
  }

  private loadCover(url: string): void {
    const epoch: number = ++this.coverEpoch;
    const run = async (): Promise<void> => {
      const req: http.HttpRequest = http.createHttp();
      try {
        const resp: http.HttpResponse = await req.request(imageThumb(url, 480, 270), {
          method: http.RequestMethod.GET,
          header: Session.getHeaders('https://www.bilibili.com'),
          expectDataType: http.HttpDataType.ARRAY_BUFFER,
          connectTimeout: 8000,
          readTimeout: 8000
        });
        if (epoch !== this.coverEpoch || this.released || this.session === null) {
          return;
        }
        if (resp.responseCode !== 200 || !(resp.result instanceof ArrayBuffer)) {
          console.info('BiliLite', `cover http ${resp.responseCode}`);
          return;
        }
        const buf: ArrayBuffer = resp.result as ArrayBuffer;
        const source: image.ImageSource = image.createImageSource(buf);
        try {
          const pm: image.PixelMap = await source.createPixelMap();
          if (epoch !== this.coverEpoch || this.released || this.session === null) {
            return;
          }
          this.coverPm = pm;
          await this.applyMetadata();
        } finally {
          await source.release();
        }
      } catch (e) {
        console.info('BiliLite', `cover load failed: ${JSON.stringify(e)}`);
      } finally {
        req.destroy();
      }
    };
    void run();
  }

  private pushState(force: boolean): void {
    const session: avSession.AVSession | null = this.session;
    if (session === null) {
      return;
    }
    const now: number = Date.now();
    if (!force && now - this.lastPushAt < 900) {
      return;
    }
    this.lastPushAt = now;
    const state: avSession.AVPlaybackState = {
      state: this.playState,
      speed: 1.0,
      position: {
        elapsedTime: this.positionMs,
        updateTime: now
      },
      duration: this.durationMs
    };
    session.setAVPlaybackState(state).catch((err: BusinessError): void => {
      console.info('BiliLite', `setAVPlaybackState failed: ${err.code} ${err.message}`);
    });
  }

  setPreparing(): void {
    this.playState = avSession.PlaybackState.PLAYBACK_STATE_PREPARE;
    this.positionMs = 0;
    this.pushState(true);
  }

  setPlaying(positionMs: number, force: boolean = true): void {
    this.playState = avSession.PlaybackState.PLAYBACK_STATE_PLAY;
    this.positionMs = positionMs;
    this.pushState(force);
  }

  setPaused(positionMs: number, force: boolean = true): void {
    this.playState = avSession.PlaybackState.PLAYBACK_STATE_PAUSE;
    this.positionMs = positionMs;
    this.pushState(force);
  }

  setCompleted(positionMs: number): void {
    this.playState = avSession.PlaybackState.PLAYBACK_STATE_COMPLETED;
    this.positionMs = positionMs;
    this.pushState(true);
  }

  setDuration(durationMs: number): void {
    if (durationMs <= 0 || Math.abs(durationMs - this.durationMs) < 500) {
      return;
    }
    this.durationMs = durationMs;
    void this.applyMetadata();
    this.pushState(true);
  }

  async ensureBackgroundTask(): Promise<void> {
    if (this.taskRunning || this.ctx === null || this.want === null) {
      return;
    }
    if (!PlaySettings.isBackgroundPlayEnabled()) {
      return;
    }
    try {
      await backgroundTaskManager.startBackgroundRunning(
        this.ctx, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, this.want);
      this.taskRunning = true;
      console.info('BiliLite', 'background task started');
    } catch (e) {
      console.info('BiliLite', `start background task failed: ${JSON.stringify(e)}`);
    }
  }

  async stopBackgroundTask(): Promise<void> {
    if (!this.taskRunning || this.ctx === null) {
      return;
    }
    this.taskRunning = false;
    try {
      await backgroundTaskManager.stopBackgroundRunning(this.ctx);
      console.info('BiliLite', 'background task stopped');
    } catch (e) {
      console.info('BiliLite', `stop background task failed: ${JSON.stringify(e)}`);
    }
  }

  async release(): Promise<void> {
    this.released = true;
    this.coverEpoch++;
    await this.stopBackgroundTask();
    const session: avSession.AVSession | null = this.session;
    this.session = null;
    if (session !== null) {
      try {
        await session.deactivate();
      } catch (e) {
        console.info('BiliLite', `avsession deactivate failed: ${JSON.stringify(e)}`);
      }
      try {
        await session.destroy();
      } catch (e) {
        console.info('BiliLite', `avsession destroy failed: ${JSON.stringify(e)}`);
      }
    }
    this.want = null;
    this.coverPm = null;
    this.playState = avSession.PlaybackState.PLAYBACK_STATE_INITIAL;
    this.positionMs = 0;
    this.lastPushAt = 0;
  }
}
