import { preferences } from '@kit.ArkData';

const STORE_NAME: string = 'bililite_progress';
const RECORDS_KEY: string = 'records';
const MAX_RECORDS: number = 300;
// 少于 3 秒不记进度，避免刚点开就留下一个无意义的断点
const MIN_RESUME_MS: number = 3000;
// 距离结尾不足 3 秒视为已看完，不再恢复
const END_MARGIN_MS: number = 3000;
const FLUSH_DELAY_MS: number = 1500;

export interface ProgressEntry {
  bvid: string;
  cid: number;
  pos: number;
  dur: number;
  at: number;
}

// 本地观看进度：按 cid（分P 唯一）记录，内存即时更新，落盘延迟合并
class PlaybackProgressStore {
  private pref: preferences.Preferences | null = null;
  private entries: ProgressEntry[] = [];
  private initPromise: Promise<void> | null = null;
  private dirty: boolean = false;
  private flushTimer: number = -1;

  init(context: Context): Promise<void> {
    if (this.initPromise === null) {
      this.initPromise = this.load(context);
    }
    return this.initPromise;
  }

  private async load(context: Context): Promise<void> {
    try {
      this.pref = await preferences.getPreferences(context, STORE_NAME);
      const raw: string = this.pref.getSync(RECORDS_KEY, '[]') as string;
      const arr: ProgressEntry[] = JSON.parse(raw) as ProgressEntry[];
      if (Array.isArray(arr)) {
        this.entries = arr;
      }
    } catch (e) {
      console.info('BiliLite', `progress load failed: ${JSON.stringify(e)}`);
      this.entries = [];
    }
  }

  private find(cid: number): ProgressEntry | null {
    for (let i: number = 0; i < this.entries.length; i++) {
      if (this.entries[i].cid === cid) {
        return this.entries[i];
      }
    }
    return null;
  }

  // 可恢复的毫秒位置；没有记录、太短或已到结尾返回 0
  resumePosition(cid: number): number {
    const entry: ProgressEntry | null = this.find(cid);
    if (entry === null) {
      return 0;
    }
    if (entry.pos < MIN_RESUME_MS) {
      return 0;
    }
    if (entry.dur > 0 && entry.pos >= entry.dur - END_MARGIN_MS) {
      return 0;
    }
    return entry.pos;
  }

  // 上次看到该视频的进度（用于点开视频时直接定位到上次的分P）
  lastEntryForBvid(bvid: string): ProgressEntry | null {
    const target: string = bvid.toUpperCase();
    let latest: ProgressEntry | null = null;
    for (let i: number = 0; i < this.entries.length; i++) {
      const e: ProgressEntry = this.entries[i];
      if (e.bvid.toUpperCase() !== target) {
        continue;
      }
      if (e.pos < MIN_RESUME_MS) {
        continue;
      }
      if (e.dur > 0 && e.pos >= e.dur - END_MARGIN_MS) {
        continue;
      }
      if (latest === null || e.at > latest.at) {
        latest = e;
      }
    }
    return latest;
  }

  save(bvid: string, cid: number, posMs: number, durMs: number, finished: boolean): void {
    if (bvid.length === 0 || cid <= 0) {
      return;
    }
    const pos: number = Math.max(0, Math.floor(posMs));
    const dur: number = Math.max(0, Math.floor(durMs));
    const idx: number = this.entries.findIndex((e: ProgressEntry): boolean => e.cid === cid);
    // 看完或接近结尾：清掉断点，下次从头开始
    if (finished || (dur > 0 && pos >= dur - END_MARGIN_MS)) {
      if (idx >= 0) {
        this.entries.splice(idx, 1);
        this.markDirty();
      }
      return;
    }
    if (pos < MIN_RESUME_MS) {
      return;
    }
    const entry: ProgressEntry = {
      bvid: bvid,
      cid: cid,
      pos: pos,
      dur: dur,
      at: Date.now()
    };
    if (idx >= 0) {
      this.entries[idx] = entry;
    } else {
      this.entries.push(entry);
    }
    if (this.entries.length > MAX_RECORDS) {
      // 超出上限时丢弃最久未观看的记录
      this.entries.sort((a: ProgressEntry, b: ProgressEntry): number => a.at - b.at);
      this.entries = this.entries.slice(this.entries.length - MAX_RECORDS);
    }
    this.markDirty();
  }

  private markDirty(): void {
    this.dirty = true;
    if (this.flushTimer >= 0) {
      return;
    }
    this.flushTimer = setTimeout((): void => {
      this.flushTimer = -1;
      void this.flush();
    }, FLUSH_DELAY_MS);
  }

  async flush(): Promise<void> {
    if (!this.dirty || this.pref === null) {
      return;
    }
    this.dirty = false;
    try {
      await this.pref.put(RECORDS_KEY, JSON.stringify(this.entries));
      await this.pref.flush();
    } catch (e) {
      this.dirty = true;
      console.info('BiliLite', `progress flush failed: ${JSON.stringify(e)}`);
    }
  }
}

export const PlaybackProgress: PlaybackProgressStore = new PlaybackProgressStore();
