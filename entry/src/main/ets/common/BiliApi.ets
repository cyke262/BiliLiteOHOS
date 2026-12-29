import { http } from '@kit.NetworkKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { Session } from './Session';
import { formatDurationSec } from './Formatters';

const MIXIN_KEY_ENC_TAB: number[] = [
  46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35, 27, 43, 5, 49,
  33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13, 37, 48, 7, 16, 24, 55, 40, 61,
  26, 17, 0, 1, 60, 51, 30, 4, 22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36,
  20, 34, 44, 52
];

let cachedMixinKey: string = '';
// 并发去重与短期缓存：避免启动阶段重复请求 /spi、/nav 和重复校验登录态
let buvidPromise: Promise<void> | null = null;
let mixinKeyPromise: Promise<string> | null = null;
let navInFlight: Promise<NavResp> | null = null;
let navInFlightCookie: string = '';
let navCachedBody: NavResp | null = null;
let navCachedCookie: string = '';
let navCachedAt: number = 0;
let loginCheckInFlight: Promise<boolean> | null = null;
let loginCheckCookie: string = '';
let loginCheckedCookie: string = '';
let loginCheckedAt: number = 0;
let loginCheckedResult: boolean = false;
const LOGIN_CHECK_TTL_MS: number = 5 * 60 * 1000;
const NAV_CACHE_TTL_MS: number = 60 * 1000;

export enum VideoAccess {
  None = 0,
  Charging = 1,
  Member = 2,
  Paid = 3
}

interface AccessBadgeRaw {
  text?: string;
}

interface AccessRightsRaw {
  pay?: number;
  ugc_pay?: number;
  arc_pay?: number;
}

interface AccessFields {
  is_upower_exclusive?: boolean;
  is_charging_arc?: boolean;
  is_chargeable_season?: boolean;
  is_pay?: number | boolean;
  is_charge_video?: number;
  badgepay?: boolean;
  badge?: AccessBadgeRaw | string | null;
  rights?: AccessRightsRaw | null;
}

// 按接口返回的权益字段归类：充电专属 > 大会员专享 > 付费视频
export function classifyAccess(raw: AccessFields): number {
  const badge: AccessBadgeRaw | string | null = raw.badge ?? null;
  const badgeText: string = typeof badge === 'string' ? badge : (badge?.text ?? '');
  if (raw.is_upower_exclusive === true || raw.is_charging_arc === true ||
    raw.is_charge_video === 1 || badgeText.includes('充电')) {
    return VideoAccess.Charging;
  }
  const rights: AccessRightsRaw | null = raw.rights ?? null;
  if (rights?.pay === 1 || badgeText.includes('大会员') || badgeText.includes('会员')) {
    return VideoAccess.Member;
  }
  if (rights?.ugc_pay === 1 || rights?.arc_pay === 1 ||
    raw.is_pay === 1 || raw.is_pay === true ||
    raw.is_chargeable_season === true || raw.badgepay === true || badgeText.includes('付费')) {
    return VideoAccess.Paid;
  }
  return VideoAccess.None;
}

export interface VideoItem {
  bvid: string;
  title: string;
  pic: string;
  author: string;
  mid: number;
  duration: string;
  play: number;
  pubdate: number;
  description: string;
  access: number;
}

export interface UpUser {
  mid: string;
  name: string;
  face: string;
  sign: string;
  fans: number;
  videos: number;
  verify: string;
}

export interface VideoPart {
  cid: number;
  page: number;
  part: string;
  duration: number;
  width: number;
  height: number;
}

export interface SeasonEpisode {
  index: number;
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  duration: number;
}

export interface SeasonSection {
  title: string;
  episodes: SeasonEpisode[];
}

export interface UgcSeason {
  id: number;
  title: string;
  cover: string;
  mid: number;
  intro: string;
  epCount: number;
  sections: SeasonSection[];
  episodes: SeasonEpisode[];
}

export interface VideoDetail {
  aid: number;
  bvid: string;
  cid: number;
  title: string;
  pic: string;
  ownerName: string;
  ownerFace: string;
  ownerMid: number;
  duration: number;
  pubdate: number;
  desc: string;
  width: number;
  height: number;
  parts: VideoPart[];
  season: UgcSeason | null;
  access: number;
}

export interface PlaySource {
  url: string;
  size: number;
  quality: number;
  format: string;
}

interface VideoSize {
  width: number;
  height: number;
}

interface BaseResp {
  code: number;
  message?: string;
}

interface WbiImg {
  img_url?: string;
  sub_url?: string;
}

interface NavData {
  isLogin?: boolean;
  uname?: string;
  mid?: number;
  face?: string;
  wbi_img?: WbiImg;
}

interface NavResp extends BaseResp {
  data?: NavData;
}

interface SpiData {
  b_3?: string;
  b_4?: string;
}

interface SpiResp extends BaseResp {
  data?: SpiData;
}

interface SearchResultItem extends AccessFields {
  bvid?: string;
  title?: string;
  pic?: string;
  author?: string;
  mid?: number;
  duration?: string;
  play?: number;
  pubdate?: number;
  description?: string;
}

interface SearchData {
  result?: SearchResultItem[];
}

interface SearchResp extends BaseResp {
  data?: SearchData;
}

interface SearchUserRaw {
  mid?: number;
  uname?: string;
  usign?: string;
  fans?: number;
  videos?: number;
  upic?: string;
  level?: number;
  official_verify?: OfficialVerifyRaw | null;
}

interface OfficialVerifyRaw {
  type?: number;
  desc?: string;
}

interface SearchUserData {
  result?: SearchUserRaw[] | null;
}

interface SearchUserResp extends BaseResp {
  data?: SearchUserData | null;
}

interface BlackRawItem {
  mid?: number;
  uname?: string;
  face?: string;
}

interface BlackRawData {
  list?: BlackRawItem[] | null;
  total?: number;
}

interface BlackResp extends BaseResp {
  data?: BlackRawData | null;
}

interface ViewOwner {
  mid?: number;
  name?: string;
  face?: string;
}

interface ViewDimensionRaw {
  width?: number;
  height?: number;
  rotate?: number;
}

interface ViewPageRaw {
  cid?: number;
  page?: number;
  part?: string;
  duration?: number;
  dimension?: ViewDimensionRaw | null;
}

interface ViewSeasonArcRaw {
  pic?: string;
  title?: string;
  duration?: number;
}

interface ViewSeasonPageRaw {
  cid?: number;
  part?: string;
  duration?: number;
}

