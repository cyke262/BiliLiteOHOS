import { http } from '@kit.NetworkKit';
import { preferences } from '@kit.ArkData';
import { Session } from './Session';
import { getPlayUrl, PlaySource } from './BiliApi';

export interface CdnOption {
  host: string;
  name: string;
}

export interface CdnResult {
  host: string;
  name: string;
  ok: boolean;
  ms: number;
  speedKb: number;
  error: string;
}

// 国内主流视频 CDN 节点（与 BiliRoaming / PiliPlus 的 CDNService 列表一致）
export const CDN_OPTIONS: CdnOption[] = [
  { host: '', name: '原线路' },
  { host: 'upos-sz-mirrorali.bilivideo.com', name: '阿里云' },
  { host: 'upos-sz-mirroralib.bilivideo.com', name: '阿里云 B' },
  { host: 'upos-sz-mirroralio1.bilivideo.com', name: '阿里云 O1' },
  { host: 'upos-sz-mirrorcos.bilivideo.com', name: '腾讯云' },
  { host: 'upos-sz-mirrorcosb.bilivideo.com', name: '腾讯云 B' },
  { host: 'upos-sz-mirrorcoso1.bilivideo.com', name: '腾讯云 O1' },
  { host: 'upos-sz-mirrorhw.bilivideo.com', name: '华为云' },
  { host: 'upos-sz-mirrorhwb.bilivideo.com', name: '华为云 B' },
  { host: 'upos-sz-mirrorhwo1.bilivideo.com', name: '华为云 O1' },
  { host: 'upos-sz-mirror08c.bilivideo.com', name: '华为云 08c' },
  { host: 'upos-sz-mirror08h.bilivideo.com', name: '华为云 08h' },
  { host: 'upos-sz-mirror08ct.bilivideo.com', name: '华为云 08ct' },
  { host: 'upos-tf-all-hw.bilivideo.com', name: '华为云 TF' },
  { host: 'upos-tf-all-tx.bilivideo.com', name: '腾讯云 TF' }
];

const STORE_NAME: string = 'bililite_play';
const CDN_HOST_KEY: string = 'cdnHost';
const SAMPLE_BVID: string = 'BV1fK4y1t7hj';
const SAMPLE_CID: number = 196018899;
const PROBE_BYTES: number = 65536;
const PROBE_TIMEOUT_MS: number = 3500;
const CONNECT_TIMEOUT_MS: number = 2500;
const READ_TIMEOUT_MS: number = 3000;

function headerIgnoreCase(header: Record<string, string>, name: string): string {
  const lower: string = name.toLowerCase();
  const keys: string[] = Object.keys(header);
  for (let i: number = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === lower) {
      const value: string | undefined = header[keys[i]];
      return value !== undefined && value !== null ? String(value) : '';
    }
  }
  return '';
}

class CdnStore {
  private pref: preferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  private selectedHost: string = '';
  private sampleUrl: string = '';
  private sampleReferer: string = 'https://www.bilibili.com';
  private lastResults: CdnResult[] = [];
  private testPromise: Promise<CdnResult[]> | null = null;

  init(context: Context): Promise<void> {
    if (this.initPromise === null) {
      this.initPromise = this.load(context);
    }
    return this.initPromise;
  }

  private async load(context: Context): Promise<void> {
    try {
      this.pref = await preferences.getPreferences(context, STORE_NAME);
      const saved: string = this.pref.getSync(CDN_HOST_KEY, '') as string;
      this.selectedHost = this.isKnownHost(saved) ? saved : '';
    } catch (e) {
      console.info('BiliLite', `cdn pref load failed: ${JSON.stringify(e)}`);
    }
  }

  private isKnownHost(host: string): boolean {
    if (host.length === 0) {
      return true;
    }
    for (let i: number = 0; i < CDN_OPTIONS.length; i++) {
      if (CDN_OPTIONS[i].host === host) {
        return true;
      }
    }
    return false;
  }

  getSelectedHost(): string {
    return this.selectedHost;
  }

  getSelectedName(): string {
    for (let i: number = 0; i < CDN_OPTIONS.length; i++) {
      if (CDN_OPTIONS[i].host === this.selectedHost) {
        return CDN_OPTIONS[i].name;
      }
    }
    return '原线路';
  }

  async setSelectedHost(host: string): Promise<void> {
    if (!this.isKnownHost(host)) {
      return;
    }
    this.selectedHost = host;
    if (this.pref !== null) {
      try {
        await this.pref.put(CDN_HOST_KEY, host);
        await this.pref.flush();
      } catch (e) {
        console.info('BiliLite', `cdn pref save failed: ${JSON.stringify(e)}`);
      }
    }
  }

