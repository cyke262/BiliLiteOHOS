import { preferences } from '@kit.ArkData';

const STORE_NAME: string = 'bililite_session';

export class LoginUser {
  name: string = '';
  mid: string = '';
  face: string = '';
}

class SessionStore {
  private pref: preferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  cookie: string = '';
  buvid3: string = '';
  buvid4: string = '';
  user: LoginUser = new LoginUser();

  init(context: Context): Promise<void> {
    if (this.initPromise === null) {
      this.initPromise = this.load(context);
    }
    return this.initPromise;
  }

  private async load(context: Context): Promise<void> {
    this.pref = await preferences.getPreferences(context, STORE_NAME);
    this.cookie = this.pref.getSync('cookie', '') as string;
    this.buvid3 = this.pref.getSync('buvid3', '') as string;
    this.buvid4 = this.pref.getSync('buvid4', '') as string;
    this.user.name = this.pref.getSync('userName', '') as string;
    this.user.mid = this.pref.getSync('userMid', '') as string;
    this.user.face = this.pref.getSync('userFace', '') as string;
  }

  get isLoggedIn(): boolean {
    return this.cookie.includes('SESSDATA=');
  }

  // 从 Cookie 里提取 bili_jct，作为写操作（如观看进度心跳）的 csrf 参数
  get csrf(): string {
    const parts: string[] = this.cookie.split(';');
    for (let i: number = 0; i < parts.length; i++) {
      const item: string = parts[i].trim();
      if (item.startsWith('bili_jct=')) {
        return item.substring(9).trim();
      }
    }
    return '';
  }

  async saveCookie(cookie: string): Promise<void> {
    let normalized: string = cookie.trim();
    if (normalized.startsWith('Cookie:')) {
      normalized = normalized.substring(7).trim();
    }
    this.cookie = normalized;
    if (this.pref !== null) {
      await this.pref.put('cookie', normalized);
      await this.pref.flush();
    }
  }

  async saveBuvid(buvid3: string, buvid4: string): Promise<void> {
    if (this.buvid3 === buvid3 && this.buvid4 === buvid4) {
      return;
    }
    this.buvid3 = buvid3;
    this.buvid4 = buvid4;
    if (this.pref !== null) {
      await this.pref.put('buvid3', buvid3);
      await this.pref.put('buvid4', buvid4);
      await this.pref.flush();
    }
  }

  async saveUser(name: string, mid: string, face: string): Promise<void> {
    if (this.user.name === name && this.user.mid === mid && this.user.face === face) {
      return;
    }
    this.user.name = name;
    this.user.mid = mid;
    this.user.face = face;
    if (this.pref !== null) {
      await this.pref.put('userName', name);
      await this.pref.put('userMid', mid);
      await this.pref.put('userFace', face);
      await this.pref.flush();
    }
    AppStorage.setOrCreate('sessionVersion', Date.now());
  }

  async logout(): Promise<void> {
    await this.saveCookie('');
    await this.saveUser('', '', '');
  }

  getCookieHeader(): string {
    const parts: string[] = [];
    if (this.buvid3.length > 0) {
      parts.push(`buvid3=${this.buvid3}`);
    }
    if (this.buvid4.length > 0) {
      parts.push(`buvid4=${this.buvid4}`);
    }
    if (this.cookie.length > 0) {
      parts.push(this.cookie);
    }
    return parts.join('; ');
  }

  getHeaders(referer: string): Record<string, string> {
    const header: Record<string, string> = {
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
      'Referer': referer,
      'Origin': 'https://www.bilibili.com'
    };
    const cookie: string = this.getCookieHeader();
    if (cookie.length > 0) {
      header['Cookie'] = cookie;
    }
    return header;
  }
}

export const Session: SessionStore = new SessionStore();