interface ViewSeasonEpisodeRaw {
  aid?: number;
  cid?: number;
  bvid?: string;
  title?: string;
  arc?: ViewSeasonArcRaw | null;
  page?: ViewSeasonPageRaw | null;
}

interface ViewSeasonSectionRaw {
  title?: string;
  episodes?: ViewSeasonEpisodeRaw[] | null;
}

interface ViewUgcSeasonRaw {
  id?: number;
  title?: string;
  cover?: string;
  mid?: number;
  intro?: string;
  ep_count?: number;
  sections?: ViewSeasonSectionRaw[] | null;
}

interface ViewData extends AccessFields {
  aid?: number;
  bvid?: string;
  cid?: number;
  title?: string;
  pic?: string;
  owner?: ViewOwner;
  duration?: number;
  pubdate?: number;
  desc?: string;
  dimension?: ViewDimensionRaw | null;
  pages?: ViewPageRaw[] | null;
  ugc_season?: ViewUgcSeasonRaw | null;
}

interface ViewResp extends BaseResp {
  data?: ViewData;
}

interface DurlItem {
  url?: string;
  size?: number;
  backup_url?: string[];
}

interface PlayUrlData {
  quality?: number;
  format?: string;
  durl?: DurlItem[];
}

interface PlayUrlResp extends BaseResp {
  data?: PlayUrlData;
}

async function md5Hex(input: string): Promise<string> {
  const md: cryptoFramework.Md = cryptoFramework.createMd('MD5');
  const encoder: util.TextEncoder = new util.TextEncoder();
  await md.update({ data: encoder.encodeInto(input) });
  const out: cryptoFramework.DataBlob = await md.digest();
  let hex: string = '';
  out.data.forEach((b: number): void => {
    hex += b.toString(16).padStart(2, '0');
  });
  return hex;
}

function getMixinKey(orig: string): string {
  let res: string = '';
  for (let i: number = 0; i < 32; i++) {
    res += orig[MIXIN_KEY_ENC_TAB[i]];
  }
  return res;
}

export async function getText(url: string, referer: string = 'https://www.bilibili.com/'): Promise<string> {
  const req: http.HttpRequest = http.createHttp();
  try {
    const header: Record<string, string> = Session.getHeaders(referer);
    header['Accept-Encoding'] = 'gzip';
    const resp: http.HttpResponse = await req.request(url, {
      method: http.RequestMethod.GET,
      header: header,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 15000,
      readTimeout: 20000
    });
    return resp.result as string;
  } finally {
    req.destroy();
  }
}

export async function postForm(url: string, form: Record<string, string>,
  referer: string = 'https://www.bilibili.com/', origin: string = ''): Promise<string> {
  const req: http.HttpRequest = http.createHttp();
  try {
    const bodyParts: string[] = [];
    const keys: string[] = Object.keys(form);
    for (let i: number = 0; i < keys.length; i++) {
      bodyParts.push(`${encodeURIComponent(keys[i])}=${encodeURIComponent(form[keys[i]])}`);
    }
    const header: Record<string, string> = Session.getHeaders(referer);
    header['Content-Type'] = 'application/x-www-form-urlencoded';
    header['Accept-Encoding'] = 'gzip';
    if (origin.length > 0) {
      header['Origin'] = origin;
    }
    const resp: http.HttpResponse = await req.request(url, {
      method: http.RequestMethod.POST,
      header: header,
      extraData: bodyParts.join('&'),
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 15000,
      readTimeout: 20000
    });
    return resp.result as string;
  } finally {
    req.destroy();
  }
}

async function doEnsureBuvid(): Promise<void> {
  try {
    const text: string = await getText('https://api.bilibili.com/x/frontend/finger/spi');
    const body: SpiResp = JSON.parse(text) as SpiResp;
    if (body.code === 0 && body.data !== undefined) {
      const b3: string = body.data.b_3 ?? '';
      if (b3.length > 0) {
        await Session.saveBuvid(b3, body.data.b_4 ?? '');
      }
    }
  } catch (e) {
    console.info('BiliApi', `ensureBuvid failed: ${JSON.stringify(e)}`);
  }
}

export async function ensureBuvid(): Promise<void> {
  if (Session.buvid3.length > 0) {
    return;
  }
  if (buvidPromise !== null) {
    await buvidPromise;
    return;
  }
  buvidPromise = doEnsureBuvid();
  try {
    await buvidPromise;
  } finally {
    buvidPromise = null;
  }
}

// 同一个 /nav 响应同时承载登录态和 WBI 签名 key，合并请求并短期缓存（按 Cookie 区分）
async function fetchNavBody(force: boolean = false): Promise<NavResp> {
  const cookie: string = Session.cookie;
  if (!force && navInFlight !== null && navInFlightCookie === cookie) {
    return navInFlight;
  }
  if (!force && navCachedBody !== null && navCachedCookie === cookie &&
    Date.now() - navCachedAt < NAV_CACHE_TTL_MS) {
    return navCachedBody;
  }
  const task: Promise<NavResp> = (async (): Promise<NavResp> => {
    const text: string = await getText('https://api.bilibili.com/x/web-interface/nav');
    return JSON.parse(text) as NavResp;
  })();
  navInFlight = task;
  navInFlightCookie = cookie;
  try {
    const body: NavResp = await task;
    navCachedBody = body;
    navCachedCookie = cookie;
    navCachedAt = Date.now();
    return body;
  } finally {
    if (navInFlight === task) {
      navInFlight = null;
      navInFlightCookie = '';
    }
  }
}

function cacheMixinKeyFromNav(body: NavResp): string {
  const img: string = body.data?.wbi_img?.img_url ?? '';
  const sub: string = body.data?.wbi_img?.sub_url ?? '';
  if (img.length === 0 || sub.length === 0) {
    return '';
  }
  const keyOf = (u: string): string => {
    const part: string = u.split('/').pop() ?? '';
    return part.split('.')[0];
  };
  cachedMixinKey = getMixinKey(keyOf(img) + keyOf(sub));
  return cachedMixinKey;
}

async function fetchMixinKey(): Promise<string> {
  if (cachedMixinKey.length > 0) {
    return cachedMixinKey;
  }
  if (mixinKeyPromise !== null) {
    return mixinKeyPromise;
  }
  const task: Promise<string> = (async (): Promise<string> => {
    const body: NavResp = await fetchNavBody(false);
    const key: string = cacheMixinKeyFromNav(body);
    if (key.length === 0) {
      throw new Error('empty wbi keys');
    }
    return key;
  })();
  mixinKeyPromise = task;
  try {
    return await task;
  } finally {
    if (mixinKeyPromise === task) {
      mixinKeyPromise = null;
    }
  }
}