  // 用指定 host 重写视频地址：仅替换 upos-*.bilivideo.com 这类镜像地址，避免破坏 mcdn / 302 签名链接
  rewrite(url: string, host: string): string {
    if (host.length === 0) {
      return url;
    }
    const m: RegExpExecArray | null = /^https?:\/\/([^\/:?#]+)/i.exec(url);
    if (m === null) {
      return url;
    }
    const oldHost: string = m[1];
    if (oldHost === host) {
      return url;
    }
    if (!/^upos-[a-z0-9-]+\.bilivideo\.com$/i.test(oldHost)) {
      return url;
    }
    return `https://${host}` + url.substring(m[0].length);
  }

  // 应用用户选择的 CDN 线路；未选择时原样返回
  apply(url: string): string {
    if (this.selectedHost.length === 0) {
      return url;
    }
    return this.rewrite(url, this.selectedHost);
  }

  // 记住最近一次播放的原始地址，测速时优先用它
  rememberSource(url: string, referer: string): void {
    if (url.length > 0) {
      this.sampleUrl = url;
      this.sampleReferer = referer;
    }
  }

  getLastResults(): CdnResult[] {
    return this.lastResults;
  }

  speedTest(): Promise<CdnResult[]> {
    if (this.testPromise === null) {
      this.testPromise = this.runSpeedTest();
      this.testPromise.then((): void => {
        this.testPromise = null;
      }).catch((): void => {
        this.testPromise = null;
      });
    }
    return this.testPromise;
  }

  private async runSpeedTest(): Promise<CdnResult[]> {
    let url: string = this.sampleUrl;
    let referer: string = this.sampleReferer;
    if (url.length === 0) {
      const source: PlaySource = await getPlayUrl(SAMPLE_BVID, SAMPLE_CID, 32);
      url = source.url;
      referer = `https://www.bilibili.com/video/${SAMPLE_BVID}`;
    }
    const tasks: Promise<CdnResult>[] = [];
    for (let i: number = 0; i < CDN_OPTIONS.length; i++) {
      const opt: CdnOption = CDN_OPTIONS[i];
      const target: string = opt.host.length === 0 ? url : this.rewrite(url, opt.host);
      tasks.push(this.probe(target, opt, referer));
    }
    const results: CdnResult[] = await Promise.all(tasks);
    this.lastResults = results;
    const parts: string[] = [];
    for (let i: number = 0; i < results.length; i++) {
      const r: CdnResult = results[i];
      parts.push(`${r.name}=${r.ok ? `${r.ms}ms/${r.speedKb}KBps` : 'fail'}`);
    }
    console.info('BiliLite', `[perf] cdn test ${parts.join(' ')}`);
    return results;
  }

  private probe(url: string, opt: CdnOption, referer: string): Promise<CdnResult> {
    return new Promise<CdnResult>((resolve: (value: CdnResult) => void): void => {
      const req: http.HttpRequest = http.createHttp();
      const t0: number = Date.now();
      let settled: boolean = false;
      let firstDataAt: number = 0;
      let headersAt: number = 0;
      let bytes: number = 0;
      let badContent: boolean = false;
      let timer: number = -1;

      const finish = (ok: boolean, error: string): void => {
        if (settled) {
          return;
        }
        settled = true;
        if (timer >= 0) {
          clearTimeout(timer);
          timer = -1;
        }
        try {
          req.off('headersReceive');
          req.off('dataReceive');
          req.off('dataEnd');
        } catch (e) {
          // 已销毁时忽略
        }
        try {
          req.destroy();
        } catch (e) {
          // 已销毁时忽略
        }
        const endAt: number = Date.now();
        const firstAt: number = firstDataAt > 0 ? firstDataAt : headersAt;
        const ms: number = firstAt > 0 ? firstAt - t0 : endAt - t0;
        let speedKb: number = 0;
        if (ok && bytes > 0) {
          const windowMs: number = Math.max(1, endAt - (firstAt > 0 ? firstAt : t0));
          speedKb = Math.round(bytes / 1024 * 1000 / windowMs);
        }
        resolve({
          host: opt.host,
          name: opt.name,
          ok: ok && bytes > 0,
          ms: ms,
          speedKb: speedKb,
          error: error
        });
      };

      const header: Record<string, string> = Session.getHeaders(referer);
      header['Range'] = `bytes=0-${PROBE_BYTES - 1}`;
      header['Accept-Encoding'] = 'identity';

      req.on('headersReceive', (h: Object): void => {
        if (settled || headersAt > 0) {
          return;
        }
        headersAt = Date.now();
        const rec: Record<string, string> = h as Record<string, string>;
        const ct: string = headerIgnoreCase(rec, 'content-type').toLowerCase();
        const cr: string = headerIgnoreCase(rec, 'content-range');
        const isVideo: boolean = ct.startsWith('video/') || ct.startsWith('application/octet-stream');
        if (ct.length > 0 && !isVideo && cr.length === 0) {
          badContent = true;
          finish(false, '线路返回非视频内容');
        }
      });

      req.on('dataReceive', (data: ArrayBuffer): void => {
        if (settled || badContent) {
          return;
        }
        if (firstDataAt === 0) {
          firstDataAt = Date.now();
        }
        bytes += data.byteLength;
        if (bytes >= PROBE_BYTES) {
          finish(true, '');
        }
      });

      req.on('dataEnd', (): void => {
        if (settled) {
          return;
        }
        if (bytes > 0 && !badContent) {
          finish(true, '');
        } else {
          finish(false, '无数据返回');
        }
      });

      timer = setTimeout((): void => {
        if (settled) {
          return;
        }
        if (bytes > 0 && !badContent) {
          // 慢线路：已收到部分数据也视为可用，按实际字节估算速度
          finish(true, '');
        } else {
          finish(false, '连接超时');
        }
      }, PROBE_TIMEOUT_MS);

      try {
        req.requestInStream(url, {
          method: http.RequestMethod.GET,
          header: header,
          connectTimeout: CONNECT_TIMEOUT_MS,
          readTimeout: READ_TIMEOUT_MS,
          usingCache: false
        }).then((code: number): void => {
          if (settled) {
            return;
          }
          if (code >= 400) {
            finish(false, `HTTP ${code}`);
          }
        }).catch((err: Error): void => {
          if (!settled) {
            finish(false, err.message.length > 0 ? err.message : '请求失败');
          }
        });
      } catch (e) {
        finish(false, '请求发起失败');
      }
    });
  }
}

export const CdnPicker: CdnStore = new CdnStore();
