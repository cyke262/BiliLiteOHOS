import { preferences } from '@kit.ArkData';
import { getBlacklistMids } from './BiliApi';

const STORE_NAME: string = 'bililite_blacklist';
const REFRESH_INTERVAL_MS: number = 5 * 60 * 1000;
const RETRY_DELAY_MS: number = 20 * 1000;

// 账号黑名单（本地缓存优先）：
// 搜索过滤只读本地内存 Set，不等待网络；启动 / 登录 / 过期时在后台同步 B 站全量并写回本地
class BlacklistStore {
  private pref: preferences.Preferences | null = null;
  private ownerKey: string = '';
  private ownerLoaded: boolean = false;
  private midSet: Set<string> = new Set<string>();
  private lastRefreshAt: number = 0;
  private loading: Promise<void> | null = null;
  private loadingKey: string = '';
  private mutationVersion: number = 0;
  private revision: number = 0;
  private prefPromise: Promise<void> | null = null;

  private ensurePref(context: Context): Promise<void> {
    if (this.pref !== null) {
      return Promise.resolve();
    }
    if (this.prefPromise === null) {
      this.prefPromise = (async (): Promise<void> => {
        try {
          this.pref = await preferences.getPreferences(context, STORE_NAME);
        } catch (e) {
          console.info('BiliLite', `blacklist pref open failed: ${JSON.stringify(e)}`);
        } finally {
          this.prefPromise = null;
        }
      })();
    }
    return this.prefPromise;
  }

  // 切换账号时换用该账号自己缓存的名单，避免串号
  private switchOwner(key: string): void {
    if (this.ownerLoaded && this.ownerKey === key) {
      return;
    }
    this.ownerLoaded = true;
    this.ownerKey = key;
    this.midSet = new Set<string>();
    this.lastRefreshAt = 0;
    this.loading = null;
    this.loadingKey = '';
    if (this.pref === null || key.length === 0) {
      return;
    }
    try {
      const raw: string = this.pref.getSync(`mids_${key}`, '[]') as string;
      const arr: string[] = JSON.parse(raw) as string[];
      if (Array.isArray(arr)) {
        const set: Set<string> = new Set<string>();
        for (let i: number = 0; i < arr.length; i++) {
          set.add(arr[i]);
        }
        this.midSet = set;
      }
      const savedAt: number = this.pref.getSync(`at_${key}`, 0) as number;
      if (typeof savedAt === 'number' && savedAt > 0) {
        this.lastRefreshAt = savedAt;
      }
    } catch (e) {
      console.info('BiliLite', `blacklist cache read failed: ${JSON.stringify(e)}`);
    }
  }

  private async persist(key: string): Promise<void> {
    const pref: preferences.Preferences | null = this.pref;
    if (pref === null || key.length === 0) {
      return;
    }
    try {
      const arr: string[] = [];
      this.midSet.forEach((value: string): void => {
        arr.push(value);
      });
      await pref.put(`mids_${key}`, JSON.stringify(arr));
      await pref.put(`at_${key}`, this.lastRefreshAt);
      await pref.flush();
    } catch (e) {
      console.info('BiliLite', `blacklist persist failed: ${JSON.stringify(e)}`);
    }
  }

  private notifyChanged(): void {
    this.revision++;
    AppStorage.setOrCreate('blacklistVersion', this.revision);
  }

  private startRefresh(key: string): void {
    if (this.loading !== null && this.loadingKey === key) {
      return;
    }
    this.loadingKey = key;
    this.loading = this.refreshNow(key);
  }

  private async refreshNow(key: string): Promise<void> {
    const version: number = this.mutationVersion;
    try {
      const list: string[] = await getBlacklistMids();
      if (this.ownerKey !== key) {
        return;
      }
      if (this.mutationVersion !== version) {
        // 拉取期间用户手动拉黑 / 取消拉黑过，丢弃这次旧结果，稍后重试，避免覆盖本地改动
        this.lastRefreshAt = Date.now() - REFRESH_INTERVAL_MS + RETRY_DELAY_MS;
        return;
      }
      const set: Set<string> = new Set<string>();
      for (let i: number = 0; i < list.length; i++) {
        set.add(list[i]);
      }
      this.midSet = set;
      this.lastRefreshAt = Date.now();
      await this.persist(key);
      console.info('BiliLite', `blacklist refreshed count=${set.size}`);
      this.notifyChanged();
    } catch (e) {
      console.info('BiliLite', `blacklist refresh failed: ${JSON.stringify(e)}`);
      if (this.ownerKey === key) {
        // 拉取失败时保留本地缓存，20 秒后再允许重试
        this.lastRefreshAt = Date.now() - REFRESH_INTERVAL_MS + RETRY_DELAY_MS;
      }
    } finally {
      if (this.loadingKey === key) {
        this.loading = null;
        this.loadingKey = '';
      }
    }
  }

  // 读取本地缓存（很快，不访问网络）；缓存缺失或过期时在后台刷新
  async prepare(context: Context, userMid: string, loggedIn: boolean, force: boolean = false): Promise<void> {
    try {
      await this.ensurePref(context);
      const key: string = loggedIn ? (userMid.length > 0 ? userMid : 'current') : '';
      this.switchOwner(key);
      if (key.length === 0) {
        return;
      }
      const fresh: boolean = this.lastRefreshAt > 0 && Date.now() - this.lastRefreshAt < REFRESH_INTERVAL_MS;
      if (!force && fresh) {
        return;
      }
      this.startRefresh(key);
    } catch (e) {
      console.info('BiliLite', `blacklist prepare failed: ${JSON.stringify(e)}`);
    }
  }

  // 页内拉黑成功后写入本地缓存并立即生效
  async add(mid: number | string): Promise<void> {
    const key: string = String(mid);
    if (key.length === 0 || key === '0' || this.midSet.has(key)) {
      return;
    }
    this.midSet.add(key);
    this.mutationVersion++;
    if (this.ownerKey.length > 0) {
      await this.persist(this.ownerKey);
    }
    this.notifyChanged();
  }

  // 取消拉黑成功后从本地缓存移除并立即生效
  async remove(mid: number | string): Promise<void> {
    const key: string = String(mid);
    if (!this.midSet.delete(key)) {
      return;
    }
    this.mutationVersion++;
    if (this.ownerKey.length > 0) {
      await this.persist(this.ownerKey);
    }
    this.notifyChanged();
  }

  contains(mid: number | string): boolean {
    const key: string = String(mid);
    if (key.length === 0 || key === '0') {
      return false;
    }
    return this.midSet.has(key);
  }

  count(): number {
    return this.midSet.size;
  }
}

export const Blacklist: BlacklistStore = new BlacklistStore();