// 启动后空闲预热：提前拿 buvid 与 WBI key，首次搜索不必串行等前置请求
export function warmUpStartup(): void {
  void ensureBuvid();
  if (cachedMixinKey.length === 0 && mixinKeyPromise === null) {
    void fetchMixinKey().catch((e: Error): void => {
      console.info('BiliApi', `wbi preload failed: ${JSON.stringify(e)}`);
    });
  }
}

function appendParam(pairs: string[], key: string, value: string): void {
  if (value.length > 0) {
    const cleaned: string = value.replace(/[!'()*]/g, '');
    pairs.push(`${key}=${encodeURIComponent(cleaned)}`);
  }
}

async function wbiGet(path: string, params: Record<string, string>,
  referer: string = 'https://www.bilibili.com/'): Promise<string> {
  await ensureBuvid();
  let lastText: string = '';
  for (let attempt: number = 1; attempt <= 2; attempt++) {
    const mixinKey: string = await fetchMixinKey();
    const pairs: string[] = [];
    const keys: string[] = Object.keys(params);
    for (let i: number = 0; i < keys.length; i++) {
      appendParam(pairs, keys[i], params[keys[i]]);
    }
    appendParam(pairs, 'wts', String(Math.floor(Date.now() / 1000)));
    pairs.sort();
    const query: string = pairs.join('&');
    const wRid: string = await md5Hex(query + mixinKey);
    lastText = await getText(`https://api.bilibili.com${path}?${query}&w_rid=${wRid}`, referer);
    const body: BaseResp = JSON.parse(lastText) as BaseResp;
    if (body.code === -352 || body.code === -403 || body.code === -412) {
      // 签名或 buvid 失效：同时清掉 key 缓存和 /nav 缓存，下一轮重新获取
      cachedMixinKey = '';
      mixinKeyPromise = null;
      navCachedBody = null;
      navCachedCookie = '';
      navCachedAt = 0;
      await Session.saveBuvid('', '');
      await ensureBuvid();
      continue;
    }
    return lastText;
  }
  return lastText;
}

// 解析接口里的视频尺寸：rotate=1 表示画面旋转了 90°，宽高互换后才是实际显示尺寸
function parseDimension(raw: ViewDimensionRaw | null | undefined): VideoSize {
  if (raw === undefined || raw === null) {
    return { width: 0, height: 0 };
  }
  const w: number = raw.width ?? 0;
  const h: number = raw.height ?? 0;
  if (w <= 0 || h <= 0) {
    return { width: 0, height: 0 };
  }
  if (raw.rotate === 1) {
    return { width: h, height: w };
  }
  return { width: w, height: h };
}

function cleanHtml(text: string): string {
  return text.replace(/<[^>]*>/g, '').replace(/&amp;/g, '&').replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>');
}

async function doCheckLogin(force: boolean): Promise<boolean> {
  const body: NavResp = await fetchNavBody(force);
  cacheMixinKeyFromNav(body);
  if (body.code === 0 && body.data !== undefined && body.data.isLogin === true) {
    await Session.saveUser(body.data.uname ?? '', String(body.data.mid ?? ''), body.data.face ?? '');
    return true;
  }
  await Session.saveUser('', '', '');
  return false;
}

export async function checkLogin(force: boolean = false): Promise<boolean> {
  const cookie: string = Session.cookie;
  if (!force && loginCheckInFlight !== null && loginCheckCookie === cookie) {
    return loginCheckInFlight;
  }
  if (!force && loginCheckedCookie === cookie && loginCheckedAt > 0 &&
    Date.now() - loginCheckedAt < LOGIN_CHECK_TTL_MS) {
    return loginCheckedResult;
  }
  const task: Promise<boolean> = doCheckLogin(force);
  loginCheckInFlight = task;
  loginCheckCookie = cookie;
  try {
    const ok: boolean = await task;
    loginCheckedCookie = cookie;
    loginCheckedResult = ok;
    loginCheckedAt = Date.now();
    return ok;
  } finally {
    if (loginCheckInFlight === task) {
      loginCheckInFlight = null;
      loginCheckCookie = '';
    }
  }
}

export async function searchVideos(keyword: string, page: number = 1): Promise<VideoItem[]> {
  const text: string = await wbiGet('/x/web-interface/search/type', {
    'search_type': 'video',
    'keyword': keyword,
    'page': String(page),
    'page_size': '20'
  });
  const body: SearchResp = JSON.parse(text) as SearchResp;
  if (body.code !== 0) {
    throw new Error(`search code ${body.code}: ${body.message ?? ''}`);
  }
  const raw: SearchResultItem[] = body.data?.result ?? [];
  const result: VideoItem[] = [];
  for (let i: number = 0; i < raw.length; i++) {
    const item: SearchResultItem = raw[i];
    if (item.bvid === undefined || item.bvid.length === 0) {
      continue;
    }
    const pic: string = item.pic ?? '';
    result.push({
      bvid: item.bvid,
      title: cleanHtml(item.title ?? ''),
      pic: pic.startsWith('//') ? `https:${pic}` : pic,
      author: item.author ?? '',
      mid: item.mid ?? 0,
      duration: item.duration ?? '',
      play: item.play ?? 0,
      pubdate: item.pubdate ?? 0,
      description: cleanHtml(item.description ?? ''),
      access: classifyAccess(item)
    });
  }
  return result;
}

export async function searchUsers(keyword: string, page: number = 1): Promise<UpUser[]> {
  const text: string = await wbiGet('/x/web-interface/search/type', {
    'search_type': 'bili_user',
    'keyword': keyword,
    'page': String(page),
    'page_size': '20'
  });
  const body: SearchUserResp = JSON.parse(text) as SearchUserResp;
  if (body.code !== 0) {
    throw new Error(`user search code ${body.code}: ${body.message ?? ''}`);
  }
  const raw: SearchUserRaw[] = body.data?.result ?? [];
  const result: UpUser[] = [];
  for (let i: number = 0; i < raw.length; i++) {
    const item: SearchUserRaw = raw[i];
    const mid: number = item.mid ?? 0;
    if (mid <= 0) {
      continue;
    }
    const verifyRaw: OfficialVerifyRaw | null = item.official_verify ?? null;
    const verifyType: number = verifyRaw?.type ?? 127;
    result.push({
      mid: String(mid),
      name: cleanHtml(item.uname ?? ''),
      face: normalizeUrl(item.upic ?? ''),
      sign: cleanHtml(item.usign ?? ''),
      fans: item.fans ?? 0,
      videos: item.videos ?? 0,
      verify: verifyType === 0 || verifyType === 1 ? cleanHtml(verifyRaw?.desc ?? '') : ''
    });
  }
  return result;
}

// 当前账号的完整黑名单（分页拉全）
export async function getBlacklistMids(): Promise<string[]> {
  const result: string[] = [];
  const seen: string[] = [];
  const csrf: string = Session.csrf;
  for (let page: number = 1; page <= 100; page++) {
    const url: string = `https://api.bilibili.com/x/relation/blacks?pn=${page}&ps=50` +
      `&re_version=0&jsonp=jsonp&csrf=${encodeURIComponent(csrf)}`;
    const text: string = await getText(url, 'https://space.bilibili.com/');
    const body: BlackResp = JSON.parse(text) as BlackResp;
    if (body.code === -101) {
      throw new Error('请先登录');
    }
    if (body.code !== 0 || body.data === undefined || body.data === null) {
      throw new Error(`blacklist code ${body.code}: ${body.message ?? ''}`);
    }
    const raw: BlackRawItem[] = body.data.list ?? [];
    let added: number = 0;
    for (let i: number = 0; i < raw.length; i++) {
      const mid: number = raw[i].mid ?? 0;
      if (mid <= 0) {
        continue;
      }
      const key: string = String(mid);
      if (seen.indexOf(key) < 0) {
        seen.push(key);
        result.push(key);
        added++;
      }
    }
    const total: number = body.data.total ?? 0;
    if (raw.length < 50 || added === 0 || (total > 0 && result.length >= total)) {
      break;
    }
  }
  return result;
}

// 拉黑 / 取消拉黑用户：act=5 拉黑，act=6 取消拉黑；re_src=11 表示从个人空间操作
export async function modifyRelation(mid: string, act: number): Promise<void> {
  if (!Session.isLoggedIn) {
    throw new Error('请先登录');
  }
  const csrf: string = Session.csrf;
  if (csrf.length === 0) {
    throw new Error('登录信息缺少 csrf，请重新登录');
  }
  const stats: string = encodeURIComponent('{"appId":100,"platform":5}');
  const reqJson: string = encodeURIComponent('{"platform":"web","device":"pc","spmid":"333.1387"}');
  const url: string = `https://api.bilibili.com/x/relation/modify?statistics=${stats}` +
    `&x-bili-device-req-json=${reqJson}`;
  const extend: string = JSON.stringify({
    entity: 'user',
    entity_id: mid,
    fp: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36'
  });
  const form: Record<string, string> = {
    'fid': mid,
    'act': String(act),
    're_src': '11',
    'gaia_source': 'web_main',
    'spmid': '333.1387',
    'extend_content': extend,
    'csrf': csrf
  };
  const text: string = await postForm(url, form, `https://space.bilibili.com/${mid}/dynamic`,
    'https://space.bilibili.com');
  const body: BaseResp = JSON.parse(text) as BaseResp;
  if (body.code !== 0) {
    const msg: string = body.message ?? '';
    throw new Error(msg.length > 0 ? msg : `操作失败（${body.code}）`);
  }
}

interface RelationInfoRaw {
  attribute?: number;
}

interface RelationInfoResp extends BaseResp {
  data?: RelationInfoRaw | null;
}

// 查询是否已关注该 UP 主：attribute 0 未关注、1 悄悄关注、2 已关注、6 互相关注
export async function getFollowed(mid: string): Promise<boolean> {
  if (!Session.isLoggedIn || mid.length === 0) {
    return false;
  }
  try {
    const url: string = `https://api.bilibili.com/x/relation?fid=${encodeURIComponent(mid)}`;
    const text: string = await getText(url, `https://space.bilibili.com/${mid}`);
    const body: RelationInfoResp = JSON.parse(text) as RelationInfoResp;
    if (body.code !== 0 || body.data === null || body.data === undefined) {
      return false;
    }
    const attr: number = body.data.attribute ?? 0;
    return attr === 1 || attr === 2 || attr === 6;
  } catch (e) {
    console.info('BiliLite', `relation query failed: ${JSON.stringify(e)}`);
    return false;
  }
}

// 关注 / 取消关注：act=1 关注，act=2 取消关注
export async function setFollow(mid: string, follow: boolean): Promise<void> {
  await modifyRelation(mid, follow ? 1 : 2);
}

// 合集（UGC season）：把各分节里的剧集拍平，同时保留分节用于分组展示
function parseSeason(raw: ViewUgcSeasonRaw | null): UgcSeason | null {
  if (raw === null) {
    return null;
  }
  const rawSections: ViewSeasonSectionRaw[] = raw.sections ?? [];
  const sections: SeasonSection[] = [];
  const episodes: SeasonEpisode[] = [];
  const seenBvid: string[] = [];
  const seenCid: number[] = [];
  for (let i: number = 0; i < rawSections.length; i++) {
    const sec: ViewSeasonSectionRaw = rawSections[i];
    const rawEps: ViewSeasonEpisodeRaw[] = sec.episodes ?? [];
    const parsedEps: SeasonEpisode[] = [];
    for (let j: number = 0; j < rawEps.length; j++) {
      const ep: ViewSeasonEpisodeRaw = rawEps[j];
      const bvid: string = (ep.bvid ?? '').trim();
      const cid: number = ep.cid ?? ep.page?.cid ?? 0;
      if (bvid.length === 0 && cid <= 0) {
        continue;
      }
      // 同一剧集可能同时出现在「最新」和「往期」分节里，按 bvid / cid 去重
      const duplicated: boolean = bvid.length > 0 ? seenBvid.indexOf(bvid) >= 0 : seenCid.indexOf(cid) >= 0;
      if (duplicated) {
        continue;
      }
      seenBvid.push(bvid);
      seenCid.push(cid);
      const title: string = cleanHtml(ep.title ?? ep.page?.part ?? ep.arc?.title ?? '');
      const item: SeasonEpisode = {
        index: episodes.length,
        bvid: bvid,
        aid: ep.aid ?? 0,
        cid: cid,
        title: title.length > 0 ? title : `第 ${episodes.length + 1} 集`,
        cover: normalizeUrl(ep.arc?.pic ?? ''),
        duration: ep.arc?.duration ?? ep.page?.duration ?? 0
      };
      episodes.push(item);
      parsedEps.push(item);
    }
    if (parsedEps.length > 0) {
      sections.push({
        title: cleanHtml(sec.title ?? ''),
        episodes: parsedEps
      });
    }
  }
  if (episodes.length < 2) {
    return null;
  }
  const cover: string = raw.cover ?? '';
  const seasonTitle: string = cleanHtml(raw.title ?? '');
  return {
    id: raw.id ?? 0,
    title: seasonTitle.length > 0 ? seasonTitle : '合集',
    cover: cover.length > 0 ? normalizeUrl(cover) : normalizeUrl(episodes[0].cover),
    mid: raw.mid ?? 0,
    intro: cleanHtml(raw.intro ?? ''),
    epCount: raw.ep_count ?? episodes.length,
    sections: sections,
    episodes: episodes
  };
}

export async function getVideoInfo(bvid: string): Promise<VideoDetail> {
  const text: string = await getText(`https://api.bilibili.com/x/web-interface/view?bvid=${bvid}`);
  const body: ViewResp = JSON.parse(text) as ViewResp;
  if (body.code !== 0 || body.data === undefined) {
    throw new Error(`view code ${body.code}: ${body.message ?? ''}`);
  }
  const d: ViewData = body.data;
  const pic: string = d.pic ?? '';
  const topDim: VideoSize = parseDimension(d.dimension ?? null);
  const rawPages: ViewPageRaw[] = d.pages ?? [];
  const parts: VideoPart[] = [];
  for (let i: number = 0; i < rawPages.length; i++) {
    const rawPage: ViewPageRaw = rawPages[i];
    const cid: number = rawPage.cid ?? 0;
    if (cid <= 0) {
      continue;
    }
    const pageDim: VideoSize = parseDimension(rawPage.dimension ?? null);
    parts.push({
      cid: cid,
      page: rawPage.page ?? (parts.length + 1),
      part: cleanHtml(rawPage.part ?? ''),
      duration: rawPage.duration ?? 0,
      width: pageDim.width > 0 ? pageDim.width : topDim.width,
      height: pageDim.height > 0 ? pageDim.height : topDim.height
    });
  }
  const mainCid: number = d.cid ?? 0;
  if (parts.length === 0 && mainCid > 0) {
    parts.push({
      cid: mainCid,
      page: 1,
      part: cleanHtml(d.title ?? ''),
      duration: d.duration ?? 0,
      width: topDim.width,
      height: topDim.height
    });
  }
  const mainW: number = parts.length > 0 && parts[0].width > 0 ? parts[0].width : topDim.width;
  const mainH: number = parts.length > 0 && parts[0].height > 0 ? parts[0].height : topDim.height;
  return {
    aid: d.aid ?? 0,
    bvid: d.bvid ?? bvid,
    cid: mainCid > 0 ? mainCid : (parts.length > 0 ? parts[0].cid : 0),
    title: d.title ?? '',
    pic: normalizeUrl(pic),
    ownerName: d.owner?.name ?? '',
    ownerFace: normalizeUrl(d.owner?.face ?? ''),
    ownerMid: d.owner?.mid ?? 0,
    duration: d.duration ?? 0,
    pubdate: d.pubdate ?? 0,
    desc: d.desc ?? '',
    width: mainW,
    height: mainH,
    parts: parts,
    season: parseSeason(d.ugc_season ?? null),
    access: classifyAccess(d)
  };
}

export async function getPlayUrl(bvid: string, cid: number, qn: number = 64): Promise<PlaySource> {
  const url: string = `https://api.bilibili.com/x/player/playurl?bvid=${bvid}&cid=${cid}` +
    `&qn=${qn}&fnval=0&fnver=0&fourk=0`;
  const text: string = await getText(url, `https://www.bilibili.com/video/${bvid}`);
  const body: PlayUrlResp = JSON.parse(text) as PlayUrlResp;
  if (body.code !== 0 || body.data === undefined) {
    throw new Error(`playurl code ${body.code}: ${body.message ?? ''}`);
  }
  const durl: DurlItem[] = body.data.durl ?? [];
  if (durl.length === 0 || durl[0].url === undefined || durl[0].url.length === 0) {
    throw new Error('no durl in playurl response');
  }
  return {
    url: durl[0].url,
    size: durl[0].size ?? 0,
    quality: body.data.quality ?? qn,
    format: body.data.format ?? ''
  };
}

// 上报观看进度：type=3 为 UGC 视频，played_time 单位为秒，-1 表示已看完
export async function reportHeartbeat(bvid: string, aid: number, cid: number,
  playedSec: number, finished: boolean = false): Promise<boolean> {
  if (!Session.isLoggedIn || bvid.length === 0 || cid <= 0) {
    return false;
  }
  const csrf: string = Session.csrf;
  if (csrf.length === 0) {
    console.info('BiliLite', 'heartbeat skipped: missing bili_jct csrf');
    return false;
  }
  const form: Record<string, string> = {
    'bvid': bvid,
    'cid': String(cid),
    'type': '3',
    'sub_type': '0',
    'played_time': String(finished ? -1 : Math.max(0, Math.floor(playedSec))),
    'csrf': csrf
  };
  if (aid > 0) {
    form['aid'] = String(aid);
  }
  try {
    const text: string = await postForm('https://api.bilibili.com/x/click-interface/web/heartbeat',
      form, `https://www.bilibili.com/video/${bvid}`);
    const body: BaseResp = JSON.parse(text) as BaseResp;
    if (body.code !== 0) {
      console.info('BiliLite', `heartbeat failed code=${body.code} msg=${body.message ?? ''}`);
      return false;
    }
    return true;
  } catch (e) {
    console.info('BiliLite', `heartbeat error: ${JSON.stringify(e)}`);
    return false;
  }
}

export interface FollowUser {
  mid: string;
  uname: string;
  face: string;
  sign: string;
}

export interface FeedItem {
  id: string;
  authorName: string;
  authorFace: string;
  pubTime: string;
  text: string;
  bvid: string;
  title: string;
  cover: string;
  duration: string;
  play: string;
  images: string[];
  access: number;
}

export interface FeedPage {
  items: FeedItem[];
  hasMore: boolean;
  offset: string;
}

interface FollowRawItem {
  mid?: number;
  uname?: string;
  face?: string;
  sign?: string;
}

interface FollowData {
  list?: FollowRawItem[];
  total?: number;
}

interface FollowResp extends BaseResp {
  data?: FollowData;
}

interface FeedAuthor {
  mid?: number;
  name?: string;
  face?: string;
  pub_time?: string;
}

interface FeedStat {
  play?: string;
  danmu?: string;
}

interface FeedArchive extends AccessFields {
  bvid?: string;
  aid?: number;
  title?: string;
  cover?: string;
  duration_text?: string;
  stat?: FeedStat | null;
}

interface FeedPic {
  url?: string;
}

interface FeedSummary {
  text?: string;
}

interface FeedOpus {
  title?: string;
  summary?: FeedSummary | null;
  pics?: FeedPic[] | null;
}

interface FeedDrawItem {
  src?: string;
}

interface FeedDraw {
  items?: FeedDrawItem[] | null;
}

interface FeedMajor {
  type?: string;
  archive?: FeedArchive | null;
  ugc_season?: FeedArchive | null;
  pgc?: FeedArchive | null;
  opus?: FeedOpus | null;
  draw?: FeedDraw | null;
}

interface FeedDesc {
  text?: string;
}

interface FeedModuleDynamic {
  desc?: FeedDesc | null;
  major?: FeedMajor | null;
}

interface FeedModules {
  module_author?: FeedAuthor | null;
  module_dynamic?: FeedModuleDynamic | null;
}

interface FeedRawItem {
  id_str?: string;
  type?: string;
  modules?: FeedModules | null;
  orig?: FeedRawItem | null;
}

interface FeedRawData {
  has_more?: boolean;
  offset?: string;
  items?: FeedRawItem[];
}

interface FeedResp extends BaseResp {
  data?: FeedRawData;
}

interface UpVlistItem extends AccessFields {
  bvid?: string;
  title?: string;
  pic?: string;
  author?: string;
  duration?: number;
  length?: string;
  play?: number;
  created?: number;
  description?: string;
}

interface UpVlist {
  vlist?: UpVlistItem[];
}

interface UpArcData {
  list?: UpVlist;
  page?: UpPageInfo;
}

interface UpPageInfo {
  count?: number;
}

interface UpArcResp extends BaseResp {
  data?: UpArcData;
}

function normalizeUrl(url: string): string {
  if (url.startsWith('//')) {
    return `https:${url}`;
  }
  if (url.startsWith('http://')) {
    return `https://${url.substring(7)}`;
  }
  return url;
}

function pickArchive(item: FeedRawItem): FeedArchive | undefined {
  const major: FeedMajor | undefined = item.modules?.module_dynamic?.major ?? undefined;
  if (major !== undefined) {
    const archive: FeedArchive | undefined = major.archive ?? undefined;
    if (archive !== undefined && (archive.bvid ?? '').length > 0) {
      return archive;
    }
    const ugc: FeedArchive | undefined = major.ugc_season ?? undefined;
    if (ugc !== undefined && (ugc.bvid ?? '').length > 0) {
      return ugc;
    }
    const pgc: FeedArchive | undefined = major.pgc ?? undefined;
    if (pgc !== undefined && (pgc.bvid ?? '').length > 0) {
      return pgc;
    }
  }
  const orig: FeedRawItem | undefined = item.orig ?? undefined;
  if (orig !== undefined) {
    return pickArchive(orig);
  }
  return undefined;
}

function pickOpus(item: FeedRawItem): FeedOpus | undefined {
  const major: FeedMajor | undefined = item.modules?.module_dynamic?.major ?? undefined;
  if (major !== undefined) {
    const opus: FeedOpus | undefined = major.opus ?? undefined;
    if (opus !== undefined) {
      return opus;
    }
  }
  const orig: FeedRawItem | undefined = item.orig ?? undefined;
  if (orig !== undefined) {
    return pickOpus(orig);
  }
  return undefined;
}

function pickDraw(item: FeedRawItem): FeedDraw | undefined {
  const major: FeedMajor | undefined = item.modules?.module_dynamic?.major ?? undefined;
  if (major !== undefined) {
    const draw: FeedDraw | undefined = major.draw ?? undefined;
    if (draw !== undefined) {
      return draw;
    }
  }
  const orig: FeedRawItem | undefined = item.orig ?? undefined;
  if (orig !== undefined) {
    return pickDraw(orig);
  }
  return undefined;
}

function pickDescText(item: FeedRawItem): string {
  const own: string = (item.modules?.module_dynamic?.desc?.text ?? '').trim();
  if (own.length > 0) {
    return own;
  }
  const opus: FeedOpus | undefined = pickOpus(item);
  const summary: string = (opus?.summary?.text ?? '').trim();
  if (summary.length > 0) {
    return summary;
  }
  const orig: FeedRawItem | undefined = item.orig ?? undefined;
  if (orig !== undefined) {
    return pickDescText(orig);
  }
  return '';
}

function parseFeedItem(raw: FeedRawItem): FeedItem | null {
  const author: FeedAuthor | undefined = raw.modules?.module_author ?? undefined;
  const authorName: string = author?.name ?? '';
  if (authorName.length === 0) {
    return null;
  }
  const text: string = pickDescText(raw);
  const archive: FeedArchive | undefined = pickArchive(raw);
  const opus: FeedOpus | undefined = pickOpus(raw);
  const draw: FeedDraw | undefined = pickDraw(raw);
  const images: string[] = [];
  const opusPics: FeedPic[] | undefined = opus?.pics ?? undefined;
  if (opusPics !== undefined) {
    for (let i: number = 0; i < opusPics.length && images.length < 3; i++) {
      const url: string = normalizeUrl(opusPics[i].url ?? '');
      if (url.length > 0) {
        images.push(url);
      }
    }
  }
  const drawItems: FeedDrawItem[] | undefined = draw?.items ?? undefined;
  if (images.length === 0 && drawItems !== undefined) {
    for (let i: number = 0; i < drawItems.length && images.length < 3; i++) {
      const url: string = normalizeUrl(drawItems[i].src ?? '');
      if (url.length > 0) {
        images.push(url);
      }
    }
  }
  const bvid: string = archive?.bvid ?? '';
  if (bvid.length === 0 && text.length === 0 && images.length === 0) {
    return null;
  }
  return {
    id: raw.id_str ?? '',
    authorName: authorName,
    authorFace: normalizeUrl(author?.face ?? ''),
    pubTime: author?.pub_time ?? '',
    text: cleanHtml(text),
    bvid: bvid,
    title: cleanHtml(archive?.title ?? opus?.title ?? ''),
    cover: normalizeUrl(archive?.cover ?? ''),
    duration: archive?.duration_text ?? '',
    play: archive?.stat?.play ?? '',
    images: images,
    access: archive !== undefined ? classifyAccess(archive) : VideoAccess.None
  };
}

export async function getFollowings(mid: string, page: number = 1): Promise<FollowUser[]> {
  const text: string = await wbiGet('/x/relation/followings', {
    'vmid': mid,
    'pn': String(page),
    'ps': '50',
    'order': 'desc'
  });
  const body: FollowResp = JSON.parse(text) as FollowResp;
  if (body.code === -101) {
    throw new Error('请先登录');
  }
  if (body.code !== 0) {
    throw new Error(`followings code ${body.code}: ${body.message ?? ''}`);
  }
  const raw: FollowRawItem[] = body.data?.list ?? [];
  const result: FollowUser[] = [];
  for (let i: number = 0; i < raw.length; i++) {
    const item: FollowRawItem = raw[i];
    result.push({
      mid: String(item.mid ?? ''),
      uname: item.uname ?? '',
      face: normalizeUrl(item.face ?? ''),
      sign: item.sign ?? ''
    });
  }
  return result;
}

export async function getFollowFeed(feedType: string, offset: string): Promise<FeedPage> {
  const params: Record<string, string> = {
    'type': feedType,
    'timezone_offset': '-480',
    'features': 'itemOpusStyle',
    'web_location': '333.1365'
  };
  if (offset.length > 0) {
    params['offset'] = offset;
  }
  const text: string = await wbiGet('/x/polymer/web-dynamic/v1/feed/all', params);
  const body: FeedResp = JSON.parse(text) as FeedResp;
  if (body.code === -101) {
    throw new Error('请先登录');
  }
  if (body.code !== 0 || body.data === undefined || body.data === null) {
    throw new Error(`feed code ${body.code}: ${body.message ?? ''}`);
  }
  const feedData: FeedRawData = body.data;
  const raw: FeedRawItem[] = feedData.items ?? [];
  const items: FeedItem[] = [];
  for (let i: number = 0; i < raw.length; i++) {
    const parsed: FeedItem | null = parseFeedItem(raw[i]);
    if (parsed !== null) {
      items.push(parsed);
    }
  }
  return {
    items: items,
    hasMore: feedData.has_more === true && items.length > 0,
    offset: feedData.offset ?? ''
  };
}

function formatSeconds(sec: number): string {
  const total: number = Math.max(0, Math.floor(sec));
  const min: number = Math.floor(total / 60);
  const s: number = total % 60;
  return `${min.toString().padStart(2, '0')}:${s.toString().padStart(2, '0')}`;
}

export async function getUpVideos(mid: string, page: number = 1): Promise<VideoItem[]> {
  const text: string = await wbiGet('/x/space/wbi/arc/search', {
    'mid': mid,
    'pn': String(page),
    'ps': '30',
    'order': 'pubdate',
    'platform': 'web',
    'web_location': '333.1387',
    'order_avoided': 'true',
    'dm_img_list': '[]',
    'dm_img_str': 'V0VC',
    'dm_cover_img_str': 'V0VC',
    'dm_img_inter': '{"ds":[],"wh":[0,0,0],"of":[0,0,0]}'
  }, `https://space.bilibili.com/${mid}`);
  const body: UpArcResp = JSON.parse(text) as UpArcResp;
  if (body.code === -101) {
    throw new Error('请先登录');
  }
  if (body.code !== 0 || body.data === undefined || body.data === null) {
    throw new Error(`space code ${body.code}: ${body.message ?? ''}`);
  }
  const raw: UpVlistItem[] = body.data.list?.vlist ?? [];
  const result: VideoItem[] = [];
  for (let i: number = 0; i < raw.length; i++) {
    const item: UpVlistItem = raw[i];
    if (item.bvid === undefined || item.bvid.length === 0) {
      continue;
    }
    result.push({
      bvid: item.bvid,
      title: cleanHtml(item.title ?? ''),
      pic: normalizeUrl(item.pic ?? ''),
      author: item.author ?? '',
      mid: Number(mid) > 0 ? Number(mid) : 0,
      duration: (item.length ?? '').length > 0 ? (item.length ?? '') : formatSeconds(item.duration ?? 0),
      play: item.play ?? 0,
      pubdate: item.created ?? 0,
      description: cleanHtml(item.description ?? ''),
      access: classifyAccess(item)
    });
  }
  return result;
}

export interface HistoryItem {
  title: string;
  cover: string;
  bvid: string;
  cid: number;
  page: number;
  authorName: string;
  viewAt: number;
  progress: number;
  duration: number;
  business: string;
  access: number;
}

export interface HistoryPage {
  items: HistoryItem[];
  max: number;
  viewAt: number;
  hasMore: boolean;
}

interface HistoryRawCursor {
  max?: number;
  view_at?: number;
  business?: string;
  ps?: number;
}

interface HistoryRawHistory {
  oid?: number;
  epid?: number;
  bvid?: string;
  page?: number;
  cid?: number;
  business?: string;
}

interface HistoryRawItem extends AccessFields {
  title?: string;
  show_title?: string;
  cover?: string;
  covers?: string[] | null;
  uri?: string;
  history?: HistoryRawHistory | null;
  videos?: number;
  author_name?: string;
  author_mid?: number;
  view_at?: number;
  progress?: number;
  badge?: string;
  duration?: number;
  is_fav?: number;
  kid?: number;
  tag_name?: string;
}

interface HistoryRawData {
  cursor?: HistoryRawCursor | null;
  list?: HistoryRawItem[] | null;
}

interface HistoryResp extends BaseResp {
  data?: HistoryRawData | null;
}

export async function getHistory(max: number = 0, viewAt: number = 0): Promise<HistoryPage> {
  const url: string = `https://api.bilibili.com/x/web-interface/history/cursor?type=all&ps=20` +
    `&max=${max}&view_at=${viewAt}`;
  const text: string = await getText(url, 'https://www.bilibili.com/account/history');
  const body: HistoryResp = JSON.parse(text) as HistoryResp;
  if (body.code === -101) {
    throw new Error('请先登录');
  }
  if (body.code !== 0 || body.data === undefined || body.data === null) {
    throw new Error(`history code ${body.code}: ${body.message ?? ''}`);
  }
  const raw: HistoryRawItem[] = body.data.list ?? [];
  const items: HistoryItem[] = [];
  for (let i: number = 0; i < raw.length; i++) {
    const item: HistoryRawItem = raw[i];
    const h: HistoryRawHistory | null = item.history ?? null;
    const bvid: string = h?.bvid ?? '';
    if (bvid.length === 0) {
      continue;
    }
    const covers: string[] | null = item.covers ?? null;
    let cover: string = item.cover ?? '';
    if (cover.length === 0 && covers !== null && covers.length > 0) {
      cover = covers[0];
    }
    const title: string = cleanHtml(item.title ?? item.show_title ?? '');
    if (title.length === 0) {
      continue;
    }
    items.push({
      title: title,
      cover: normalizeUrl(cover),
      bvid: bvid,
      cid: h?.cid ?? 0,
      page: h?.page ?? 0,
      authorName: item.author_name ?? '',
      viewAt: item.view_at ?? 0,
      progress: item.progress ?? 0,
      duration: item.duration ?? 0,
      business: h?.business ?? '',
      access: classifyAccess(item)
    });
  }
  let nextMax: number = 0;
  let nextViewAt: number = 0;
  if (raw.length > 0) {
    const last: HistoryRawItem = raw[raw.length - 1];
    nextMax = last.history?.oid ?? 0;
    nextViewAt = last.view_at ?? 0;
  }
  return {
    items: items,
    max: nextMax,
    viewAt: nextViewAt,
    hasMore: raw.length >= 20 && (nextMax > 0 || nextViewAt > 0)
  };
}

export interface FavFolder {
  id: number;
  title: string;
  cover: string;
  mediaCount: number;
  intro: string;
}

export interface FavFolderPage {
  items: FavFolder[];
  page: number;
  hasMore: boolean;
}

export interface FavVideo {
  bvid: string;
  title: string;
  cover: string;
  author: string;
  duration: string;
  play: number;
  access: number;
}

export interface FavVideoPage {
  title: string;
  total: number;
  items: FavVideo[];
  page: number;
  hasMore: boolean;
}

interface FavFolderRaw {
  id?: number;
  title?: string;
  cover?: string;
  media_count?: number;
  intro?: string | null;
  attr?: number;
  mid?: number;
}

interface FavFolderData {
  count?: number;
  list?: FavFolderRaw[] | null;
  has_more?: boolean;
}

interface FavFolderResp extends BaseResp {
  data?: FavFolderData | null;
}

interface FavUpperRaw {
  mid?: number;
  name?: string;
  face?: string;
}

interface FavCntRaw {
  play?: number;
  danmaku?: number;
}

interface FavMediaRaw extends AccessFields {
  id?: number;
  type?: number;
  title?: string;
  cover?: string;
  intro?: string | null;
  duration?: number;
  upper?: FavUpperRaw | null;
  cnt_info?: FavCntRaw | null;
  attr?: number;
  bvid?: string;
  bv_id?: string;
  ugc?: FavUgcRaw | null;
}

interface FavUgcRaw {
  first_cid?: number;
}

interface FavDetailData {
  info?: FavFolderRaw | null;
  medias?: FavMediaRaw[] | null;
  has_more?: boolean;
}

interface FavDetailResp extends BaseResp {
  data?: FavDetailData | null;
}

export async function getFavFolders(mid: string, page: number = 1): Promise<FavFolderPage> {
  const url: string = `https://api.bilibili.com/x/v3/fav/folder/created/list?pn=${page}&ps=30&up_mid=${mid}`;
  const text: string = await getText(url, `https://space.bilibili.com/${mid}/favlist`);
  const body: FavFolderResp = JSON.parse(text) as FavFolderResp;
  if (body.code === -101) {
    throw new Error('请先登录');
  }
  if (body.code !== 0 || body.data === undefined || body.data === null) {
    throw new Error(`fav folder code ${body.code}: ${body.message ?? ''}`);
  }
  const raw: FavFolderRaw[] = body.data.list ?? [];
  const items: FavFolder[] = [];
  for (let i: number = 0; i < raw.length; i++) {
    const item: FavFolderRaw = raw[i];
    const id: number = item.id ?? 0;
    if (id <= 0) {
      continue;
    }
    items.push({
      id: id,
      title: cleanHtml(item.title ?? '未命名收藏夹'),
      cover: normalizeUrl(item.cover ?? ''),
      mediaCount: item.media_count ?? 0,
      intro: cleanHtml(item.intro ?? '')
    });
  }
  return {
    items: items,
    page: page,
    hasMore: body.data.has_more === true
  };
}

export async function getFavVideos(mediaId: number, page: number = 1): Promise<FavVideoPage> {
  const url: string = `https://api.bilibili.com/x/v3/fav/resource/list?media_id=${mediaId}&pn=${page}` +
    `&ps=20&keyword=&order=mtime&type=0&tid=0&platform=web`;
  const text: string = await getText(url, 'https://www.bilibili.com/medialist/detail/');
  const body: FavDetailResp = JSON.parse(text) as FavDetailResp;
  if (body.code === -101) {
    throw new Error('请先登录');
  }
  if (body.code !== 0 || body.data === undefined || body.data === null) {
    throw new Error(`fav resource code ${body.code}: ${body.message ?? ''}`);
  }
  const info: FavFolderRaw | null = body.data.info ?? null;
  const raw: FavMediaRaw[] = body.data.medias ?? [];
  const items: FavVideo[] = [];
  for (let i: number = 0; i < raw.length; i++) {
    const item: FavMediaRaw = raw[i];
    const bvid: string = (item.bvid ?? item.bv_id ?? '').trim();
    if (bvid.length === 0) {
      continue;
    }
    const title: string = cleanHtml(item.title ?? '');
    if (title.length === 0) {
      continue;
    }
    items.push({
      bvid: bvid,
      title: title,
      cover: normalizeUrl(item.cover ?? ''),
      author: item.upper?.name ?? '',
      duration: (item.duration ?? 0) > 0 ? formatDurationSec(item.duration ?? 0) : '',
      play: item.cnt_info?.play ?? 0,
      access: classifyAccess(item)
    });
  }
  return {
    title: cleanHtml(info?.title ?? ''),
    total: info?.media_count ?? items.length,
    items: items,
    page: page,
    hasMore: body.data.has_more === true
  };
}
