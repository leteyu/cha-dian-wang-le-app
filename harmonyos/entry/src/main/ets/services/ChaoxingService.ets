import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ChaoxingNoticeItem, ChaoxingRestRecord, TaskItem } from '../model/AppModels';
import {
  ChaoxingActiveItem,
  LinkedTaskFacts,
  NoticeFacts,
  cloneNotices,
  cloneRestMap,
  courseScanTier,
  discussUrlFromPayload,
  emptyRestRecord,
  isExamDone,
  isWorkDone,
  isoFromUnixSec,
  mailAlive,
  mailKindOfUrl,
  parseLinkedTaskPage,
  parseNoticeFacts,
  taskRefIdOfUrl,
  newestContentSec,
  noticeIsLastPage,
  noticeLastGetId,
  parseActiveList,
  parseNoticePage,
  restNext,
  shouldPauseEndedCourse,
  sourceKindOfActive,
  taskTypeOfKind,
  CX_DISCUSS_LOOKUP_LIMIT
} from '../common/ChaoxingParse';

const USER_AGENT: string = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/125.0.0.0 Mobile Safari/537.36';

/**
 * 供应用内 WebView 使用的同一 User-Agent：官方页完成验证后，平台风控按“会话+UA”放行，
 * 原生请求与 WebView 保持同一 UA，可避免“验证通过但原生请求仍被拦截”的指纹不一致问题。
 */
export function chaoxingUserAgent(): string {
  return USER_AGENT;
}
const PASSPORT_ORIGINS: string[] = [
  'https://passport2.xuexitong.com',
  'https://passport2.chaoxing.com'
];
const PORTAL_BASES: string[] = [
  'https://i.xuexitong.com/base',
  'https://i.chaoxing.com/base'
];
const COURSE_REF_URL: string = 'https://mooc2-ans.chaoxing.com/mooc2-ans/visit/interaction';
const COURSE_PAGE_URL: string = 'https://mooc1.chaoxing.com/visit/stucoursemiddle';
const WORK_LIST_URL: string = 'https://mooc1.chaoxing.com/mooc2/work/list';
const EXAM_COURSE_LIST_URL: string = 'https://mooc1.chaoxing.com/exam-ans/mooc2/exam/exam-list';
const ACTIVE_LIST_URL: string = 'https://mobilelearn.chaoxing.com/v2/apis/active/student/activelist';
const NOTICE_LIST_URL: string = 'https://notice.chaoxing.com/pc/notice/getNoticeList';
const NOTICE_REF_URL: string = 'https://notice.chaoxing.com/pc/notice/index';
const CHAPTER_URL: string = 'https://mooc2-ans.chaoxing.com/mooc2-ans/mycourse/studentcourse';
const DISCUSS_INFO_URL: string = 'https://mobilelearn.chaoxing.com/v2/apis/discuss/getTopicDiscussInfo';
// 单出口全局请求最小间隔 + 随机人类节拍抖动（毫秒）：大幅降低 9010 / HTTP 202 风控触发率。
const CX_REQ_GAP_MS: number = 1250;
const CX_REQ_JITTER_MS: number = 650;
// 课间基础间隔与随机抖动（毫秒）：严格串行慢节奏巡检。
const CX_COURSE_GAP_MS: number = 2200;
const CX_COURSE_JITTER_MS: number = 900;
// 触发 HTTP 202 排队限流后的冷静期（15 分钟）：期间不发请求，避免越试越封。
const CX_BUSY_COOLDOWN_MS: number = 15 * 60 * 1000;
// 在线探针（notice.chaoxing.com）结果缓存时间（20 秒）。
const CX_REACH_CACHE_MS: number = 20 * 1000;
// 连续多少门课返回登录页后，触发在线探针二次核验会话是否真的失效。
const CX_AUTH_STREAK_LIMIT: number = 3;
const CX_NOTICE_PAGE_LIMIT: number = 8;
// 单门课程最多补读多少条作业详情（智能同步默认 0，深度同步最多 2 条，避免扫课风暴触发 9010）。
const MAX_DETAIL_LOOKUPS_PER_COURSE: number = 2;

export interface ChaoxingCookieRecord {
  name: string;
  value: string;
  domain: string;
  path: string;
  secure: boolean;
  expiresAt: number;
}

interface QueryPair {
  key: string;
  value: string;
}

interface CourseRecord {
  name: string;
  courseid: string;
  clazzid: string;
  cpi: string;
  schoolId: string;
  courseKey: string;
  semester: string;
}

interface RequestOutcome {
  response: http.HttpResponse;
  finalUrl: string;
  bodyText: string;
  statusCode: number;
}

interface CourseMeta {
  page: string;
  stuenc: string;
  workEnc: string;
  openc: string;
  referer: string;
}

export interface WebTransportResponse {
  ok: boolean;
  statusCode: number;
  finalUrl: string;
  bodyText: string;
  error?: string;
}

export type WebTransportHandler = (
  url: string,
  method: string,
  body: string,
  referer: string
) => Promise<WebTransportResponse | undefined>;

export interface ChaoxingSessionSnapshot {
  cookies: ChaoxingCookieRecord[];
  portalBase: string;
  connected: boolean;
  savedAt: number;
}

/** 官方页面（应用内 WebView）登录完成后，从系统 WebView Cookie 管理器中取回的会话条目。 */
export interface BrowserCookieEntry {
  name: string;
  value: string;
  domain: string;
  path: string;
  secure: boolean;
}

export interface ChaoxingPollResult {
  state: string;
  message: string;
}

export interface ChaoxingSyncResult {
  tasks: TaskItem[];
  courseCount: number;
  /** 本次完整读取（作业、考试与章节均无异常）的课程数。 */
  readCourses: number;
  errors: string[];
  /** 本轮被学习通安全验证/限流拦截而提前停止（已读到的任务仍然有效）。 */
  blocked: boolean;
  complete: boolean;
  /** 若触发 HTTP 202 排队限流，记录冷静期截止毫秒时间戳（0 表示未限流）。 */
  busyUntil: number;
  /** 经在线探针二次核验后确认登录态确实已失效。 */
  authExpired: boolean;
  rest: Record<string, ChaoxingRestRecord>;
  notices: ChaoxingNoticeItem[];
  scannedCourseKeys: string[];
  skippedCourses: number;
}

/**
 * 学习通官方站点直连客户端。
 * 账号 Cookie 默认驻留在当前进程内存；只有用户明确开启后台记住登录时，
 * 才由 SessionVault 单独写入 AssetStoreKit 安全资产。永不写入 Preferences、JSON 备份或日志。
 * 本客户端只读取课程、作业、考试、章节进度、课堂活动与收件箱，不执行签到、刷课、答题或提交。
 */
export class ChaoxingService {
  private cookies: ChaoxingCookieRecord[] = [];
  private qrUuid: string = '';
  private qrEnc: string = '';
  private qrOrigin: string = PASSPORT_ORIGINS[0];
  private qrPageUrl: string = '';
  private portalBase: string = PORTAL_BASES[0];
  private connected: boolean = false;
  private operationBusy: boolean = false;
  private lastCourseCandidates: number = 0;
  private lastBlockedUrl: string = '';
  private lastRequestAt: number = 0;
  private busyUntil: number = 0;
  private reachCachedAt: number = 0;
  private reachCachedVal: boolean | undefined = undefined;
  private webTransport: WebTransportHandler | undefined = undefined;

  /** 注册同内核 ArkWeb 传输器：登录后所有同步请求复用与 9010 安全验证完全一致的浏览器内核与 Cookie 罐。 */
  setWebTransport(handler: WebTransportHandler | undefined): void {
    this.webTransport = handler;
  }

  isConnected(): boolean {
    return this.connected;
  }

  isBusy(): boolean {
    return this.operationBusy;
  }

  /** 最近一次被 9010 安全验证拦截的页面地址，用于引导用户到官方页面完成验证。 */
  getLastBlockedUrl(): string {
    return this.lastBlockedUrl;
  }

  /** 当前会话是否处于“被安全验证拦截、待用户完成验证”的状态。 */
  hasSecurityBlock(): boolean {
    return this.lastBlockedUrl.length > 0;
  }

  /** 若触发 HTTP 202 排队限流，返回冷静期截止时间戳（毫秒）。 */
  getBusyUntil(): number {
    return this.busyUntil;
  }

  /** 当前是否处于 HTTP 202 限流冷静期内。 */
  isBusyCoolingDown(): boolean {
    return this.busyUntil > Date.now();
  }

  /** 清除限流冷静期标记（例如用户重新完成官方验证/登录后）。 */
  clearBusyCooldown(): void {
    this.busyUntil = 0;
  }

  /** Export only the active login session for optional secure AssetStore persistence. */
  getSessionSnapshot(): ChaoxingSessionSnapshot {
    const now: number = Date.now();
    const active: ChaoxingCookieRecord[] = this.cookies.filter((cookie: ChaoxingCookieRecord) =>
      cookie.expiresAt <= 0 || cookie.expiresAt > now);
    return {
      cookies: active.map((cookie: ChaoxingCookieRecord): ChaoxingCookieRecord => ({
        name: cookie.name,
        value: cookie.value,
        domain: cookie.domain,
        path: cookie.path,
        secure: cookie.secure,
        expiresAt: cookie.expiresAt
      })),
      portalBase: this.portalBase,
      connected: this.connected,
      savedAt: now
    };
  }

  /** Restore a session previously saved with explicit user consent in system AssetStore. */
  restoreSession(snapshot: ChaoxingSessionSnapshot): boolean {
    if (snapshot === undefined || snapshot === null || !snapshot.connected || !Array.isArray(snapshot.cookies)) {
      return false;
    }
    const restored: ChaoxingCookieRecord[] = [];
    const now: number = Date.now();
    for (const item of snapshot.cookies) {
      if (item === undefined || item === null || typeof item.name !== 'string' ||
        typeof item.value !== 'string' || typeof item.domain !== 'string' ||
        typeof item.path !== 'string') {
        continue;
      }
      const domain: string = item.domain.toLowerCase().replace(/^\./, '');
      const trusted: boolean = domain === 'chaoxing.com' || domain.endsWith('.chaoxing.com') ||
        domain === 'xuexitong.com' || domain.endsWith('.xuexitong.com');
      if (!trusted || item.name.length === 0 || item.value.length === 0 ||
        (item.expiresAt > 0 && item.expiresAt <= now)) {
        continue;
      }
      restored.push({
        name: item.name,
        value: item.value,
        domain: item.domain,
        path: item.path.length > 0 ? item.path : '/',
        secure: item.secure === true,
        expiresAt: Number.isFinite(item.expiresAt) ? item.expiresAt : 0
      });
    }
    if (restored.length === 0) {
      return false;
    }
    const portal: string = snapshot.portalBase;
    if (portal !== PORTAL_BASES[0] && portal !== PORTAL_BASES[1]) {
      return false;
    }
    this.cookies = restored;
    this.portalBase = portal;
    this.connected = true;
    return true;
  }

  /**
   * 采用用户在“应用内官方网页”完成登录（含滑块、短信、扫码）后产生的会话 Cookie
   * （由系统 WebView 的 Cookie 管理器读出）。只接受学习通 HTTPS 域名；Cookie 值仅驻留内存，不写日志。
   * 回验门户页确已登录后返回 true，并建立与原生登录一致的会话状态。
   */
  async adoptBrowserCookies(entries: BrowserCookieEntry[]): Promise<boolean> {
    if (this.operationBusy) {
      throw new Error('已有学习通请求正在执行，请稍后重试。');
    }
    const collected: ChaoxingCookieRecord[] = [];
    let hasXuexitong: boolean = false;
    let hasChaoxing: boolean = false;
    for (const entry of entries) {
      const domain: string = entry.domain.toLowerCase().replace(/^\./, '');
      if (!this.isTrustedHost(domain) || entry.name.length === 0 || entry.value.length === 0) {
        continue;
      }
      if (domain.endsWith('xuexitong.com')) {
        hasXuexitong = true;
      } else {
        hasChaoxing = true;
      }
      const path: string = entry.path.length > 0 ? entry.path : '/';
      let replaced: boolean = false;
      for (let index = 0; index < collected.length; index += 1) {
        if (collected[index].name === entry.name && collected[index].domain === domain &&
          collected[index].path === path) {
          collected[index].value = entry.value;
          replaced = true;
          break;
        }
      }
      if (!replaced) {
        collected.push({
          name: entry.name, value: entry.value, domain: domain, path: path,
          secure: entry.secure === true, expiresAt: 0
        });
      }
    }
    if (collected.length === 0) {
      return false;
    }
    // 保留已有会话中不冲突的 Cookie，再用 WebView 最新 Cookie 覆盖合并，避免丢失子域会话。
    const mergedCookies: ChaoxingCookieRecord[] = [];
    for (const old of this.cookies) {
      mergedCookies.push(old);
    }
    for (const item of collected) {
      let replaced: boolean = false;
      for (let index = 0; index < mergedCookies.length; index += 1) {
        if (mergedCookies[index].name === item.name &&
          mergedCookies[index].domain === item.domain &&
          mergedCookies[index].path === item.path) {
          mergedCookies[index] = item;
          replaced = true;
          break;
        }
      }
      if (!replaced) {
        mergedCookies.push(item);
      }
    }
    const previousCookies: ChaoxingCookieRecord[] = this.cookies;
    this.cookies = mergedCookies;
    this.connected = false;
    this.lastBlockedUrl = '';
    this.busyUntil = 0;
    this.reachCachedAt = 0;
    this.reachCachedVal = undefined;
    const portal: string = hasXuexitong && !hasChaoxing ? PORTAL_BASES[0] : PORTAL_BASES[1];
    this.portalBase = portal;
    this.qrOrigin = portal === PORTAL_BASES[0] ? PASSPORT_ORIGINS[0] : PASSPORT_ORIGINS[1];
    this.operationBusy = true;
    try {
      // 优先使用 notice.chaoxing.com 三态探针确认会话有效性（比门户页更稳，不易因维护/归档误判）。
      const online: boolean | undefined = await this.probeOnline(true);
      if (online === true) {
        this.connected = true;
        return true;
      }
      let portalPage: string = '';
      try {
        portalPage = await this.getText(portal, 'https://' + (portal === PORTAL_BASES[0] ? 'i.xuexitong.com' : 'i.chaoxing.com') + '/');
      } catch (error) {
        if (error instanceof Error && this.isSecurityBlockError(error)) {
          this.connected = true;
          return true;
        }
        this.cookies = previousCookies;
        throw new Error(error instanceof Error ? error.message : '回验登录态失败');
      }
      if (this.looksLikeLoginPage(portalPage)) {
        this.cookies = previousCookies;
        return false;
      }
      this.connected = true;
      return true;
    } finally {
      this.operationBusy = false;
    }
  }

  private isSecurityBlockError(error: Error): boolean {
    const message: string = error.message;
    return /HTTP 202|HTTP 403|HTTP 429|\b9010\b|人机验证|安全验证|访问频率限制|请求过于频繁|排队限流|冷静期|请完成.{0,8}验证/.test(message);
  }

  private isAuthError(error: Error): boolean {
    const message: string = error.message;
    return /HTTP 401|登录态已失效|重新登录|未登录|跳到登录页|会话已失效/.test(message);
  }

  /**
   * 判断响应是否真的是安全验证/限流拦截。
   * 只检查去除 script/style 后的可见文本，避免正常页面脚本中的“9010/验证”字样造成误判。
   */
  private looksLikeSecurityBlock(bodyText: string): boolean {
    if (bodyText.length === 0) {
      return false;
    }
    const plain: string = this.stripHtml(bodyText);
    if (/人机验证|安全验证|访问频率限制|请求过于频繁|请完成.{0,8}验证|请输入验证码/.test(plain)) {
      return true;
    }
    return plain.includes('9010') && /验证码|验证/.test(plain);
  }

  disconnect(): void {
    this.cookies = [];
    this.qrUuid = '';
    this.qrEnc = '';
    this.qrPageUrl = '';
    this.connected = false;
    this.lastBlockedUrl = '';
    this.busyUntil = 0;
    this.reachCachedAt = 0;
    this.reachCachedVal = undefined;
  }

  /**
   * 三态在线探针：通过 notice.chaoxing.com 消息列表接口判断学习通会话是否仍在线。
   * - true：返回合法 JSON，会话有效（即便课程列表局部异常也不冤枉会话）；
   * - false：落地 passport 域、空响应或登录页，会话确实已失效；
   * - undefined：网络不通或接口格式不可识别，不把网络问题栽赃给登录态。
   */
  async probeOnline(bypassCache: boolean = false): Promise<boolean | undefined> {
    if (!bypassCache && this.reachCachedAt > 0 && Date.now() - this.reachCachedAt < CX_REACH_CACHE_MS) {
      return this.reachCachedVal;
    }
    const form: string = 'type=0&notice_type=0&lastValue=&sort=0&folderUUID=&kw=' +
      '&startTime=&endTime=&gKw=&gName=&year=&tag=&fidsCode=&filterSenderPuids=&filterTags=';
    let outcome: RequestOutcome;
    try {
      outcome = await this.requestWithMeta(NOTICE_LIST_URL, http.RequestMethod.POST,
        form, NOTICE_REF_URL, 'application/json, text/plain, */*', false, true);
    } catch (error) {
      if (error instanceof Error && this.isAuthError(error)) {
        this.reachCachedAt = Date.now();
        this.reachCachedVal = false;
        return false;
      }
      this.reachCachedAt = Date.now();
      this.reachCachedVal = undefined;
      return undefined;
    }
    const landHost: string = this.hostOf(outcome.finalUrl);
    const trimmed: string = outcome.bodyText.trim();
    let result: boolean | undefined = undefined;
    if (/^passport\d*\./.test(landHost)) {
      result = false;
    } else if (trimmed.length === 0) {
      result = false;
    } else if (this.looksLikeLoginPage(trimmed)) {
      result = false;
    } else {
      try {
        const parsed: Object = JSON.parse(trimmed) as Object;
        const record: Record<string, Object> = this.objectValue(parsed);
        result = this.isJsonLoggedOut(record) ? false : true;
      } catch (parseError) {
        result = undefined;
      }
    }
    this.reachCachedAt = Date.now();
    this.reachCachedVal = result;
    return result;
  }

  private hostOf(url: string): string {
    const match: RegExpMatchArray | null = url.match(/^https?:\/\/([^/:?#]+)/i);
    return match !== null && match.length > 1 ? match[1].toLowerCase() : '';
  }

  private domainMatches(host: string, domain: string): boolean {
    const normalized: string = domain.toLowerCase().replace(/^\./, '');
    return host === normalized || host.endsWith('.' + normalized);
  }

  private requestPath(url: string): string {
    const match: RegExpMatchArray | null = url.match(/^https?:\/\/[^/?#]+([^?#]*)/i);
    return match !== null && match[1].length > 0 ? match[1] : '/';
  }

  private cookiePathMatches(requestPath: string, cookiePath: string): boolean {
    const path: string = cookiePath.length > 0 ? cookiePath : '/';
    return requestPath === path || requestPath.startsWith(path.endsWith('/') ? path : path + '/');
  }

  private cookieHeader(url: string): string {
    const host: string = this.hostOf(url);
    const path: string = this.requestPath(url);
    const now: number = Date.now();
    this.cookies = this.cookies.filter((cookie: ChaoxingCookieRecord) => cookie.expiresAt <= 0 || cookie.expiresAt > now);
    const pairs: string[] = [];
    for (const cookie of this.cookies) {
      if (this.domainMatches(host, cookie.domain) && this.cookiePathMatches(path, cookie.path) &&
        (!cookie.secure || url.startsWith('https://'))) {
        pairs.push(cookie.name + '=' + cookie.value);
      }
    }
    return pairs.join('; ');
  }

  private captureCookies(url: string, response: http.HttpResponse): void {
    const host: string = this.hostOf(url);
    const values: string[] = [];
    const cookieText: string = String(response.cookies ?? '');
    if (cookieText.length > 0) {
      values.push(cookieText);
    }
    const headers: Record<string, Object> = response.header as Record<string, Object>;
    if (headers !== undefined && headers !== null) {
      const keys: string[] = Object.keys(headers);
      for (const key of keys) {
        if (key.toLowerCase() === 'set-cookie') {
          values.push(String(headers[key]));
        }
      }
    }
    for (const rawGroup of values) {
      const chunks: string[] = rawGroup.split(/,(?=\s*[^;,=\s]+=)/g);
      for (const chunk of chunks) {
        const first: string = chunk.split(';')[0].trim();
        const equalAt: number = first.indexOf('=');
        if (equalAt <= 0) {
          continue;
        }
        const name: string = first.substring(0, equalAt).trim();
        const value: string = first.substring(equalAt + 1).trim();
        if (name.length === 0) {
          continue;
        }
        const domainMatch: RegExpMatchArray | null = chunk.match(/;\s*domain=([^;]+)/i);
        const pathMatch: RegExpMatchArray | null = chunk.match(/;\s*path=([^;]+)/i);
        const maxAgeMatch: RegExpMatchArray | null = chunk.match(/;\s*max-age=(-?\d+)/i);
        const expiresMatch: RegExpMatchArray | null = chunk.match(/;\s*expires=([^;]+)/i);
        const secure: boolean = /;\s*secure(?:;|$)/i.test(chunk);
        const domain: string = domainMatch !== null && domainMatch.length > 1 ? domainMatch[1].trim().toLowerCase() : host;
        const path: string = pathMatch !== null && pathMatch.length > 1 ? pathMatch[1] : '/';
        if (!this.domainMatches(host, domain)) {
          continue;
        }
        let expiresAt: number = 0;
        if (maxAgeMatch !== null && maxAgeMatch.length > 1) {
          const seconds: number = Number(maxAgeMatch[1]);
          expiresAt = seconds <= 0 ? Date.now() - 1 : Date.now() + seconds * 1000;
        } else if (expiresMatch !== null && expiresMatch.length > 1) {
          const parsedExpires: number = Date.parse(expiresMatch[1]);
          expiresAt = Number.isFinite(parsedExpires) ? parsedExpires : 0;
        }
        let replaced: boolean = false;
        for (let index = this.cookies.length - 1; index >= 0; index -= 1) {
          const old: ChaoxingCookieRecord = this.cookies[index];
          if (old.name === name && old.domain === domain && old.path === path) {
            if (expiresAt > 0 && expiresAt <= Date.now()) {
              this.cookies.splice(index, 1);
            } else {
              this.cookies[index] = {
                name: name, value: value, domain: domain, path: path, secure: secure, expiresAt: expiresAt
              };
            }
            replaced = true;
            break;
          }
        }
        if (!replaced && !(expiresAt > 0 && expiresAt <= Date.now())) {
          this.cookies.push({
            name: name, value: value, domain: domain, path: path, secure: secure, expiresAt: expiresAt
          });
        }
      }
    }
  }

  private isTrustedHost(host: string): boolean {
    return host === 'chaoxing.com' || host.endsWith('.chaoxing.com') ||
      host === 'xuexitong.com' || host.endsWith('.xuexitong.com');
  }

  /** 将 Location/脚本跳转地址解析为绝对地址；仅允许学习通可信域名，并自动将受信任域的 HTTP 升级为 HTTPS。 */
  private resolveRedirect(baseUrl: string, location: string): string {
    let target: string = location.trim();
    if (target.length === 0) {
      return '';
    }
    if (target.startsWith('//')) {
      target = 'https:' + target;
    } else if (target.startsWith('/')) {
      target = 'https://' + this.hostOf(baseUrl) + target;
    } else if (!/^https?:\/\//i.test(target)) {
      const originMatch: RegExpMatchArray | null = baseUrl.match(/^(https?:\/\/[^/]+)/i);
      const origin: string = originMatch !== null ? originMatch[1] : '';
      const basePath: string = this.requestPath(baseUrl);
      const dir: string = basePath.substring(0, basePath.lastIndexOf('/') + 1);
      target = origin + dir + target;
    }
    const host: string = this.hostOf(target);
    if (!this.isTrustedHost(host)) {
      return '';
    }
    if (target.startsWith('http://')) {
      target = 'https://' + target.substring(7);
    }
    if (!target.startsWith('https://')) {
      return '';
    }
    return target;
  }

  /**
   * 单出口学习通 HTTP 请求引擎：
   * 1) 在唯一出口强制执行 CX_REQ_GAP_MS 全局节流，杜绝单门课子请求连发；
   * 2) 跟随可信域内重定向并回传最终落地 URL（供提取 302 后的实时 stuenc 与 passport 落地检测）；
   * 3) 显式区分 HTTP 202（排队限流 + 15 分钟冷静期）、401（鉴权失效）、403/429（风控拦截）与网络错误。
   */
  private async requestWithMeta(url: string, method: http.RequestMethod = http.RequestMethod.GET,
    body: string = '', referer: string = '', accept: string = '*/*',
    binary: boolean = false, ajaxHeader: boolean = false): Promise<RequestOutcome> {
    let currentUrl: string = url.startsWith('http://') ? ('https://' + url.substring(7)) : url;
    let currentMethod: http.RequestMethod = method;
    let currentBody: string = body;
    let currentReferer: string = referer;
    for (let hop = 0; hop <= 7; hop += 1) {
      if (!currentUrl.startsWith('https://')) {
        throw new Error('安全限制：学习通请求仅允许受信任域名。');
      }
      const host: string = this.hostOf(currentUrl);
      if (!this.isTrustedHost(host)) {
        throw new Error('安全限制：拒绝访问非学习通域名。');
      }
      const targetGap: number = CX_REQ_GAP_MS + Math.floor(Math.random() * CX_REQ_JITTER_MS);
      const elapsed: number = Date.now() - this.lastRequestAt;
      if (this.lastRequestAt > 0 && elapsed < targetGap) {
        await ChaoxingService.sleep(targetGap - elapsed);
      }
      this.lastRequestAt = Date.now();

      // Option A: Route post-login non-passport sync requests through the same ArkWeb kernel as 9010 verification
      const isPassportHost: boolean = host.startsWith('passport');
      if (hop === 0 && !binary && this.connected && !isPassportHost && this.webTransport !== undefined) {
        const methodStr: string = currentMethod === http.RequestMethod.POST ? 'POST' : 'GET';
        const webRes: WebTransportResponse | undefined = await this.webTransport(
          currentUrl, methodStr, currentBody, currentReferer
        );
        if (webRes !== undefined && webRes.ok) {
          const finalUrl: string = webRes.finalUrl.length > 0 ? webRes.finalUrl : currentUrl;
          const bodyText: string = webRes.bodyText;
          const statusCode: number = webRes.statusCode > 0 ? webRes.statusCode : 200;
          if (statusCode === 202) {
            this.busyUntil = Date.now() + CX_BUSY_COOLDOWN_MS;
            this.lastBlockedUrl = finalUrl;
            throw new Error('学习通返回 HTTP 202 排队限流，已自动进入 15 分钟冷静期。');
          }
          if (statusCode === 401) {
            throw new Error('学习通登录态已失效（HTTP 401），请重新连接。');
          }
          if (statusCode === 403 || statusCode === 429 || this.looksLikeSecurityBlock(bodyText)) {
            this.lastBlockedUrl = finalUrl;
            throw new Error('学习通要求安全验证（9010），已停止后续同步；请点顶部状态栏完成官方验证。');
          }
          const dummyResp: http.HttpResponse = {
            result: bodyText,
            responseCode: statusCode,
            header: {},
            cookies: '',
            resultType: http.HttpDataType.STRING,
            performanceTiming: {
              dnsTiming: 0,
              tcpTiming: 0,
              tlsTiming: 0,
              firstSendTiming: 0,
              firstReceiveTiming: 0,
              totalFinishTiming: 0,
              redirectTiming: 0,
              responseHeaderTiming: 0,
              responseBodyTiming: 0,
              totalTiming: 0
            }
          };
          return {
            response: dummyResp,
            finalUrl: finalUrl,
            bodyText: bodyText,
            statusCode: statusCode
          };
        }
      }

      const headers: Record<string, string> = {
        'User-Agent': USER_AGENT,
        'Accept': accept,
        'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8'
      };
      const cookie: string = this.cookieHeader(currentUrl);
      if (cookie.length > 0) {
        headers['Cookie'] = cookie;
      }
      if (currentReferer.length > 0) {
        headers['Referer'] = currentReferer;
      }
      if (ajaxHeader || currentMethod === http.RequestMethod.POST) {
        headers['X-Requested-With'] = 'XMLHttpRequest';
      }
      if (currentMethod === http.RequestMethod.POST) {
        headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
      }
      const options: http.HttpRequestOptions = {
        method: currentMethod,
        header: headers,
        connectTimeout: 15000,
        readTimeout: 20000,
        usingCache: false,
        expectDataType: binary ? http.HttpDataType.ARRAY_BUFFER : http.HttpDataType.STRING
      };
      if (currentBody.length > 0) {
        options.extraData = currentBody;
      }
      const client: http.HttpRequest = http.createHttp();
      let response: http.HttpResponse;
      try {
        response = await client.request(currentUrl, options);
      } catch (error) {
        const message: string = error instanceof Error ? error.message : String(error);
        throw new Error(message.length > 0 ? message : '连不上学习通：网络未连通或校园网尚未认证。');
      } finally {
        client.destroy();
      }
      this.captureCookies(currentUrl, response);
      const responseCode: number = Number(response.responseCode);
      if (responseCode === 301 || responseCode === 302 || responseCode === 303 || responseCode === 307 || responseCode === 308) {
        const location: string = this.responseHeader(response, 'location');
        const nextUrl: string = this.resolveRedirect(currentUrl, location);
        if (nextUrl.length > 0 && nextUrl !== currentUrl) {
          currentReferer = currentUrl;
          currentUrl = nextUrl;
          currentMethod = http.RequestMethod.GET;
          currentBody = '';
          continue;
        }
        throw new Error(`学习通请求被重定向（HTTP ${responseCode}），未能跟随到有效地址。`);
      }
      if (responseCode === 202) {
        this.busyUntil = Date.now() + CX_BUSY_COOLDOWN_MS;
        this.lastBlockedUrl = currentUrl;
        hilog.warn(0x0000, 'ChadianLocal', 'chaoxing rate queue http=202 at %{public}s', currentUrl);
        throw new Error('学习通排队限流（HTTP 202），查得太频繁，已暂停请求并进入 15 分钟冷静期。');
      }
      if (responseCode === 401) {
        throw new Error('学习通登录态已失效（HTTP 401），请重新连接学习通。');
      }
      if (responseCode === 403 || responseCode === 429) {
        this.lastBlockedUrl = currentUrl;
        hilog.warn(0x0000, 'ChadianLocal', 'security block http=%{public}d at %{public}s', responseCode, currentUrl);
        throw new Error(`学习通拒绝请求（HTTP ${responseCode}），可能触发验证码或访问频率限制。已停止请求，不会绕过平台安全验证。`);
      }
      const bodyText: string = typeof response.result === 'string' ? response.result : '';
      if (this.looksLikeSecurityBlock(bodyText)) {
        hilog.warn(0x0000, 'ChadianLocal', 'security block at %{public}s code=%{public}d len=%{public}d snippet=%{public}s',
          currentUrl, responseCode, bodyText.length, this.responseSnippet(bodyText));
        this.lastBlockedUrl = currentUrl;
        throw new Error('学习通要求安全验证或限制访问，已停止自动请求。请在学习通官方页面完成验证后重新连接。');
      }
      if (responseCode === 0) {
        throw new Error('连不上学习通：网络未连通或校园网尚未认证。');
      }
      if (responseCode < 200 || responseCode >= 400) {
        throw new Error(`学习通服务器返回 HTTP ${responseCode}，请稍后再试。`);
      }
      return {
        response: response,
        finalUrl: currentUrl,
        bodyText: bodyText,
        statusCode: responseCode
      };
    }
    throw new Error('学习通请求重定向次数过多，已停止。');
  }

  private async request(url: string, method: http.RequestMethod = http.RequestMethod.GET,
    body: string = '', referer: string = '', accept: string = '*/*',
    binary: boolean = false): Promise<http.HttpResponse> {
    const outcome: RequestOutcome = await this.requestWithMeta(url, method, body, referer, accept, binary, false);
    return outcome.response;
  }

  private responseText(response: http.HttpResponse): string {
    if (typeof response.result === 'string') {
      return response.result;
    }
    if (response.result instanceof ArrayBuffer) {
      return util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(response.result));
    }
    return String(response.result ?? '');
  }

  private encodeForm(values: QueryPair[]): string {
    const parts: string[] = [];
    for (const item of values) {
      parts.push(encodeURIComponent(item.key) + '=' + encodeURIComponent(item.value));
    }
    return parts.join('&');
  }

  private queryUrl(base: string, values: QueryPair[]): string {
    const parts: string[] = [];
    for (const item of values) {
      parts.push(encodeURIComponent(item.key) + '=' + encodeURIComponent(item.value));
    }
    return base + (base.indexOf('?') >= 0 ? '&' : '?') + parts.join('&');
  }

  private htmlDecode(value: string): string {
    return value.replace(/&nbsp;/gi, ' ').replace(/&amp;/gi, '&').replace(/&quot;/gi, '"')
      .replace(/&#39;|&apos;/gi, "'").replace(/&lt;/gi, '<').replace(/&gt;/gi, '>')
      .replace(/&#(\d+);/g, (_whole: string, numberText: string): string => String.fromCharCode(Number(numberText)));
  }

  private parseAttributes(tag: string): Record<string, string> {
    const attrs: Record<string, string> = {};
    const pattern: RegExp = /([a-zA-Z_:][a-zA-Z0-9:_.-]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/g;
    let match: RegExpExecArray | null = pattern.exec(tag);
    while (match !== null) {
      attrs[match[1].toLowerCase()] = this.htmlDecode(match[2] ?? match[3] ?? match[4] ?? '').trim();
      match = pattern.exec(tag);
    }
    return attrs;
  }

  private stripHtml(value: string): string {
    return this.htmlDecode(value.replace(/<script[\s\S]*?<\/script>|<style[\s\S]*?<\/style>/gi, ' ')
      .replace(/<[^>]+>/g, ' ')).replace(/[\t\r\n ]+/g, ' ').trim();
  }

  private responseHeader(response: http.HttpResponse, headerName: string): string {
    const headers: Record<string, Object> = response.header as Record<string, Object>;
    if (headers === undefined || headers === null) {
      return '';
    }
    const target: string = headerName.toLowerCase();
    for (const key of Object.keys(headers)) {
      if (key.toLowerCase() === target) {
        return String(headers[key]);
      }
    }
    return '';
  }

  private hiddenValue(page: string, name: string): string {
    const inputs: RegExp = /<input\b[^>]*>/gi;
    let match: RegExpExecArray | null = inputs.exec(page);
    while (match !== null) {
      const tag: string = match[0];
      const idMatch: RegExpMatchArray | null = tag.match(/\bid\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i);
      const nameMatch: RegExpMatchArray | null = tag.match(/\bname\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i);
      const valueMatch: RegExpMatchArray | null = tag.match(/\bvalue\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i);
      const idValue: string = idMatch === null ? '' : (idMatch[1] ?? idMatch[2] ?? idMatch[3] ?? '');
      const nameValue: string = nameMatch === null ? '' : (nameMatch[1] ?? nameMatch[2] ?? nameMatch[3] ?? '');
      if (idValue === name || nameValue === name) {
        const raw: string = valueMatch === null ? '' : (valueMatch[1] ?? valueMatch[2] ?? valueMatch[3] ?? '');
        return this.htmlDecode(raw.trim());
      }
      match = inputs.exec(page);
    }
    return '';
  }

  private async getText(url: string, referer: string = ''): Promise<string> {
    const response: http.HttpResponse = await this.request(url, http.RequestMethod.GET, '', referer,
      'text/html,application/xhtml+xml,application/json, text/plain, */*');
    return this.responseText(response);
  }

  async beginQrLogin(): Promise<ArrayBuffer> {
    if (this.operationBusy) {
      throw new Error('已有学习通请求正在执行，请稍后重试。');
    }
    // Use the platform's generic QR login context. The app does not ask users to select a unit/FID.
    const loginContext: string = '-1';
    this.operationBusy = true;
    this.disconnect();
    try {
      const attempts: string[] = [];
      let selectedOrigin: string = '';
      let selectedPage: string = '';
      let uuid: string = '';
      let enc: string = '';
      for (const origin of PASSPORT_ORIGINS) {
        const refer: string = origin.indexOf('xuexitong.com') >= 0 ? 'https://i.xuexitong.com/' : 'https://i.chaoxing.com/';
        for (const path of ['/login', '/mlogin']) {
          const url: string = this.queryUrl(origin + path, [
            { key: 'fid', value: loginContext },
            { key: 'newversion', value: 'true' },
            { key: 'refer', value: refer }
          ]);
          try {
            const page: string = await this.getText(url, refer);
            const pageUuid: string = this.hiddenValue(page, 'uuid');
            const pageEnc: string = this.hiddenValue(page, 'enc');
            if (pageUuid.length > 0 && pageEnc.length > 0) {
              selectedOrigin = origin;
              selectedPage = origin + path;
              uuid = pageUuid;
              enc = pageEnc;
              break;
            }
            if (this.looksLikeSecurityBlock(page)) {
              throw new Error('学习通登录页面要求安全验证，已停止自动操作。');
            }
            attempts.push(origin + path + ' 未返回扫码参数');
          } catch (error) {
            if (error instanceof Error && this.isSecurityBlockError(error)) {
              throw new Error(error.message);
            }
            attempts.push(origin + path + ' 请求失败');
          }
        }
        if (uuid.length > 0 && enc.length > 0) {
          break;
        }
      }
      if (uuid.length === 0 || enc.length === 0 || selectedOrigin.length === 0) {
        throw new Error('学习通没有返回二维码挑战参数。' + attempts.slice(0, 3).join('；') + '。请稍后重试或先在学习通官方页面确认账号状态。');
      }
      const qrUrl: string = this.queryUrl(selectedOrigin + '/createqr', [
        { key: 'uuid', value: uuid },
        { key: 'fid', value: loginContext }
      ]);
      const qrResponse: http.HttpResponse = await this.request(qrUrl, http.RequestMethod.GET, '', selectedPage, 'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8', true);
      if (!(qrResponse.result instanceof ArrayBuffer)) {
        throw new Error('学习通二维码接口没有返回图片数据，请检查网络或登录页是否变化。');
      }
      const bytes: ArrayBuffer = qrResponse.result as ArrayBuffer;
      if (bytes.byteLength < 100) {
        throw new Error('学习通二维码图片数据异常，请刷新后重试。');
      }
      // 校验图片魔数：PNG / JPEG / GIF / SVG 文本。返回 HTML 说明登录页被重定向到错误页。
      const head: Uint8Array = new Uint8Array(bytes.slice(0, 8));
      const isPng: boolean = head.length >= 4 && head[0] === 0x89 && head[1] === 0x50 && head[2] === 0x4E && head[3] === 0x47;
      const isJpeg: boolean = head.length >= 3 && head[0] === 0xFF && head[1] === 0xD8 && head[2] === 0xFF;
      const isGif: boolean = head.length >= 3 && head[0] === 0x47 && head[1] === 0x49 && head[2] === 0x46;
      const isSvg: boolean = head.length >= 5 && head[0] === 0x3C && head[1] === 0x73 && head[2] === 0x76 && head[3] === 0x67;
      if (!isPng && !isJpeg && !isGif && !isSvg) {
        throw new Error('学习通二维码接口返回的不是图片，可能登录页被重定向或要求安全验证。请稍后重试，或改用账号密码/验证码登录。');
      }
      this.qrUuid = uuid;
      this.qrEnc = enc;
      this.qrOrigin = selectedOrigin;
      this.qrPageUrl = selectedPage;
      return bytes;
    } finally {
      this.operationBusy = false;
    }
  }

  private utf8Bytes(value: string): Uint8Array {
    const encoder: util.TextEncoder = new util.TextEncoder();
    const dest: Uint8Array = new Uint8Array(value.length * 4 + 8);
    const info: util.EncodeIntoUint8ArrayInfo = encoder.encodeIntoUint8Array(value, dest);
    return dest.slice(0, info.written);
  }

  /**
   * 与学习通官网移动端登录页（passport2-static …/js/fanya/mobile/login.js）一致的字段加密：
   * AES-128-CBC / PKCS7，key 与 iv 同为官网页面 JS 中的公开传输密钥，输出 Base64。
   * 该密钥是页面公开常量，并非用户凭据；加密结果只在本次请求体中出现，不落盘、不写日志。
   */
  private async encryptLoginField(value: string): Promise<string> {
    if (!canIUse('SystemCapability.Security.CryptoFramework')) {
      throw new Error('当前设备不支持加密框架，请改用学习通官方登录页完成登录。');
    }
    try {
      const keyBytes: Uint8Array = this.utf8Bytes('u2oh6Vu^HWe4_AES');
      const keyBlob: cryptoFramework.DataBlob = { data: keyBytes };
      const generator: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES128');
      const key: cryptoFramework.SymKey = await generator.convertKey(keyBlob);
      const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES128|CBC|PKCS7');
      const ivSpec: cryptoFramework.IvParamsSpec = { algName: 'IvParamsSpec', iv: { data: keyBytes } };
      await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, key, ivSpec);
      const plainBlob: cryptoFramework.DataBlob = { data: this.utf8Bytes(value) };
      const output: cryptoFramework.DataBlob = await cipher.doFinal(plainBlob);
      const base64: util.Base64Helper = new util.Base64Helper();
      return base64.encodeToStringSync(output.data);
    } catch (error) {
      const detail: string = error instanceof Error ? error.message : String(error);
      throw new Error(`登录参数加密失败：${detail}`);
    }
  }

  private loginErrorMessage(serverMessage: string): string {
    const message: string = serverMessage.trim();
    if (message.length === 0) {
      return '登录失败，请检查账号和密码后重试。';
    }
    if (message === '密码错误' || message === '用户名或密码错误') {
      return '手机号或密码错误';
    }
    if (/验证码|验证|滑块|人机/.test(message)) {
      return '学习通要求完成安全验证，已停止自动登录。请在学习通官方页面完成验证后重试。';
    }
    return message;
  }

  /**
   * 账号密码登录，流程与参数完全对齐学习通官网移动端登录页（passport2 /mlogin → /fanyalogin）：
   * 1) 打开登录页读取隐藏字段 t / refer；2) t=true 时用页面公开传输密钥加密 uname、password；
   * 3) 提交 fid=-1 的通用登录上下文（不询问机构/FID）；4) 按返回的 url 回跳建立会话。
   * 密码只存在于本次调用的局部变量中，不写入任何存储、日志或备份；遇到验证码/二次验证即停止，不绕过。
   */
  async loginByPassword(account: string, password: string): Promise<string> {
    const uname: string = account.trim();
    if (uname.length === 0) {
      throw new Error('请输入手机号/超星号');
    }
    if (password.length === 0) {
      throw new Error('请输入密码');
    }
    if (this.operationBusy) {
      throw new Error('已有学习通请求正在执行，请稍后重试。');
    }
    this.operationBusy = true;
    this.disconnect();
    const failures: string[] = [];
    let lastMessage: string = '';
    try {
      for (const origin of PASSPORT_ORIGINS) {
        const referTarget: string = origin.indexOf('xuexitong.com') >= 0 ? 'https://i.xuexitong.com/' : 'https://i.chaoxing.com/';
        const loginUrl: string = this.queryUrl(origin + '/mlogin', [
          { key: 'fid', value: '-1' },
          { key: 'newversion', value: 'true' },
          { key: 'refer', value: referTarget }
        ]);
        try {
          const page: string = await this.getText(loginUrl, referTarget);
          if (this.looksLikeSecurityBlock(page)) {
            throw new Error('学习通要求安全验证或限制访问，已停止自动请求。请在官方页面完成验证后重新连接。');
          }
          const transfer: string = this.hiddenValue(page, 't') || 'true';
          const hiddenRefer: string = this.hiddenValue(page, 'refer');
          const referValue: string = hiddenRefer.length > 0 ? hiddenRefer : encodeURIComponent(referTarget);
          let formUname: string = uname;
          let formPassword: string = password;
          if (transfer === 'true') {
            formUname = await this.encryptLoginField(uname);
            formPassword = await this.encryptLoginField(password);
          }
          const response: http.HttpResponse = await this.request(origin + '/fanyalogin', http.RequestMethod.POST,
            this.encodeForm([
              { key: 'fid', value: '-1' },
              { key: 'uname', value: formUname },
              { key: 'password', value: formPassword },
              { key: 'refer', value: referValue },
              { key: 't', value: transfer },
              { key: 'doubleFactorLogin', value: '0' },
              { key: 'forbidotherlogin', value: '0' },
              { key: 'independentId', value: '0' },
              { key: 'independentNameId', value: '0' }
            ]), loginUrl, 'application/json, text/javascript, */*; q=0.01');
          const payload: Record<string, Object> = this.parseQrPayload(this.responseText(response));
          const rawStatus: Object = payload['status'] ?? false;
          const accepted: boolean = rawStatus === true || String(rawStatus).toLowerCase() === 'true';
          if (accepted) {
            const twoFactor: Object = payload['containTwoFactorLogin'] ?? false;
            if (twoFactor === true || String(twoFactor).toLowerCase() === 'true') {
              throw new Error('该账号已开启二次验证，请在浏览器打开学习通官网完成验证，或改用扫码登录。');
            }
            let returned: string = String(payload['url'] ?? '');
            try {
              returned = decodeURIComponent(returned);
            } catch (error) {
              // Keep the original server value; the domain allowlist below still validates it.
            }
            const target: string = returned.startsWith('https://') ? returned :
              (returned.startsWith('//') ? 'https:' + returned : origin + '/' + returned.replace(/^\//, ''));
            const host: string = this.hostOf(target);
            if (!this.isTrustedHost(host)) {
              throw new Error('登录回跳地址不属于学习通域名，已阻止登录。');
            }
            await this.getText(target, loginUrl);
            this.portalBase = host.endsWith('.xuexitong.com') ? PORTAL_BASES[0] : PORTAL_BASES[1];
            const portalPage: string = await this.getText(this.portalBase, target);
            if (this.looksLikeLoginPage(portalPage)) {
              throw new Error('学习通已接受登录请求，但门户没有建立有效登录态，请稍后重试或改用扫码登录。');
            }
            this.connected = true;
            this.qrOrigin = origin;
            return '学习通账号已连接，将读取当前账号可见的全部课程和任务。';
          }
          const message: string = String(payload['msg2'] ?? payload['msg'] ?? '');
          lastMessage = this.loginErrorMessage(message);
          // 账号或密码类错误与镜像域无关，直接反馈；其余情况再尝试下一个官方入口。
          if (/账号|密码|用户名|冻结|锁定|禁用|频繁/.test(lastMessage)) {
            throw new Error(lastMessage);
          }
          failures.push(lastMessage);
        } catch (error) {
          if (error instanceof Error) {
            if (this.isSecurityBlockError(error) || /二次验证|已阻止登录|有效登录态|手机号或密码错误|请输入/.test(error.message)) {
              throw new Error(error.message);
            }
            failures.push(error.message);
          } else {
            failures.push('登录请求失败');
          }
        }
      }
      if (lastMessage.length > 0) {
        throw new Error(lastMessage);
      }
      throw new Error('学习通登录失败。' + failures.slice(0, 2).join('；') + '。请稍后重试或改用扫码登录。');
    } finally {
      this.operationBusy = false;
    }
  }

  private parseQrPayload(raw: string): Record<string, Object> {
    let content: string = raw.trim();
    const callbackMatch: RegExpMatchArray | null = content.match(/^[^(]+\(([\s\S]*)\);?$/);
    if (callbackMatch !== null && callbackMatch.length > 1) {
      content = callbackMatch[1].trim();
    }
    return JSON.parse(content) as Record<string, Object>;
  }

  /**
   * 短信验证码登录（官网 /mlogin?loginType=2 同款流程）：
   * 1) booleanCode 检查短信发送上限；2) isPhoneExist 确认手机号已注册；
   * 3) phonecode 请求官方下发短信（官方要求滑块 validate，缺失时明确提示到官方页面完成）；
   * 4) fanyaloginbycode 提交（verCode 用官网公开传输密钥 AES 加密）。
   * 验证码只存在于本次调用的局部变量中，不写入任何存储、日志或备份。
   */
  async requestSmsCode(phone: string): Promise<string> {
    const uname: string = phone.trim();
    if (!/^\d{11}$/.test(uname)) {
      throw new Error('请输入 11 位手机号');
    }
    if (this.operationBusy) {
      throw new Error('已有学习通请求正在执行，请稍后重试。');
    }
    this.operationBusy = true;
    // 短信流程使用独立的官方会话，先清掉旧会话 Cookie，避免 isPhoneExist 等接口被旧登录态干扰。
    this.disconnect();
    try {
      const origin: string = PASSPORT_ORIGINS[1];
      const loginPageUrl: string = this.queryUrl(origin + '/mlogin', [
        { key: 'fid', value: '-1' },
        { key: 'newversion', value: 'true' },
        { key: 'refer', value: 'https://i.chaoxing.com/' },
        { key: 'loginType', value: '2' }
      ]);
      // 先访问验证码登录页，建立与官网一致的会话上下文。
      const loginPage: string = await this.getText(loginPageUrl, 'https://i.chaoxing.com/');
      if (this.looksLikeSecurityBlock(loginPage)) {
        throw new Error('学习通要求安全验证或限制访问，已停止自动请求。请在官方页面完成验证后再试，或改用账号密码/扫码登录。');
      }
      // 1) 短信上限检查：返回 "alert" 表示今日已达上限。
      const limitResponse: http.HttpResponse = await this.request(
        origin + '/num/booleanCode?key=' + encodeURIComponent(uname) + '&type=1',
        http.RequestMethod.POST, '', loginPageUrl, '*/*');
      const limitText: string = this.responseText(limitResponse).trim();
      if (limitText === 'alert') {
        throw new Error('发送失败，超出今日短信发送上限，请改用账号密码或扫码登录。');
      }
      if (this.looksLikeSecurityBlock(limitText)) {
        throw new Error('学习通要求安全验证或限制访问，已停止自动请求。请在官方页面完成验证后再试，或改用账号密码/扫码登录。');
      }
      // 2) 手机号存在性检查：官网脚本仅在返回字符串 "true" 时继续。
      //    该接口偶尔会被网关重定向到错误页，此时不能据此断言“未注册”，应继续尝试发送短信，
      //    由短信接口给出权威结果（例如要求滑块验证）。
      try {
        const existResponse: http.HttpResponse = await this.request(
          origin + '/isPhoneExist?phone=' + encodeURIComponent(uname),
          http.RequestMethod.POST, '', loginPageUrl, '*/*');
        const existText: string = this.responseText(existResponse).trim().toLowerCase();
        if (existText === 'false') {
          throw new Error('该手机号尚未注册学习通，请先注册或改用其他登录方式。');
        }
      } catch (error) {
        if (error instanceof Error && error.message.indexOf('尚未注册') >= 0) {
          throw new Error(error.message);
        }
        // 接口不可用时继续尝试发送短信，由下一步给出准确提示。
      }
      // 3) 请求下发短信。官方要求滑块验证串 validate；缺失时服务端返回“验证串为空”。
      const sendUrl: string = this.queryUrl(origin + '/num/phonecode', [
        { key: 'phone', value: uname },
        { key: 'code', value: '' },
        { key: 'type', value: '1' },
        { key: 'needcode', value: 'true' },
        { key: 'countrycode', value: '86' },
        { key: 'validate', value: '' },
        { key: 'fid', value: '-1' }
      ]);
      const sendResponse: http.HttpResponse = await this.request(sendUrl, http.RequestMethod.GET, '',
        loginPageUrl, 'application/json, text/javascript, */*; q=0.01');
      let payload: Record<string, Object>;
      try {
        payload = this.parseQrPayload(this.responseText(sendResponse));
      } catch (error) {
        throw new Error('学习通短信接口返回异常，请稍后重试。');
      }
      const ok: Object = payload['result'] ?? false;
      if (ok === true || String(ok).toLowerCase() === 'true') {
        return '验证码已发送，请注意查收短信。';
      }
      const message: string = String(payload['msg'] ?? '');
      if (message.includes('验证串') || message.includes('验证') || message.includes('滑块')) {
        throw new Error('学习通要求先完成滑块安全验证才能发送短信。请改用“打开学习通官方登录页”，在官方页面内完成滑块后发送验证码并登录。');
      }
      throw new Error(message.length > 0 ? message : '验证码发送失败，请稍后重试。');
    } finally {
      this.operationBusy = false;
    }
  }

  /**
   * 短信验证码登录提交：与官网 loginByPhoneAndCode 一致，
   * POST /fanyaloginbycode，verCode 用页面公开传输密钥 AES-128-CBC 加密后提交。
   */
  async loginBySmsCode(phone: string, smsCode: string): Promise<string> {
    const uname: string = phone.trim();
    const code: string = smsCode.trim();
    if (!/^\d{11}$/.test(uname)) {
      throw new Error('请输入 11 位手机号');
    }
    if (!/^\d{6}$/.test(code)) {
      throw new Error('请输入 6 位短信验证码');
    }
    if (this.operationBusy) {
      throw new Error('已有学习通请求正在执行，请稍后重试。');
    }
    this.operationBusy = true;
    this.disconnect();
    try {
      const origin: string = PASSPORT_ORIGINS[1];
      const loginPageUrl: string = this.queryUrl(origin + '/mlogin', [
        { key: 'fid', value: '-1' },
        { key: 'newversion', value: 'true' },
        { key: 'refer', value: 'https://i.chaoxing.com/' },
        { key: 'loginType', value: '2' }
      ]);
      const page: string = await this.getText(loginPageUrl, 'https://i.chaoxing.com/');
      if (this.looksLikeSecurityBlock(page)) {
        throw new Error('学习通要求安全验证或限制访问，已停止自动请求。请在官方页面完成验证后重新连接。');
      }
      const hiddenRefer: string = this.hiddenValue(page, 'refer');
      const referValue: string = hiddenRefer.length > 0 ? hiddenRefer : encodeURIComponent('https://i.chaoxing.com/');
      const encryptedCode: string = await this.encryptLoginField(code);
      const response: http.HttpResponse = await this.request(origin + '/fanyaloginbycode', http.RequestMethod.POST,
        this.encodeForm([
          { key: 'fid', value: '-1' },
          { key: 'uname', value: uname },
          { key: 'verCode', value: encodeURIComponent(encryptedCode) },
          { key: 'refer', value: referValue },
          { key: 'doubleFactorLogin', value: '0' },
          { key: 'independentNameId', value: '0' },
          { key: 'countrycode', value: '86' }
        ]), loginPageUrl, 'application/json, text/javascript, */*; q=0.01');
      const payload: Record<string, Object> = this.parseQrPayload(this.responseText(response));
      const rawStatus: Object = payload['status'] ?? false;
      const accepted: boolean = rawStatus === true || String(rawStatus).toLowerCase() === 'true';
      if (!accepted) {
        const message: string = String(payload['msg2'] ?? payload['msg'] ?? '');
        if (/验证码|验证/.test(message)) {
          throw new Error('短信验证码错误或已过期，请重新获取。');
        }
        throw new Error(message.length > 0 ? message : '验证码登录失败，请重试。');
      }
      const twoFactor: Object = payload['containTwoFactorLogin'] ?? false;
      if (twoFactor === true || String(twoFactor).toLowerCase() === 'true') {
        throw new Error('该账号已开启二次验证，请在浏览器打开学习通官网完成验证，或改用扫码登录。');
      }
      let returned: string = String(payload['url'] ?? '');
      try {
        returned = decodeURIComponent(returned);
      } catch (error) {
        // Keep the original server value; the domain allowlist below still validates it.
      }
      const target: string = returned.startsWith('https://') ? returned :
        (returned.startsWith('//') ? 'https:' + returned : origin + '/' + returned.replace(/^\//, ''));
      const host: string = this.hostOf(target);
      if (!this.isTrustedHost(host)) {
        throw new Error('登录回跳地址不属于学习通域名，已阻止登录。');
      }
      await this.getText(target, loginPageUrl);
      this.portalBase = host.endsWith('.xuexitong.com') ? PORTAL_BASES[0] : PORTAL_BASES[1];
      const portalPage: string = await this.getText(this.portalBase, target);
      if (this.looksLikeLoginPage(portalPage)) {
        throw new Error('学习通已接受登录请求，但门户没有建立有效登录态，请稍后重试或改用扫码登录。');
      }
      this.connected = true;
      this.qrOrigin = origin;
      return '学习通账号已连接，将读取当前账号可见的全部课程和任务。';
    } finally {
      this.operationBusy = false;
    }
  }

  /**
   * 放弃当前扫码挑战（用户关闭二维码面板 / 二维码过期）。
   * 只丢弃 uuid/enc 挑战参数，不动已建立的登录会话 Cookie。
   */
  abandonQrChallenge(): void {
    this.qrUuid = '';
    this.qrEnc = '';
  }

  async pollQrLogin(): Promise<ChaoxingPollResult> {
    if (this.qrUuid.length === 0 || this.qrEnc.length === 0) {
      throw new Error('二维码会话已失效，请重新生成。');
    }
    if (this.operationBusy) {
      // 与“等待扫码”区分开：当前有其他学习通请求在执行，本轮跳过即可。
      return { state: 'busy', message: '正在处理其他学习通请求，稍后自动重试扫码状态…' };
    }
    this.operationBusy = true;
    try {
      const origins: string[] = [this.qrOrigin];
      for (const origin of PASSPORT_ORIGINS) {
        if (origins.indexOf(origin) < 0) {
          origins.push(origin);
        }
      }
      let statusPayload: Record<string, Object> | undefined = undefined;
      let usedOrigin: string = this.qrOrigin;
      const failures: string[] = [];
      for (const origin of origins) {
        const url: string = origin + '/getauthstatus';
        try {
          const response: http.HttpResponse = await this.request(url, http.RequestMethod.POST,
            this.encodeForm([
              { key: 'enc', value: this.qrEnc },
              { key: 'uuid', value: this.qrUuid }
            ]), this.qrPageUrl,
            'application/json, text/javascript, */*; q=0.01');
          const payload: Record<string, Object> = this.parseQrPayload(this.responseText(response));
          const nested: Object | undefined = payload['data'];
          const data: Record<string, Object> = nested !== undefined && nested !== null && typeof nested === 'object' ? nested as Record<string, Object> : payload;
          if (data['status'] === undefined && data['type'] === undefined && payload['status'] === undefined && payload['type'] === undefined) {
            failures.push(origin + ' 返回格式不兼容');
            continue;
          }
          statusPayload = payload;
          usedOrigin = origin;
          break;
        } catch (error) {
          if (error instanceof Error && this.isSecurityBlockError(error)) {
            throw new Error(error.message);
          }
          failures.push(origin + ' 查询失败');
        }
      }
      if (statusPayload === undefined) {
        throw new Error('学习通扫码状态查询失败。' + failures.join('；'));
      }
      const nested: Object | undefined = statusPayload['data'];
      const data: Record<string, Object> = nested !== undefined && nested !== null && typeof nested === 'object' ? nested as Record<string, Object> : statusPayload;
      const rawStatus: Object = data['status'] ?? statusPayload['status'] ?? '';
      const stateType: string = String(data['type'] ?? statusPayload['type'] ?? '');
      const confirmed: boolean = rawStatus === true || String(rawStatus).toLowerCase() === 'true' || String(rawStatus) === '1' || String(rawStatus).toLowerCase() === 'success';
      if (confirmed) {
        let returned: string = String(data['url'] ?? statusPayload['url'] ?? '');
        try {
          returned = decodeURIComponent(returned);
        } catch (error) {
          // Keep the original server value; the domain allowlist below still validates it.
        }
        const target: string = returned.startsWith('https://') ? returned : (usedOrigin + '/' + returned.replace(/^\//, ''));
        const host: string = this.hostOf(target);
        if (!target.startsWith('https://') || !(host === 'chaoxing.com' || host.endsWith('.chaoxing.com') || host === 'xuexitong.com' || host.endsWith('.xuexitong.com'))) {
          throw new Error('扫码确认后的回跳地址不属于学习通域名，已阻止登录。');
        }
        await this.getText(target, this.qrPageUrl);
        this.portalBase = host.endsWith('.xuexitong.com') ? PORTAL_BASES[0] : PORTAL_BASES[1];
        const portalPage: string = await this.getText(this.portalBase, target);
        if (this.looksLikeLoginPage(portalPage)) {
          throw new Error('扫码已确认，但门户没有建立有效登录态。请重新扫码。');
        }
        this.connected = true;
        this.qrUuid = '';
        this.qrEnc = '';
        return { state: 'confirmed', message: '学习通账号已连接，将读取当前账号可见的全部课程和任务。' };
      }
      if (stateType === '4') {
        return { state: 'scanned', message: '已扫码，请在学习通 App 中确认登录。' };
      }
      if (stateType === '6') {
        return { state: 'cancelled', message: '扫码已取消，请重新生成二维码。' };
      }
      if (stateType === '2') {
        return { state: 'expired', message: '二维码已过期，请重新生成。' };
      }
      return { state: 'waiting', message: '等待学习通 App 扫码…' };
    } finally {
      this.operationBusy = false;
    }
  }

  private objectValue(value: Object | undefined): Record<string, Object> {
    if (value !== undefined && value !== null && typeof value === 'object') {
      return value as Record<string, Object>;
    }
    return {};
  }

  private valueText(record: Record<string, Object>, key: string, fallback: string = ''): string {
    const value: Object | undefined = record[key];
    return value === undefined || value === null ? fallback : String(value);
  }

  private detectSemester(text: string): string {
    const match: RegExpMatchArray | null = text.match(/(20\d{2})\s*[-~至]\s*(20\d{2})\s*学年\s*(春|秋|第?一|第?二)?/);
    if (match !== null) {
      return match[0].replace(/\s+/g, '');
    }
    const term: RegExpMatchArray | null = text.match(/(20\d{2})\s*年?\s*(春|秋)季?/);
    return term === null ? '' : term[0].replace(/\s+/g, '');
  }

  private extractCourses(payload: Record<string, Object>): CourseRecord[] {
    const data: Record<string, Object> = this.objectValue(payload['data']);
    const rawChannels: Object | undefined = payload['channelList'] ?? payload['channels'] ?? data['channelList'] ?? data['channels'];
    if (!Array.isArray(rawChannels)) {
      return [];
    }
    const result: CourseRecord[] = [];
    const seen: string[] = [];
    for (const rawChannel of rawChannels as Array<Object>) {
      const channel: Record<string, Object> = this.objectValue(rawChannel);
      const content: Record<string, Object> = this.objectValue(channel['content']);
      const sourceContent: Record<string, Object> = Object.keys(content).length > 0 ? content : channel;
      const courseWrapper: Record<string, Object> = this.objectValue(sourceContent['course']);
      const courseData: Object | undefined = courseWrapper['data'];
      const course: Record<string, Object> = Array.isArray(courseData) && (courseData as Array<Object>).length > 0
        ? this.objectValue((courseData as Array<Object>)[0]) : courseWrapper;
      const courseid: string = this.valueText(course, 'id', this.valueText(sourceContent, 'courseId', this.valueText(sourceContent, 'courseid')));
      const clazzid: string = this.valueText(sourceContent, 'id', this.valueText(sourceContent, 'classId', this.valueText(sourceContent, 'clazzid', this.valueText(channel, 'id'))));
      const cpi: string = this.valueText(sourceContent, 'cpi', this.valueText(channel, 'cpi', this.valueText(course, 'cpi')));
      if (courseid.length === 0 || clazzid.length === 0 || cpi.length === 0) {
        continue;
      }
      const courseKey: string = `${courseid}:${clazzid}`;
      if (seen.indexOf(courseKey) >= 0) {
        continue;
      }
      seen.push(courseKey);
      const name: string = this.valueText(course, 'name', this.valueText(sourceContent, 'name', this.valueText(sourceContent, 'courseName', this.valueText(channel, 'name', '未命名课程'))));
      const schoolId: string = this.valueText(course, 'belongSchoolId', this.valueText(sourceContent, 'belongSchoolId', this.valueText(sourceContent, 'fid')));
      const semesterText: string = `${name} ${this.valueText(sourceContent, 'termName')} ${this.valueText(sourceContent, 'schoolYear')}`;
      result.push({
        name: this.htmlDecode(name),
        courseid: courseid,
        clazzid: clazzid,
        cpi: cpi,
        schoolId: schoolId,
        courseKey: courseKey,
        semester: this.detectSemester(semesterText)
      });
    }
    return result;
  }

  private stableId(kind: string, courseKey: string, seed: string): string {
    const source: string = `${kind}|${courseKey}|${seed}`;
    let hash: number = 2166136261;
    for (let index = 0; index < source.length; index += 1) {
      hash ^= source.charCodeAt(index);
      hash = Math.imul(hash, 16777619);
    }
    return 'cx-' + (hash >>> 0).toString(36);
  }

  private makeTask(course: CourseRecord, kind: string, title: string,
    status: string, dueAt: string, startAt: string, url: string, done: boolean,
    progress: number, note: string, seed: string): TaskItem {
    const id: string = this.stableId(kind, course.courseKey, seed);
    const now: string = new Date().toISOString();
    return {
      id: id,
      title: title,
      course: course.name,
      type: taskTypeOfKind(kind),
      semester: course.semester,
      courseKey: course.courseKey,
      dueAt: dueAt,
      startAt: startAt,
      publishedAt: '',
      progress: progress,
      done: done,
      note: note,
      source: 'chaoxing',
      sourceKind: kind,
      sourceId: id,
      sourceStatus: status,
      sourceUrl: url,
      webUrl: url,
      appLink: '',
      manualOverride: false,
      createdAt: now,
      updatedAt: now
    };
  }

  private nearestDeadline(value: string): string {
    const match: RegExpMatchArray | null = value.match(/(\d{1,2})-(\d{1,2})\s+(\d{1,2}):(\d{2})/);
    if (match === null) {
      return '';
    }
    const now: Date = new Date();
    const month: number = Number(match[1]);
    const day: number = Number(match[2]);
    const hour: number = Number(match[3]);
    const minute: number = Number(match[4]);
    let date: Date = new Date(now.getFullYear(), month - 1, day, hour, minute, 0, 0);
    if (date.getTime() < now.getTime() - 180 * 86400000) {
      date = new Date(now.getFullYear() + 1, month - 1, day, hour, minute, 0, 0);
    } else if (date.getTime() > now.getTime() + 180 * 86400000) {
      date = new Date(now.getFullYear() - 1, month - 1, day, hour, minute, 0, 0);
    }
    // 输出带本地时区偏移的 ISO 串：toISOString() 会转成 UTC，
    // 在非 UTC 设备上显示层再 parse 回来虽等值，但统一本地 ISO 可避免
    // “日期只有 YYYY-MM-DD”的场景被按 UTC 解析造成跨日偏移。
    return this.toLocalIso(date);
  }

  private queryValue(url: string, aliases: string[]): string {
    const decoded: string = this.htmlDecode(url).replace(/\\u0026/gi, '&').replace(/\\x26/gi, '&');
    const question: number = decoded.indexOf('?');
    const query: string = question >= 0 ? decoded.substring(question + 1) : decoded;
    const pairs: string[] = query.split(/[&;]/);
    for (const pair of pairs) {
      const equalAt: number = pair.indexOf('=');
      if (equalAt <= 0) {
        continue;
      }
      let key: string = pair.substring(0, equalAt).trim();
      let value: string = pair.substring(equalAt + 1).trim();
      try {
        key = decodeURIComponent(key.replace(/\+/g, ' '));
        value = decodeURIComponent(value.replace(/\+/g, ' '));
      } catch (error) {
        // Keep partially encoded parameters readable for the key comparison below.
      }
      if (aliases.some((alias: string) => alias.toLowerCase() === key.toLowerCase())) {
        return value.replace(/["'\\\s);,]+$/g, '').replace(/^["'(\s]+/g, '');
      }
    }
    return '';
  }

  private courseNameFromHtml(page: string, anchorIndex: number): string {
    const nameTagPattern: RegExp = /<(p|span|div|h1|h2|h3|h4|a)\b[^>]*class\s*=\s*(["\'])[^"\']*(?:course-name|courseName|course_name|course-title|courseTitle)[^"\']*\2[^>]*>/gi;
    let match: RegExpExecArray | null = nameTagPattern.exec(page);
    let bestName: string = '';
    let bestDistance: number = Number.POSITIVE_INFINITY;
    const lowerPage: string = page.toLowerCase();
    while (match !== null) {
      const openingTag: string = match[0];
      const tagName: string = match[1].toLowerCase();
      let name: string = '';
      const titleMatch: RegExpMatchArray | null = openingTag.match(/\btitle\s*=\s*(["\'])([\s\S]*?)\1/i);
      if (titleMatch !== null && titleMatch[2].length > 0) {
        name = this.stripHtml(titleMatch[2]).trim();
      } else {
        const contentStart: number = match.index + openingTag.length;
        const closeStart: number = lowerPage.indexOf(`</${tagName}`, contentStart);
        if (closeStart > contentStart) {
          name = this.stripHtml(page.substring(contentStart, closeStart)).trim();
        }
      }
      if (name.length > 0) {
        const distance: number = Math.abs(match.index - anchorIndex);
        if (distance < bestDistance) {
          bestDistance = distance;
          bestName = name.slice(0, 160);
        }
      }
      match = nameTagPattern.exec(page);
    }
    return bestName.length > 0 ? bestName : '未命名课程';
  }

  /**
   * 课程列表页上的学校/机构编号（fid）：优先取链接或附近片段的 fid/belongSchoolId 参数，
   * 读不到时退回页面里的隐藏域；仅用于“进行中课堂活动”接口的只读查询，取不到不影响课程读取。
   */
  private schoolIdFromPage(page: string, anchorIndex: number): string {
    const snippet: string = page.substring(Math.max(0, anchorIndex - 1200), Math.min(page.length, anchorIndex + 1200));
    const fromSnippet: string = this.queryValue(snippet, ['fid', 'belongSchoolId', 'schoolId']);
    if (/^\d{1,16}$/.test(fromSnippet)) {
      return fromSnippet;
    }
    const hiddenFid: string = this.hiddenValue(page, 'fid');
    if (/^\d{1,16}$/.test(hiddenFid)) {
      return hiddenFid;
    }
    const meta: RegExpMatchArray | null = page.match(/["'](?:belongSchoolId|schoolId|fid)["']?\s*[:=]\s*["']?(\d{1,16})["']?/i);
    return meta !== null ? meta[1] : '';
  }

  private courseFromLink(rawLink: string, page: string, anchorIndex: number): CourseRecord | undefined {
    let link: string = this.htmlDecode(rawLink).replace(/\\\//g, '/').replace(/\\u0026/gi, '&').replace(/\\x26/gi, '&');
    // Different portal versions use different route names; identify a course link by its
    // required course/class/cpi parameters instead of depending on one fixed pathname.
    try {
      link = decodeURIComponent(link);
    } catch (error) {
      // HTML links are frequently partially encoded; parse the readable form.
    }
    const courseid: string = this.queryValue(link, ['courseid', 'courseId', 'course_id']);
    const clazzid: string = this.queryValue(link, ['clazzid', 'classId', 'classid', 'clazzId', 'class_id']);
    const cpi: string = this.queryValue(link, ['cpi', 'courseCpi', 'course_cpi']);
    if (!/^\d{1,16}$/.test(courseid) || !/^\d{1,16}$/.test(clazzid) || cpi.length === 0) {
      return undefined;
    }
    const courseKey: string = `${courseid}:${clazzid}`;
    const name: string = this.courseNameFromHtml(page, anchorIndex);
    const schoolId: string = this.schoolIdFromPage(page, anchorIndex);
    return {
      name: name,
      courseid: courseid,
      clazzid: clazzid,
      cpi: cpi,
      schoolId: schoolId,
      courseKey: courseKey,
      semester: this.detectSemester(this.stripHtml(page.substring(Math.max(0, anchorIndex - 900),
        Math.min(page.length, anchorIndex + 2600))))
    };
  }

  private extractCoursesFromHtml(page: string): CourseRecord[] {
    const result: CourseRecord[] = [];
    const seen: string[] = [];
    this.lastCourseCandidates = 0;
    const addLink = (rawLink: string, index: number): void => {
      const candidateText: string = this.htmlDecode(rawLink).replace(/\\\//g, '/').replace(/\\u0026/gi, '&').replace(/\\x26/gi, '&');
      if (/(?:courseid|courseId)\s*=/i.test(candidateText) &&
        /(?:clazzid|classid|classId)\s*=/i.test(candidateText) && /cpi\s*=/i.test(candidateText)) {
        this.lastCourseCandidates += 1;
      }
      const course: CourseRecord | undefined = this.courseFromLink(rawLink, page, index);
      if (course === undefined) {
        return;
      }
      const identity: string = course.courseKey;
      if (seen.indexOf(identity) >= 0) {
        return;
      }
      seen.push(identity);
      result.push(course);
    };

    const attrsPattern: RegExp = /(?:href|data-href|data-url|data-course-url|onclick)\s*=\s*(["'])([\s\S]*?)\1/gi;
    let attrMatch: RegExpExecArray | null = attrsPattern.exec(page);
    while (attrMatch !== null) {
      addLink(attrMatch[2], attrMatch.index);
      attrMatch = attrsPattern.exec(page);
    }

    // Some versions place course URLs inside inline scripts rather than href attributes.
    const scriptLinkPattern: RegExp = /(?:https?:\/\/[^"'<>\s]+|\/?[^"'<>\s]*(?:stucoursemiddle|courseid|courseId)[^"'<>\s]*)/gi;
    let scriptMatch: RegExpExecArray | null = scriptLinkPattern.exec(page);
    while (scriptMatch !== null) {
      addLink(scriptMatch[0], scriptMatch.index);
      scriptMatch = scriptLinkPattern.exec(page);
    }
    // 客户端渲染的门户页会把课程数据放在内嵌 JS/JSON 对象里（没有可点击链接）。
    const embedded: CourseRecord[] = this.extractCoursesFromScriptData(page);
    for (const course of embedded) {
      if (seen.indexOf(course.courseKey) < 0) {
        seen.push(course.courseKey);
        result.push(course);
      }
    }
    return result;
  }

  /** 从内嵌 JSON/JS 对象中识别 courseid + clazzid + cpi 组合。 */
  private extractCoursesFromScriptData(page: string): CourseRecord[] {
    const result: CourseRecord[] = [];
    const seen: string[] = [];
    const objectPattern: RegExp = /\{[^{}]{0,1500}?\}/g;
    const field = (chunk: string, aliases: string[]): string => {
      for (const alias of aliases) {
        const match: RegExpMatchArray | null = chunk.match(
          new RegExp(`["']?${alias}["']?\\s*[:=]\\s*(?:"([^"]*)"|'([^']*)'|(\\d+))`, 'i'));
        if (match !== null) {
          const value: string = (match[1] ?? match[2] ?? match[3] ?? '').trim();
          if (value.length > 0) {
            return value;
          }
        }
      }
      return '';
    };
    let objectMatch: RegExpExecArray | null = objectPattern.exec(page);
    while (objectMatch !== null) {
      const chunk: string = objectMatch[0];
      if (/courseid|courseId|course_id/i.test(chunk) && /clazzid|classId|classid/i.test(chunk)) {
        const courseid: string = field(chunk, ['courseid', 'courseId', 'course_id']);
        const clazzid: string = field(chunk, ['clazzid', 'classId', 'classid', 'class_id']);
        const cpi: string = field(chunk, ['cpi', 'courseCpi', 'course_cpi']);
        if (/^\d{1,16}$/.test(courseid) && /^\d{1,16}$/.test(clazzid) && cpi.length > 0) {
          const courseKey: string = `${courseid}:${clazzid}`;
          if (seen.indexOf(courseKey) < 0) {
            seen.push(courseKey);
            const name: string = field(chunk, ['name', 'courseName', 'course_name', 'title']);
            const schoolId: string = field(chunk, ['belongSchoolId', 'schoolId', 'fid']);
            result.push({
              name: name.length > 0 ? this.htmlDecode(name).slice(0, 160) : '未命名课程',
              courseid: courseid,
              clazzid: clazzid,
              cpi: cpi,
              schoolId: schoolId,
              courseKey: courseKey,
              semester: this.detectSemester(chunk)
            });
          }
        }
      }
      objectMatch = objectPattern.exec(page);
    }
    return result;
  }

  /**
   * 返回同一服务在 chaoxing.com / xuexitong.com 两个镜像域下的主机候选，
   * 优先使用与当前门户（登录 Cookie 所在域）一致的域名，避免跨域 Cookie 丢失。
   */
  private mirrorHosts(host: string): string[] {
    const hosts: string[] = [host];
    if (host.endsWith('.chaoxing.com') || host === 'chaoxing.com') {
      hosts.push(host.replace('chaoxing.com', 'xuexitong.com'));
    } else if (host.endsWith('.xuexitong.com') || host === 'xuexitong.com') {
      hosts.push(host.replace('xuexitong.com', 'chaoxing.com'));
    }
    if (this.portalBase.indexOf('xuexitong.com') >= 0) {
      hosts.reverse();
    }
    return hosts;
  }

  /** 跟随短 HTML 中的 JS/meta 跳转脚本（仅限学习通 HTTPS 域名），返回跳转后的页面文本。 */
  private async followScriptRedirect(baseUrl: string, raw: string): Promise<string> {
    if (raw.length > 2000) {
      return '';
    }
    let target: string = '';
    const scriptMatch: RegExpMatchArray | null = raw.match(
      /location(?:\.href)?\s*=\s*['"]([^'"]+)['"]|location\.replace\(\s*['"]([^'"]+)['"]\s*\)/i);
    if (scriptMatch !== null) {
      target = scriptMatch[1] ?? scriptMatch[2] ?? '';
    }
    if (target.length === 0) {
      const metaMatch: RegExpMatchArray | null = raw.match(
        /http-equiv\s*=\s*["']refresh["'][^>]*content\s*=\s*["'][^"']*url=([^"'>\s]+)/i);
      if (metaMatch !== null) {
        target = metaMatch[1];
      }
    }
    const resolved: string = this.resolveRedirect(baseUrl, this.htmlDecode(target));
    if (resolved.length === 0 || resolved === baseUrl) {
      return '';
    }
    try {
      return await this.getText(resolved, baseUrl);
    } catch (error) {
      if (error instanceof Error && this.isSecurityBlockError(error)) {
        throw new Error(error.message);
      }
      return '';
    }
  }

  private looksLikeLoginPage(text: string): boolean {
    const trimmed: string = text.trim();
    if (trimmed.length === 0) {
      return false;
    }
    // 先判 JSON：正常业务数据里可能包含“用户登录”字样（如课程名），不能把 JSON 误判为登录页。
    const head: string = trimmed.charAt(0);
    if (head === '{' || head === '[') {
      return false;
    }
    const plain: string = this.stripHtml(trimmed);
    if (/passport2\.(?:chaoxing|xuexitong)\.com\/(?:m?login|login)|用户登录|请先登录|登录后查看|用户未登录|登录超时|未登录|请登录|重新登录|扫码登录/.test(plain)) {
      return true;
    }
    return /(?:location\.href|location\.replace|location\.assign)\s*[=(]\s*['"][^'"]*(?:passport\d?\.(?:chaoxing|xuexitong)\.com|\/m?login)/i.test(trimmed) ||
      /<meta[^>]+http-equiv\s*=\s*["']refresh["'][^>]*url\s*=\s*[^>]*(?:passport|\/m?login)/i.test(trimmed);
  }

  /** 识别学习通返回 200 + 合法 JSON 的未登录态（如 {"result":0,"status":false,"msg":"请重新登录"}）。 */
  private isJsonLoggedOut(payload: Record<string, Object>): boolean {
    const statusVal: Object | undefined = payload['status'];
    const resultVal: Object | undefined = payload['result'];
    const bad: boolean = statusVal === false || resultVal === 0 || resultVal === '0';
    if (!bad) {
      return false;
    }
    const msg: string = this.valueText(payload, 'msg',
      this.valueText(payload, 'errorMsg', this.valueText(payload, 'message')));
    return msg.indexOf('登录') >= 0 || /login/i.test(msg);
  }

  private emptySyncResult(errors: string[], blocked: boolean, authExpired: boolean): ChaoxingSyncResult {
    return {
      tasks: [],
      courseCount: 0,
      readCourses: 0,
      errors: errors,
      blocked: blocked,
      complete: false,
      busyUntil: this.busyUntil,
      authExpired: authExpired,
      rest: {},
      notices: [],
      scannedCourseKeys: [],
      skippedCourses: 0
    };
  }

  /**
   * 解析学习通截止时间：优先取绝对时间（结束时间/截止时间，忽略纯开始时间），
   * 其次按“剩余X天Y小时Z分”换算为绝对本地 ISO 时间。
   */
  private parseChaoxingDue(raw: string): string {
    if (raw.length === 0) {
      return '';
    }
    let text: string = raw.trim();
    if (!(text.indexOf('开始') >= 0 && text.indexOf('结束') < 0 && text.indexOf('截止') < 0)) {
      const kws: string[] = ['结束时间', '截止时间', '结束', '截止'];
      for (const kw of kws) {
        const at: number = text.indexOf(kw);
        if (at >= 0) {
          text = text.substring(at);
          break;
        }
      }
      const fullMatch: RegExpMatchArray | null = text.match(/(\d{4})-(\d{1,2})-(\d{1,2})[\sT]+(\d{1,2}):(\d{2})/);
      if (fullMatch !== null) {
        return this.beijingLocalIso(fullMatch[1] + '-' + fullMatch[2] + '-' + fullMatch[3], fullMatch[4] + ':' + fullMatch[5]);
      }
      const shortDue: string = this.nearestDeadline(text);
      if (shortDue.length > 0) {
        return shortDue;
      }
    }
    if (raw.indexOf('剩余') >= 0) {
      const dayMatch: RegExpMatchArray | null = raw.match(/(\d+)\s*天/);
      const hourMatch: RegExpMatchArray | null = raw.match(/(\d+)\s*小时/);
      const minMatch: RegExpMatchArray | null = raw.match(/(\d+)\s*分/);
      if (dayMatch !== null || hourMatch !== null || minMatch !== null) {
        const totalMin: number = (dayMatch !== null ? Number(dayMatch[1]) * 1440 : 0) +
          (hourMatch !== null ? Number(hourMatch[1]) * 60 : 0) +
          (minMatch !== null ? Number(minMatch[1]) : 0);
        if (totalMin > 0) {
          return this.toLocalIso(new Date(Date.now() + totalMin * 60 * 1000));
        }
      }
    }
    return '';
  }

  /** 从 HTML 中提取可读文本片段，用于诊断“返回了什么”。 */
  private responseSnippet(raw: string): string {
    const plain: string = this.stripHtml(raw).replace(/\s+/g, ' ').trim();
    if (plain.length === 0) {
      return '响应为空';
    }
    return plain.substring(0, 80);
  }

  private async fetchCourses(): Promise<CourseRecord[]> {
    let courses: CourseRecord[] = [];
    let primaryDiagnostic: string = '课程主接口未返回可识别数据';
    let sawAuthFailure: boolean = false;
    const apiHosts: string[] = this.mirrorHosts('mooc1-api.chaoxing.com');
    const apiPaths: string[] = ['/mycourse/backclazzdata'];
    for (const apiHost of apiHosts) {
      if (courses.length > 0) {
        break;
      }
      for (const path of apiPaths) {
        const baseUrl: string = `https://${apiHost}${path}`;
        try {
          const primaryUrl: string = this.queryUrl(baseUrl, [
            { key: 'view', value: 'json' },
            { key: 'rss', value: '1' }
          ]);
          let outcome: RequestOutcome = await this.requestWithMeta(primaryUrl, http.RequestMethod.GET,
            '', COURSE_REF_URL, 'application/json, text/plain, */*', false, false);
          let raw: string = outcome.bodyText;
          // 200 + 空 body 是超星排队/维护时的常见回法（非登录失效）：等 900ms 重试一次。
          if (raw.trim().length === 0) {
            await ChaoxingService.sleep(900);
            outcome = await this.requestWithMeta(primaryUrl, http.RequestMethod.GET,
              '', COURSE_REF_URL, 'application/json, text/plain, */*', false, false);
            raw = outcome.bodyText;
          }
          const contentType: string = this.responseHeader(outcome.response, 'content-type');
          primaryDiagnostic = `${apiHost} 主接口 HTTP ${outcome.statusCode}，${contentType.length > 0 ? contentType : 'Content-Type 未返回'}，响应 ${raw.length} 字符`;
          if (raw.trim().length === 0) {
            primaryDiagnostic += '，响应为空（平台排队或限流）';
            continue;
          }
          if (/^passport\d*\./.test(this.hostOf(outcome.finalUrl)) || this.looksLikeLoginPage(raw)) {
            sawAuthFailure = true;
            primaryDiagnostic += `，响应疑似登录页面（${this.responseSnippet(raw)}）`;
            continue;
          }
          if (raw.length <= 2000 && !/^\s*[[{]/.test(raw)) {
            const followed: string = await this.followScriptRedirect(primaryUrl, raw);
            if (followed.length > 0) {
              raw = followed;
              primaryDiagnostic += `，跟随页面跳转后响应 ${raw.length} 字符`;
            }
          }
          const trimmed: string = raw.trim();
          if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
            try {
              const payload: Record<string, Object> = JSON.parse(trimmed) as Record<string, Object>;
              if (this.isJsonLoggedOut(payload)) {
                sawAuthFailure = true;
                primaryDiagnostic += '，接口返回未登录状态';
                continue;
              }
              const data: Record<string, Object> = this.objectValue(payload['data']);
              const rawChannels: Object | undefined = payload['channelList'] ?? payload['channels'] ?? data['channelList'] ?? data['channels'];
              const channelCount: number = Array.isArray(rawChannels) ? (rawChannels as Array<Object>).length : 0;
              courses = this.extractCourses(payload);
              primaryDiagnostic += `，课程通道 ${channelCount} 条，识别课程 ${courses.length} 门`;
              if (courses.length === 0) {
                primaryDiagnostic += `，响应片段：${this.responseSnippet(raw)}`;
              }
            } catch (error) {
              const parseMessage: string = error instanceof Error ? error.message : 'JSON 格式无法识别';
              primaryDiagnostic += `，JSON 解析失败：${parseMessage.substring(0, 60)}`;
            }
          } else {
            // 主接口返回 HTML：先尝试内嵌数据/链接解析。
            courses = this.extractCoursesFromHtml(raw);
            primaryDiagnostic += `，非 JSON 响应（${this.responseSnippet(raw)}），从 HTML 识别课程 ${courses.length} 门`;
          }
        } catch (error) {
          const message: string = error instanceof Error ? error.message : String(error);
          if (this.isSecurityBlockError(new Error(message))) {
            throw new Error(message);
          }
          primaryDiagnostic = `主接口请求失败：${message.substring(0, 100)}`;
        }
        if (courses.length > 0) {
          return courses;
        }
      }
    }
    if (courses.length > 0) {
      return courses;
    }

    // Compatibility fallback: request the account-wide student course page without a FID filter.
    // 同样在镜像域上依次尝试，并跟随短页面中的 JS 跳转。
    let legacyStatus: string = '旧版课程接口未返回';
    const legacyHosts: string[] = this.mirrorHosts('mooc2-ans.chaoxing.com');
    for (const legacyHost of legacyHosts) {
      if (courses.length > 0) {
        break;
      }
      const legacyBase: string = `https://${legacyHost}/mooc2-ans/visit/courselistdata`;
      const legacyUrl: string = this.queryUrl(legacyBase, [
        { key: 'courseType', value: '1' },
        { key: 'courseTeacherid', value: '0' },
        { key: 'courseOrderBy', value: '0' }
      ]);
      try {
        const legacyResponse: http.HttpResponse = await this.request(legacyUrl, http.RequestMethod.GET,
          '', this.portalBase, 'text/html,application/xhtml+xml,application/json, text/plain, */*');
        let page: string = this.responseText(legacyResponse);
        legacyStatus = `${legacyHost} 旧版接口 HTTP ${Number(legacyResponse.responseCode)}，${this.responseHeader(legacyResponse, 'content-type') || 'Content-Type 未返回'}，响应 ${page.length} 字符`;
        if (page.length <= 2000 && !page.includes('courseid') && !page.includes('courseId')) {
          const followed: string = await this.followScriptRedirect(legacyUrl, page);
          if (followed.length > 0) {
            page = followed;
            legacyStatus += `，跟随页面跳转后响应 ${page.length} 字符`;
          }
        }
        if (this.looksLikeLoginPage(page)) {
          legacyStatus += `，响应疑似登录页面（${this.responseSnippet(page)}）`;
          continue;
        }
        courses = this.extractCoursesFromHtml(page);
        legacyStatus += `，候选课程链接 ${this.lastCourseCandidates} 条，识别课程 ${courses.length} 门`;
        if (courses.length === 0) {
          legacyStatus += `，页面片段：${this.responseSnippet(page)}`;
        }
      } catch (error) {
        const message: string = error instanceof Error ? error.message : String(error);
        if (this.isSecurityBlockError(new Error(message))) {
          throw new Error(message);
        }
        legacyStatus = `旧版课程接口请求失败：${message.substring(0, 100)}`;
      }
    }

    if (courses.length === 0) {
      if (sawAuthFailure) {
        const alive: boolean | undefined = await this.probeOnline(true);
        if (alive === false) {
          throw new Error('学习通登录态已失效，请重新连接学习通后再同步。');
        }
      }
      throw new Error(`学习通账号没有读取到课程列表。${primaryDiagnostic}；${legacyStatus}。请稍后重试或重新检查登录状态。`);
    }
    return courses;
  }

  /**
   * 进课程中间页并提取同一次加载的 stuenc + workEnc + openc + 最终落地 Referer。
   * stuenc 藏在 302 重定向后的最终 URL 中（每次进课都变），与同页 HTML 的 workEnc 必须配对使用。
   */
  private async fetchCourseMeta(course: CourseRecord): Promise<CourseMeta> {
    const url: string = this.queryUrl(COURSE_PAGE_URL, [
      { key: 'courseid', value: course.courseid },
      { key: 'clazzid', value: course.clazzid },
      { key: 'cpi', value: course.cpi },
      { key: 'ismooc2', value: '1' },
      { key: 'v', value: '2' }
    ]);
    const outcome: RequestOutcome = await this.requestWithMeta(url, http.RequestMethod.GET,
      '', COURSE_REF_URL, 'text/html,application/xhtml+xml,*/*', false, false);
    if (/^passport\d*\./.test(this.hostOf(outcome.finalUrl)) || this.looksLikeLoginPage(outcome.bodyText)) {
      throw new Error(`课程「${course.name}」跳到登录页，登录态可能已失效。`);
    }
    const page: string = outcome.bodyText;
    const stuFromUrl: RegExpMatchArray | null = outcome.finalUrl.match(/[?&]enc=([0-9a-fA-F]{32})/i);
    const stuenc: string = stuFromUrl !== null ? stuFromUrl[1] : this.hiddenValue(page, 'enc');
    let workEnc: string = this.hiddenValue(page, 'workEnc');
    if (workEnc.length === 0) {
      const workMatch: RegExpMatchArray | null = page.match(/id=["']workEnc["'][^>]*value=["']([0-9a-fA-F]{32})["']/i);
      if (workMatch !== null) {
        workEnc = workMatch[1];
      }
    }
    const openc: string = this.hiddenValue(page, 'openc');
    return {
      page: page,
      stuenc: stuenc,
      workEnc: workEnc,
      openc: openc,
      referer: outcome.finalUrl.length > 0 ? outcome.finalUrl : url
    };
  }

  private static async sleep(ms: number): Promise<void> {
    if (ms <= 0) {
      return;
    }
    await new Promise<void>((resolve: () => void) => setTimeout(resolve, ms));
  }

  private normalizeTrustedUrl(rawUrl: string, fallbackOrigin: string): string {
    let url: string = this.htmlDecode(rawUrl).trim();
    if (url.length === 0) {
      return '';
    }
    if (url.startsWith('//')) {
      url = 'https:' + url;
    } else if (url.startsWith('/')) {
      url = fallbackOrigin + url;
    } else if (url.startsWith('http://')) {
      url = 'https://' + url.substring(7);
    }
    if (!url.startsWith('https://')) {
      return '';
    }
    const host: string = this.hostOf(url);
    return this.isTrustedHost(host) ? url : '';
  }

  /** 课程作业列表：使用与课程页同一次加载的 stuenc + workEnc + Referer，兼容 aria-label 与 DOM 双解析。 */
  private async fetchHomework(course: CourseRecord, meta: CourseMeta, maxDetailLookups: number = 0): Promise<TaskItem[]> {
    if (meta.workEnc.length === 0 || meta.stuenc.length === 0) {
      throw new Error(`课程「${course.name}」没给作业入口（stuenc/workEnc 缺失），本门作业未读到。`);
    }
    const queryPairs: QueryPair[] = [
      { key: 'courseId', value: course.courseid },
      { key: 'classId', value: course.clazzid },
      { key: 'cpi', value: course.cpi },
      { key: 'ut', value: 's' },
      { key: 't', value: String(Date.now()) },
      { key: 'stuenc', value: meta.stuenc },
      { key: 'enc', value: meta.workEnc }
    ];
    if (meta.openc.length > 0) {
      queryPairs.push({ key: 'openc', value: meta.openc });
    }
    const url: string = this.queryUrl(WORK_LIST_URL, queryPairs);
    const outcome: RequestOutcome = await this.requestWithMeta(url, http.RequestMethod.GET,
      '', meta.referer, 'text/html,application/xhtml+xml,*/*', false, false);
    const html: string = outcome.bodyText;
    if (/^passport\d*\./.test(this.hostOf(outcome.finalUrl)) || this.looksLikeLoginPage(html)) {
      throw new Error(`课程「${course.name}」作业页跳到登录页。`);
    }
    if (html.includes('没有此页面访问权限') || html.includes('无权限的操作') || html.includes('无效的用户')) {
      throw new Error(`课程「${course.name}」作业页校验失败，请重新连接后再试。`);
    }
    const items: TaskItem[] = [];
    let detailLookups: number = 0;
    const listItems: RegExp = /<li\b[\s\S]*?<\/li>/gi;
    let liMatch: RegExpExecArray | null = listItems.exec(html);
    while (liMatch !== null) {
      const li: string = liMatch[0];
      const hasWorkMarker: boolean = li.includes('goTask(this)') || li.includes('aria-label=') || li.includes('right-content');
      if (hasWorkMarker) {
        const dataMatch: RegExpMatchArray | null = li.match(/\bdata\s*=\s*(["'])(.*?)\1/i);
        const ariaMatch: RegExpMatchArray | null = li.match(/\baria-label\s*=\s*(["'])(.*?)\1/i);
        let title: string = '';
        let status: string = '';
        if (ariaMatch !== null) {
          const lab: string = this.htmlDecode(ariaMatch[2]).trim();
          const cut: number = lab.lastIndexOf(';');
          title = (cut >= 0 ? lab.substring(0, cut) : lab).trim();
          status = cut >= 0 ? lab.substring(cut + 1).trim() : '';
        }
        if (title.length === 0) {
          const titleMatch: RegExpMatchArray | null = li.match(/<p\s+class=["'][^"']*overHidden2[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
          if (titleMatch !== null) {
            title = this.stripHtml(titleMatch[1]);
          }
        }
        if (status.length === 0) {
          const statusMatch: RegExpMatchArray | null = li.match(/<p\s+class=["'][^"']*status[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
          if (statusMatch !== null) {
            status = this.stripHtml(statusMatch[1]);
          }
        }
        if (title.length === 0) {
          liMatch = listItems.exec(html);
          continue;
        }
        const detailUrl: string = dataMatch !== null ? this.normalizeTrustedUrl(dataMatch[2], 'https://mooc1.chaoxing.com') : '';
        let resolvedStatus: string = status;
        let done: boolean = isWorkDone(resolvedStatus);
        let dueAt: string = '';
        const timeElMatch: RegExpMatchArray | null = li.match(/<div\s+class=["'][^"']*time[^"']*["'][^>]*>([\s\S]*?)<\/div>|<p\s+class=["'][^"']*time[^"']*["'][^>]*>([\s\S]*?)<\/p>|<span\s+class=["'][^"']*time[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);
        const timeRaw: string = timeElMatch !== null
          ? this.stripHtml(timeElMatch[1] ?? timeElMatch[2] ?? timeElMatch[3] ?? '')
          : this.stripHtml(li);
        dueAt = this.parseChaoxingDue(timeRaw);
        const needDetail: boolean = detailUrl.length > 0 && detailLookups < MAX_DETAIL_LOOKUPS_PER_COURSE &&
          (dueAt.length === 0 || resolvedStatus.length === 0);
        if (needDetail) {
          detailLookups += 1;
          try {
            const detailHtml: string = await this.getText(detailUrl, url);
            if (dueAt.length === 0) {
              dueAt = this.parseChaoxingDue(this.stripHtml(detailHtml));
            }
            const pageFacts: LinkedTaskFacts = parseLinkedTaskPage(detailHtml, 'homework');
            if (pageFacts.known) {
              resolvedStatus = pageFacts.status.length > 0 ? pageFacts.status : resolvedStatus;
              done = pageFacts.done || isWorkDone(resolvedStatus);
            }
          } catch (error) {
            if (error instanceof Error && this.isSecurityBlockError(error)) {
              throw new Error(error.message);
            }
          }
        }
        const taskUrl: string = detailUrl.length > 0 ? detailUrl : url;
        items.push(this.makeTask(course, 'homework', title, resolvedStatus, dueAt, '', taskUrl,
          done, done ? 100 : 0, `学习通状态：${resolvedStatus}`, detailUrl.length > 0 ? detailUrl : title));
      }
      liMatch = listItems.exec(html);
    }
    if (items.length === 0 && (html.includes('right-content') || html.includes('aria-label=')) &&
      !/暂无作业|没有作业|还没有作业/.test(this.stripHtml(html))) {
      throw new Error(`课程「${course.name}」作业列表有条目但没解析出来，已保留旧记录。`);
    }
    return items;
  }

  /** 课程级考试列表（exam-ans/mooc2/exam/exam-list），与账号级考试列表互补，避免漏掉课程内测验/考试。 */
  private async fetchCourseExams(course: CourseRecord, meta: CourseMeta): Promise<TaskItem[]> {
    if (meta.stuenc.length === 0) {
      throw new Error(`课程「${course.name}」没给考试入口（stuenc 缺失），本门考试未读到。`);
    }
    const url: string = this.queryUrl(EXAM_COURSE_LIST_URL, [
      { key: 'courseid', value: course.courseid },
      { key: 'clazzid', value: course.clazzid },
      { key: 'cpi', value: course.cpi },
      { key: 'ut', value: 's' },
      { key: 't', value: String(Date.now()) },
      { key: 'stuenc', value: meta.stuenc }
    ]);
    const outcome: RequestOutcome = await this.requestWithMeta(url, http.RequestMethod.GET,
      '', meta.referer, 'text/html,application/xhtml+xml,*/*', false, false);
    const html: string = outcome.bodyText;
    if (/^passport\d*\./.test(this.hostOf(outcome.finalUrl)) || this.looksLikeLoginPage(html)) {
      throw new Error(`课程「${course.name}」考试页跳到登录页。`);
    }
    if (html.includes('无权限的操作') || html.includes('无效的用户')) {
      throw new Error(`课程「${course.name}」考试列表被拒。`);
    }
    if (html.includes('这次操作没成功，重试一次')) {
      throw new Error(`课程「${course.name}」考试列表这次没成功，已保留旧记录。`);
    }
    const items: TaskItem[] = [];
    const listItems: RegExp = /<li\b[\s\S]*?<\/li>/gi;
    let liMatch: RegExpExecArray | null = listItems.exec(html);
    while (liMatch !== null) {
      const li: string = liMatch[0];
      if (li.includes('aria-label=') || li.includes('right-content') || li.includes('overHidden2')) {
        const dataMatch: RegExpMatchArray | null = li.match(/\bdata\s*=\s*(["'])(.*?)\1/i);
        const ariaMatch: RegExpMatchArray | null = li.match(/\baria-label\s*=\s*(["'])(.*?)\1/i);
        let title: string = '';
        let status: string = '';
        if (ariaMatch !== null) {
          const lab: string = this.htmlDecode(ariaMatch[2]).trim();
          const cut: number = lab.lastIndexOf(';');
          title = (cut >= 0 ? lab.substring(0, cut) : lab).trim();
          status = cut >= 0 ? lab.substring(cut + 1).trim() : '';
        }
        if (title.length === 0) {
          const titleMatch: RegExpMatchArray | null = li.match(/<p\s+class=["'][^"']*overHidden2[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
          if (titleMatch !== null) {
            title = this.stripHtml(titleMatch[1]);
          }
        }
        if (status.length === 0) {
          const statusMatch: RegExpMatchArray | null = li.match(/<p\s+class=["'][^"']*status[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
          if (statusMatch !== null) {
            status = this.stripHtml(statusMatch[1]);
          }
        }
        if (title.length > 0) {
          const detailUrl: string = dataMatch !== null ? this.normalizeTrustedUrl(dataMatch[2], 'https://mooc1.chaoxing.com') : '';
          const done: boolean = isExamDone(status);
          const timeElMatch: RegExpMatchArray | null = li.match(/<div\s+class=["'][^"']*time[^"']*["'][^>]*>([\s\S]*?)<\/div>|<p\s+class=["'][^"']*time[^"']*["'][^>]*>([\s\S]*?)<\/p>|<span\s+class=["'][^"']*time[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);
          const timeRaw: string = timeElMatch !== null
            ? this.stripHtml(timeElMatch[1] ?? timeElMatch[2] ?? timeElMatch[3] ?? '')
            : this.stripHtml(li);
          const dueAt: string = this.parseChaoxingDue(timeRaw);
          let startAt: string = '';
          const startMatch: RegExpMatchArray | null = timeRaw.match(/开始[时间：:\s]*(\d{4}-\d{1,2}-\d{1,2})[\sT]+(\d{1,2}:\d{2})/);
          if (startMatch !== null) {
            startAt = this.beijingLocalIso(startMatch[1], startMatch[2]);
          }
          const taskUrl: string = detailUrl.length > 0 ? detailUrl : url;
          items.push(this.makeTask(course, 'exam', title, status, dueAt, startAt, taskUrl,
            done, done ? 100 : 0, `课程考试｜状态：${status}${timeRaw.length > 0 ? '｜' + timeRaw.substring(0, 60) : ''}`,
            detailUrl.length > 0 ? detailUrl : title));
        }
      }
      liMatch = listItems.exec(html);
    }
    return items;
  }

  /**
   * 课程课堂活动（签到/讨论/测验/通知等），只读不提交、不代签。
   * result != 1 必须抛错，不能把「没读到」当成「没有活动」。
   */
  private async fetchCourseActivities(course: CourseRecord, discussBudget: number[]): Promise<TaskItem[]> {
    if (course.schoolId.length === 0) {
      throw new Error(`课程「${course.name}」缺少学校编号，活动列表未读到。`);
    }
    const url: string = this.queryUrl(ACTIVE_LIST_URL, [
      { key: 'fid', value: course.schoolId },
      { key: 'courseId', value: course.courseid },
      { key: 'classId', value: course.clazzid },
      { key: 'showNotStartedActive', value: '0' },
      { key: '_', value: String(Date.now()) }
    ]);
    const referer: string = this.queryUrl(COURSE_PAGE_URL, [
      { key: 'courseid', value: course.courseid },
      { key: 'clazzid', value: course.clazzid },
      { key: 'cpi', value: course.cpi }
    ]);
    const outcome: RequestOutcome = await this.requestWithMeta(url, http.RequestMethod.GET,
      '', referer, 'application/json, text/plain, */*', false, true);
    const trimmed: string = outcome.bodyText.trim();
    if (trimmed.length === 0) {
      throw new Error(`课程「${course.name}」活动列表响应为空。`);
    }
    const head: string = trimmed.charAt(0);
    if (head !== '{' && head !== '[') {
      if (this.looksLikeLoginPage(trimmed) || /^passport\d*\./.test(this.hostOf(outcome.finalUrl))) {
        throw new Error(`课程「${course.name}」活动列表跳到登录页。`);
      }
      throw new Error(`课程「${course.name}」活动列表返回了无法识别的内容。`);
    }
    let payload: Record<string, Object>;
    try {
      payload = JSON.parse(trimmed) as Record<string, Object>;
    } catch (error) {
      throw new Error(`课程「${course.name}」活动列表 JSON 无法解析。`);
    }
    if (this.isJsonLoggedOut(payload)) {
      throw new Error(`课程「${course.name}」活动列表返回未登录状态。`);
    }
    const parsed: ChaoxingActiveItem[] = parseActiveList(payload, course.courseid, course.clazzid,
      course.schoolId, course.cpi);
    const items: TaskItem[] = [];
    for (const act of parsed) {
      if (act.kind === 'other' || act.kind === 'work') {
        continue;
      }
      let pageUrl: string = act.url;
      if (act.kind === 'topic' && act.activeType === '5' && pageUrl.length === 0 &&
        discussBudget[0] < CX_DISCUSS_LOOKUP_LIMIT) {
        discussBudget[0] += 1;
        pageUrl = await this.fetchDiscussUrl(course, act.aid);
      }
      const sourceKind: string = sourceKindOfActive(act.kind);
      const dueAt: string = isoFromUnixSec(act.endAt);
      const startAt: string = isoFromUnixSec(act.startAt);
      let done: boolean = act.state === 'done' || act.state === 'ended';
      if (act.kind === 'sign') {
        done = act.signed === 1;
      }
      if (act.kind === 'topic' && act.state !== 'ended') {
        done = false;
      }
      const statusText: string = act.status.length > 0 ? act.status
        : (act.state === 'live' ? '进行中' : (act.state === 'ended' ? '已结束' : '未开始'));
      const note: string = act.kind === 'sign'
        ? `学习通${act.kindName}（只读，不代签）｜${statusText}`
        : `学习通${act.kindName}｜${statusText}`;
      items.push(this.makeTask(course, sourceKind, this.htmlDecode(act.title), statusText, dueAt, startAt,
        pageUrl, done, done ? 100 : 0, note, 'active-' + (act.aid.length > 0 ? act.aid : act.title)));
    }
    return items;
  }

  private async fetchDiscussUrl(course: CourseRecord, aid: string): Promise<string> {
    if (aid.length === 0) {
      return '';
    }
    try {
      const url: string = this.queryUrl(DISCUSS_INFO_URL, [{ key: 'activeId', value: aid }]);
      const outcome: RequestOutcome = await this.requestWithMeta(url, http.RequestMethod.GET,
        '', 'https://mooc1.chaoxing.com/', 'application/json, text/plain, */*', false, true);
      const trimmed: string = outcome.bodyText.trim();
      if (trimmed.charAt(0) !== '{') {
        return '';
      }
      const payload: Record<string, Object> = JSON.parse(trimmed) as Record<string, Object>;
      return discussUrlFromPayload(payload, course.courseid, aid);
    } catch (error) {
      if (error instanceof Error && this.isSecurityBlockError(error)) {
        throw error;
      }
      return '';
    }
  }

  /** 学习通收件箱：只翻两页、最多 20 条。失败不抛给整轮同步，由调用方保留旧列表。 */
  async fetchNotices(): Promise<ChaoxingNoticeItem[]> {
    const collected: ChaoxingNoticeItem[] = [];
    const seen: string[] = [];
    let lastValue: string = '';
    for (let page = 0; page < 2; page += 1) {
      const form: string = 'type=0&notice_type=0&lastValue=' + encodeURIComponent(lastValue) +
        '&sort=0&folderUUID=&kw=&startTime=&endTime=&gKw=&gName=&year=&tag=&fidsCode=&filterSenderPuids=&filterTags=';
      const outcome: RequestOutcome = await this.requestWithMeta(NOTICE_LIST_URL, http.RequestMethod.POST,
        form, NOTICE_REF_URL, 'application/json, text/plain, */*', false, true);
      if (/^passport\d*\./.test(this.hostOf(outcome.finalUrl)) || this.looksLikeLoginPage(outcome.bodyText)) {
        throw new Error('学习通收件箱跳到登录页。');
      }
      const trimmed: string = outcome.bodyText.trim();
      if (trimmed.charAt(0) !== '{' && trimmed.charAt(0) !== '[') {
        throw new Error('学习通收件箱返回了无法识别的内容。');
      }
      const payload: Record<string, Object> = JSON.parse(trimmed) as Record<string, Object>;
      if (this.isJsonLoggedOut(payload)) {
        throw new Error('学习通收件箱返回未登录状态。');
      }
      const pageItems: ChaoxingNoticeItem[] = parseNoticePage(payload);
      for (const item of pageItems) {
        const key: string = item.id.length > 0 ? item.id : (item.title + '|' + String(item.at));
        if (seen.indexOf(key) >= 0) {
          continue;
        }
        seen.push(key);
        collected.push(item);
        if (collected.length >= CX_NOTICE_PAGE_LIMIT) {
          return collected;
        }
      }
      lastValue = noticeLastGetId(payload);
      if (noticeIsLastPage(payload) || lastValue.length === 0 || pageItems.length === 0) {
        break;
      }
    }
    return collected;
  }

  private noticeTimeIso(text: string): string {
    const full: RegExpMatchArray | null = text.match(/(\d{4})-(\d{1,2})-(\d{1,2})[\sT]+(\d{1,2}):(\d{2})/);
    if (full !== null) {
      return this.beijingLocalIso(full[1] + '-' + full[2] + '-' + full[3], full[4] + ':' + full[5]);
    }
    return this.nearestDeadline(text);
  }

  private harvestNoticeTasks(notices: ChaoxingNoticeItem[], existing: TaskItem[]): TaskItem[] {
    const harvested: TaskItem[] = [];
    const seenUrls: string[] = [];
    const seenRefs: string[] = [];
    for (const task of existing) {
      if (task.sourceUrl.length > 0) {
        seenUrls.push(task.sourceUrl);
        const ref: string = taskRefIdOfUrl(task.sourceUrl);
        if (ref.length > 0) {
          seenRefs.push(ref);
        }
      }
      if (task.webUrl.length > 0) {
        seenUrls.push(task.webUrl);
        const ref: string = taskRefIdOfUrl(task.webUrl);
        if (ref.length > 0 && seenRefs.indexOf(ref) < 0) {
          seenRefs.push(ref);
        }
      }
    }
    for (const notice of notices) {
      if (notice.url.length === 0) {
        continue;
      }
      const kind: string = mailKindOfUrl(notice.url);
      const ref: string = taskRefIdOfUrl(notice.url);
      if (kind.length === 0 || seenUrls.indexOf(notice.url) >= 0 || (ref.length > 0 && seenRefs.indexOf(ref) >= 0)) {
        continue;
      }
      seenUrls.push(notice.url);
      if (ref.length > 0) {
        seenRefs.push(ref);
      }
      const facts: NoticeFacts = parseNoticeFacts(notice.title, notice.content);
      const courseId: string = this.queryValue(notice.url, ['courseId', 'courseid']);
      const classId: string = this.queryValue(notice.url, ['classId', 'clazzid', 'clazzId']);
      const now: string = new Date().toISOString();
      const id: string = this.stableId(kind, 'mail', notice.url);
      const startRaw: string = facts.examStartText.length > 0 ? facts.examStartText : facts.startText;
      const endRaw: string = facts.examEndText.length > 0 ? facts.examEndText : facts.endText;
      const hint: string = facts.hintStatus.length > 0 ? facts.hintStatus : '待核对';
      const done: boolean = kind === 'exam' ? isExamDone(hint) : isWorkDone(hint);
      harvested.push({
        id: id,
        title: facts.workName.length > 0 ? facts.workName : notice.title,
        course: facts.course.length > 0 ? facts.course : '消息',
        type: taskTypeOfKind(kind),
        semester: '',
        courseKey: courseId.length > 0 && classId.length > 0 ? `${courseId}:${classId}` : '',
        dueAt: endRaw.length > 0 ? this.noticeTimeIso(endRaw) : '',
        startAt: startRaw.length > 0 ? this.noticeTimeIso(startRaw) : '',
        publishedAt: isoFromUnixSec(notice.at),
        progress: done ? 100 : 0,
        done: done,
        note: notice.content.length > 0 ? notice.content : '来自学习通收件箱',
        source: 'chaoxing',
        sourceKind: kind,
        sourceId: id,
        sourceStatus: hint,
        sourceUrl: notice.url,
        webUrl: notice.url,
        appLink: '',
        manualOverride: false,
        createdAt: now,
        updatedAt: now
      });
      if (harvested.length >= 40) {
        break;
      }
    }
    return harvested;
  }

  private async enrichLinkedTasks(tasks: TaskItem[], deadlineMs: number): Promise<void> {
    let lookups: number = 0;
    for (let index = 0; index < tasks.length; index += 1) {
      if (deadlineMs > 0 && Date.now() >= deadlineMs) {
        break;
      }
      const task: TaskItem = tasks[index];
      const url: string = task.webUrl.length > 0 ? task.webUrl : task.sourceUrl;
      if (url.length === 0 || (task.sourceKind !== 'homework' && task.sourceKind !== 'exam' && task.sourceKind !== 'quiz')) {
        continue;
      }
      const fromMail: boolean = task.courseKey.length === 0 || task.sourceStatus === '待核对' ||
        task.note.indexOf('课程名称') >= 0 || task.note.indexOf('试卷名称') >= 0;
      if (!fromMail && task.done) {
        continue;
      }
      if (!fromMail && task.sourceStatus.length > 0 && task.sourceStatus !== '待核对') {
        continue;
      }
      if (lookups >= 4) {
        break;
      }
      lookups += 1;
      try {
        const html: string = await this.getText(url, 'https://notice.chaoxing.com/');
        const facts: LinkedTaskFacts = parseLinkedTaskPage(html, task.sourceKind);
        if (facts.known) {
          task.sourceStatus = facts.status;
          task.done = facts.done;
          task.progress = facts.done ? 100 : 0;
          if (facts.score.length > 0 && task.note.indexOf(facts.score) < 0) {
            task.note = `成绩：${facts.score}\n${task.note}`;
          }
          task.updatedAt = new Date().toISOString();
        }
      } catch (error) {
        if (error instanceof Error && this.isSecurityBlockError(error)) {
          throw new Error(error.message);
        }
      }
      await ChaoxingService.sleep(420);
    }
  }

  private dropCoveredMailTasks(tasks: TaskItem[]): TaskItem[] {
    const kept: TaskItem[] = [];
    for (const task of tasks) {
      const mailLike: boolean = task.note.indexOf('课程名称') >= 0 || task.note.indexOf('试卷名称') >= 0 ||
        task.sourceStatus === '待核对' || task.course === '消息';
      if (!mailLike) {
        kept.push(task);
        continue;
      }
      let covered: boolean = false;
      const ref: string = taskRefIdOfUrl(task.webUrl.length > 0 ? task.webUrl : task.sourceUrl);
      for (const other of tasks) {
        if (other.id === task.id) {
          continue;
        }
        const otherMail: boolean = other.note.indexOf('课程名称') >= 0 || other.note.indexOf('试卷名称') >= 0 ||
          other.course === '消息';
        if (otherMail) {
          continue;
        }
        const otherRef: string = taskRefIdOfUrl(other.webUrl.length > 0 ? other.webUrl : other.sourceUrl);
        if (ref.length > 0 && otherRef.length > 0 && ref === otherRef) {
          covered = true;
          break;
        }
        if (task.courseKey.length > 0 && other.courseKey === task.courseKey &&
          other.sourceKind === task.sourceKind &&
          (other.title.indexOf(task.title) >= 0 || task.title.indexOf(other.title) >= 0)) {
          covered = true;
          break;
        }
      }
      if (!covered) {
        kept.push(task);
      }
    }
    return kept;
  }

  private async fetchChapter(course: CourseRecord, page: string): Promise<TaskItem | undefined> {
    const pageEnc: string = this.hiddenValue(page, 'enc');
    const openc: string = this.hiddenValue(page, 'openc');
    const url: string = this.queryUrl(CHAPTER_URL, [
      { key: 'courseid', value: course.courseid },
      { key: 'clazzid', value: course.clazzid },
      { key: 'cpi', value: course.cpi },
      { key: 'enc', value: pageEnc },
      { key: 'openc', value: openc },
      { key: 'fromMiddle', value: '1' },
      { key: 'ut', value: 's' },
      { key: 't', value: String(Date.now()) }
    ]);
    const html: string = await this.getText(url, COURSE_PAGE_URL);
    if (html.includes('没有此页面访问权限')) {
      throw new Error(`课程「${course.name}」章节页面无读取权限，无法确认进度。`);
    }
    const match: RegExpMatchArray | null = html.match(/已完成任务点:\s*<span[^>]*>\s*(\d+)\s*<\/span>\s*\/\s*(\d+)/i);
    if (match === null) {
      const pageText: string = this.stripHtml(html);
      if (/暂无章节任务点|暂无任务点|没有任务点|未开放章节|暂无章节/.test(pageText)) {
        return undefined;
      }
      throw new Error(`课程「${course.name}」章节进度格式无法识别，已保留旧记录。`);
    }
    const completed: number = Number(match[1]);
    const total: number = Number(match[2]);
    const progress: number = total > 0 ? Math.round(completed / total * 100) : 100;
    // 保留章节页地址：点击“章节任务点”卡片可在应用内直达该课程的任务点页面。
    return this.makeTask(course, 'chapter', `章节任务点（${completed}/${total}）`,
      `已完成 ${completed}/${total} 个任务点`, '', '', url, progress >= 100, progress,
      '学习通章节任务进度汇总；此项是课程总进度，不是单个作业。', 'course-overview');
  }

  /**
   * 学习通页面上的日期时间均为北京时间（UTC+8）。先换算成绝对时刻
   * （Date.UTC(y, m, d, h-8, min)），再按设备本地时区输出带偏移的 ISO 串，
   * 保证任何时区的设备上时间语义都正确。
   */
  private beijingLocalIso(dateText: string, timeText: string): string {
    const match: RegExpMatchArray | null = `${dateText} ${timeText}`.match(
      /(\d{4})-(\d{1,2})-(\d{1,2})[T\s]+(\d{1,2}):(\d{2})/);
    if (match === null) {
      return '';
    }
    const utcMs: number = Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3]),
      Number(match[4]) - 8, Number(match[5]), 0, 0);
    if (!Number.isFinite(utcMs)) {
      return '';
    }
    return this.toLocalIso(new Date(utcMs));
  }

  /** 输出带本地时区偏移的 ISO 串（如 2026-12-19T14:00:00+08:00），Date.parse 可无损还原。 */
  private toLocalIso(date: Date): string {
    const pad = (value: number): string => value < 10 ? `0${value}` : `${value}`;
    const offsetMinutes: number = -date.getTimezoneOffset();
    const sign: string = offsetMinutes >= 0 ? '+' : '-';
    const absOffset: number = Math.abs(offsetMinutes);
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}` +
      `T${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}` +
      `${sign}${pad(Math.floor(absOffset / 60))}:${pad(absOffset % 60)}`;
  }

  private async fetchExams(): Promise<TaskItem[]> {
    // 与课程接口一致：在 chaoxing.com / xuexitong.com 镜像域上依次尝试，
    // 避免单域名故障或跨域 Cookie 丢失导致考试列表整体读取失败。
    const examHosts: string[] = this.mirrorHosts('mooc1-api.chaoxing.com');
    let page: string = '';
    let examDiagnostic: string = '';
    let examListUrl: string = '';
    for (const examHost of examHosts) {
      const examUrl: string = `https://${examHost}/exam-ans/exam/test/examcode/examlist`;
      try {
        const candidate: string = await this.getText(examUrl, this.portalBase);
        if (this.looksLikeLoginPage(candidate)) {
          examDiagnostic += `${examHost} 返回登录页壳；`;
          continue;
        }
        page = candidate;
        examListUrl = examUrl;
        break;
      } catch (error) {
        if (error instanceof Error && this.isSecurityBlockError(error)) {
          throw new Error(error.message);
        }
        examDiagnostic += `${examHost} 请求失败；`;
      }
    }
    if (page.length === 0) {
      throw new Error(`考试列表读取失败。${examDiagnostic}`);
    }
    const tasks: TaskItem[] = [];
    const rowPattern: RegExp = /<tr[^>]*class=["'][^"']*dataTr[^"']*["'][^>]*>([\s\S]*?)<\/tr>/gi;
    let rowMatch: RegExpExecArray | null = rowPattern.exec(page);
    let rowCount: number = 0;
    while (rowMatch !== null) {
      rowCount += 1;
      // 行内链接提取：考试列表行可能把详情地址写在 href、location.href、window.open(...)
      // 或 onclick 的字符串参数里，逐一尝试；全部失败时退回“本次拉取考试列表的页面地址”，
      // 保证考试任务仍可一键打开学习通考试列表页，而不是空链接。
      const rowHtml: string = rowMatch[0];
      const linkPatterns: RegExp[] = [
        /(?:href\s*=\s*|location\.href\s*=\s*["']?)["']?(\/[^"'\s>]+|https?:\/\/[^"'\s>]+)["']?/i,
        /(?:window\.open|location\.assign|location\.replace)\s*\(\s*["']([^"']+)["']/i,
        /["'](\/exam-ans\/[^"'\s]+)["']/i,
        /["'](https?:\/\/[^"'\s]*exam-ans[^"'\s]*)["']/i
      ];
      let examUrl: string = '';
      for (const pattern of linkPatterns) {
        const linkMatch: RegExpMatchArray | null = rowHtml.match(pattern);
        if (linkMatch !== null && linkMatch[1] !== undefined) {
          const candidateLink: string = this.htmlDecode(linkMatch[1]).replace(/&/gi, '&').trim();
          if (candidateLink.length > 0) {
            examUrl = candidateLink;
            break;
          }
        }
      }
      if (examUrl.startsWith('/')) {
        examUrl = 'https://mooc1-api.chaoxing.com' + examUrl;
      }
      if (examUrl.length > 0 && !/^https?:\/\//i.test(examUrl)) {
        examUrl = '';
      }
      const examHost: string = this.hostOf(examUrl);
      if (examUrl.length > 0 && !(examHost === 'chaoxing.com' || examHost.endsWith('.chaoxing.com') ||
        examHost === 'xuexitong.com' || examHost.endsWith('.xuexitong.com'))) {
        examUrl = '';
      }
      if (examUrl.length === 0) {
        examUrl = examListUrl;
      }
      const cellPattern: RegExp = /<td[^>]*>([\s\S]*?)<\/td>/gi;
      const cells: string[] = [];
      let cellMatch: RegExpExecArray | null = cellPattern.exec(rowMatch[1]);
      while (cellMatch !== null) {
        cells.push(this.stripHtml(cellMatch[1]));
        cellMatch = cellPattern.exec(rowMatch[1]);
      }
      if (cells.length >= 8 && cells[1].length > 0) {
        const name: string = cells[1];
        const period: string = cells[2];
        const examState: string = cells[4];
        const answerState: string = cells[5];
        const status: string = answerState || examState || '考试状态待确认';
        const done: boolean = isExamDone(status);
        const dateMatch: RegExpMatchArray | null = period.match(/(\d{4}-\d{2}-\d{2})\s+(\d{1,2}:\d{2})(?:\s*至\s*(\d{4}-\d{2}-\d{2})\s+(\d{1,2}:\d{2}))?/);
        let startAt: string = '';
        let dueAt: string = '';
        if (dateMatch !== null) {
          // 学习通考试时间为北京时间：按本地时区构造，避免无时区 ISO 串被按 UTC 解析偏早 8 小时。
          const startIso: string = this.beijingLocalIso(dateMatch[1], dateMatch[2]);
          if (startIso.length > 0) {
            startAt = startIso;
            const startMs: number = Date.parse(startIso);
            let endMs: number = startMs;
            if (dateMatch[3] !== undefined && dateMatch[4] !== undefined) {
              const endIso: string = this.beijingLocalIso(dateMatch[3], dateMatch[4]);
              if (endIso.length > 0) {
                endMs = Date.parse(endIso);
              }
            } else {
              const duration: RegExpMatchArray | null = cells[3].match(/(\d+)\s*分钟/);
              if (duration !== null) {
                endMs = startMs + Number(duration[1]) * 60000;
              }
            }
            if (Number.isFinite(endMs)) {
              dueAt = this.toLocalIso(new Date(endMs));
            }
          }
        } else {
          // A date-only exam is still a valid all-day calendar event.
          const dateOnly: RegExpMatchArray | null = period.match(/(\d{4}-\d{2}-\d{2})/);
          if (dateOnly !== null) {
            startAt = dateOnly[1];
          }
        }
        const key: string = `${name}|${period}`;
        const course: CourseRecord = {
          name: '学习通考试', courseid: '', clazzid: '', cpi: '', schoolId: '',
          courseKey: 'exam', semester: this.detectSemester(period)
        };
        tasks.push(this.makeTask(course, 'exam', name, status,
          dueAt, startAt, examUrl, done, done ? 100 : 0, `考试时间：${period}；状态：${status}`, key));
      }
      rowMatch = rowPattern.exec(page);
    }
    if (rowCount === 0 && !/暂无考试|没有考试|暂时没有考试|当前没有考试|暂无考试安排/.test(this.stripHtml(page))) {
      throw new Error('考试列表格式无法确认，已保留旧考试记录。');
    }
    if (rowCount > 0 && tasks.length === 0) {
      throw new Error('考试列表存在记录但字段结构无法识别，已保留旧考试记录。');
    }
    return tasks;
  }

  /**
   * 账号级同步：先取课程列表，再逐门课读取（课程页只取一次，作业与章节共用），最后读考试。
   * 重构要点：
   * 1) 每门课最多 3 个页面请求（课程页 / 作业列表 / 章节列表），比原先少一半；
   * 2) 课程之间保持固定间隔；被 9010 拦截时不重试、立即停止后续请求（避免加重限流）；
   * 3) 被拦截时不再整体抛错丢数据，而是把已经读到的任务以 blocked=true 返回，
   *    由界面保留旧数据并提示“去完成安全验证”，不再出现“一条都没读到”的空手而归。
   */
  async syncTasks(maxDurationMs: number = 0, prevRest?: Record<string, ChaoxingRestRecord>,
    forceDeep: boolean = true, onProgress?: (msg: string) => void): Promise<ChaoxingSyncResult> {
    const notify = (msg: string): void => {
      if (onProgress !== undefined) {
        onProgress(msg);
      }
    };
    if (!this.connected) {
      throw new Error('请先连接学习通账号。');
    }
    if (this.operationBusy) {
      throw new Error('学习通正在处理其他请求，请稍后重试。');
    }
    const restMap: Record<string, ChaoxingRestRecord> = cloneRestMap(prevRest);
    // HTTP 202 冷静期保护：期间不发任何请求，避免反复撞墙延长平台风控窗口。
    if (this.isBusyCoolingDown()) {
      const remainMin: number = Math.max(1, Math.ceil((this.busyUntil - Date.now()) / 60000));
      const cooling: ChaoxingSyncResult = this.emptySyncResult(
        [`学习通处于限流冷静期，请约 ${remainMin} 分钟后再试（已保留本地原有任务）。`], true, false);
      cooling.rest = restMap;
      return cooling;
    }
    this.operationBusy = true;
    const syncStartedAt: number = Date.now();
    const nowSec: number = Math.floor(Date.now() / 1000);
    let durationLimited: boolean = false;
    let blocked: boolean = false;
    let authExpired: boolean = false;
    let blockedMessage: string = '';
    const allTasks: TaskItem[] = [];
    const seenTaskIds: string[] = [];
    const seenExamTitles: string[] = [];
    const scannedCourseKeys: string[] = [];
    const errors: string[] = [];
    let courses: CourseRecord[] = [];
    let notices: ChaoxingNoticeItem[] = [];
    let readCourses: number = 0;
    let skippedCourses: number = 0;
    let consecutiveAuthFails: number = 0;
    const discussBudget: number[] = [0];

    const appendTask = (task: TaskItem): void => {
      if (seenTaskIds.indexOf(task.id) >= 0) {
        return;
      }
      seenTaskIds.push(task.id);
      if (task.sourceKind === 'exam') {
        seenExamTitles.push(task.title.trim().toLowerCase());
      }
      allTasks.push(task);
    };

    try {
      notify('正在读取课程列表…');
      try {
        courses = await this.fetchCourses();
      } catch (error) {
        if (error instanceof Error && this.isSecurityBlockError(error)) {
          blocked = true;
          blockedMessage = error.message;
          errors.unshift(`${blockedMessage}（本轮尚未读到任务，已停止后续请求）`);
          const blockedResult: ChaoxingSyncResult = this.emptySyncResult(errors, true, false);
          blockedResult.rest = restMap;
          return blockedResult;
        }
        if (error instanceof Error && this.isAuthError(error)) {
          const authResult: ChaoxingSyncResult = this.emptySyncResult([error.message], false, true);
          authResult.rest = restMap;
          return authResult;
        }
        throw error instanceof Error ? error : new Error(String(error));
      }
      if (courses.length === 0) {
        throw new Error('学习通账号已登录，但当前账号没有读取到课程。');
      }

      // Option B: Aggregate-first order (account exams + inbox notices BEFORE per-course scanning)
      if (!blocked && !authExpired && (maxDurationMs <= 0 || Date.now() - syncStartedAt < maxDurationMs)) {
        notify('正在汇总考试列表…');
        try {
          const exams: TaskItem[] = await this.fetchExams();
          for (const exam of exams) {
            const normTitle: string = exam.title.trim().toLowerCase();
            if (seenExamTitles.indexOf(normTitle) < 0) {
              appendTask(exam);
            }
          }
        } catch (error) {
          const message: string = error instanceof Error ? error.message : '考试列表读取失败';
          if (error instanceof Error && this.isSecurityBlockError(error)) {
            blocked = true;
            blockedMessage = message;
          } else {
            errors.push(`考试列表：${message.substring(0, 90)}`);
          }
        }
      }

      if (!blocked && !authExpired) {
        notify('正在读取收件箱通知…');
        try {
          notices = await this.fetchNotices();
        } catch (error) {
          if (error instanceof Error && this.isSecurityBlockError(error)) {
            blocked = true;
            blockedMessage = error.message;
          } else {
            const message: string = error instanceof Error ? error.message : '收件箱读取失败';
            errors.push(`收件箱：${message.substring(0, 90)}`);
          }
        }
      }

      for (let index = 0; index < courses.length; index += 1) {
        if (blocked) {
          break;
        }
        if (maxDurationMs > 0 && Date.now() - syncStartedAt >= maxDurationMs) {
          durationLimited = true;
          errors.push('后台执行时间预算已用完，剩余课程将在后续同步继续读取。');
          break;
        }
        const course: CourseRecord = courses[index];
        const prev: ChaoxingRestRecord = restMap[course.courseKey] !== undefined
          ? restMap[course.courseKey] : emptyRestRecord();
        const mailOk: boolean = mailAlive(notices, course.courseid, course.name, nowSec);
        const tier: string = courseScanTier(prev, forceDeep, mailOk);
        if (tier === 'act' && shouldPauseEndedCourse(prev, forceDeep, nowSec)) {
          skippedCourses += 1;
          continue;
        }
        notify(`正在同步 (${index + 1}/${courses.length}) ${course.name}`);

        if (tier === 'act') {
          let activityOk: boolean = true;
          let activityCount: number = 0;
          const times: number[] = [];
          try {
            const activities: TaskItem[] = await this.fetchCourseActivities(course, discussBudget);
            activityCount = activities.length;
            for (const act of activities) {
              appendTask(act);
              pushDueSec(times, act.dueAt, act.startAt);
            }
          } catch (error) {
            const message: string = error instanceof Error ? error.message : '活动读取失败';
            if (error instanceof Error && this.isSecurityBlockError(error)) {
              blocked = true;
              blockedMessage = message;
              break;
            }
            if (error instanceof Error && this.isAuthError(error)) {
              consecutiveAuthFails += 1;
              errors.push(`${course.name} 活动：${message.substring(0, 90)}`);
              if (consecutiveAuthFails >= CX_AUTH_STREAK_LIMIT) {
                const alive: boolean | undefined = await this.probeOnline(true);
                if (alive === false) {
                  authExpired = true;
                  errors.unshift('经在线核验，学习通登录态已失效，请重新连接。');
                  break;
                }
                consecutiveAuthFails = 0;
              }
              continue;
            }
            activityOk = false;
            errors.push(`${course.name} 活动：${message.substring(0, 90)}`);
          }
          const newest: number = newestContentSec(times);
          const nextRest: ChaoxingRestRecord = restNext(prev, activityOk, activityOk && activityCount === 0, nowSec, newest);
          nextRest.act = true;
          nextRest.cold = prev.cold;
          restMap[course.courseKey] = nextRest;
          if (index < courses.length - 1) {
            const baseGap: number = maxDurationMs > 0 ? 450 : CX_COURSE_GAP_MS;
            const jitter: number = Math.floor(Math.random() * (maxDurationMs > 0 ? 200 : CX_COURSE_JITTER_MS));
            await ChaoxingService.sleep(baseGap + jitter);
          }
          continue;
        }

        let meta: CourseMeta;
        try {
          meta = await this.fetchCourseMeta(course);
          consecutiveAuthFails = 0;
        } catch (error) {
          const message: string = error instanceof Error ? error.message : '课程页读取失败';
          if (error instanceof Error && this.isSecurityBlockError(error)) {
            blocked = true;
            blockedMessage = message;
            break;
          }
          if (error instanceof Error && this.isAuthError(error)) {
            consecutiveAuthFails += 1;
            errors.push(`${course.name} 课程页：${message.substring(0, 90)}`);
            if (consecutiveAuthFails >= CX_AUTH_STREAK_LIMIT) {
              const alive: boolean | undefined = await this.probeOnline(true);
              if (alive === false) {
                authExpired = true;
                errors.unshift('经在线核验，学习通登录态已失效，请重新连接。');
                break;
              }
              consecutiveAuthFails = 0;
            }
            continue;
          }
          errors.push(`${course.name} 课程页：${message.substring(0, 90)}`);
          continue;
        }

        let homeworkOk: boolean = true;
        let chapterOk: boolean = true;
        let examOk: boolean = true;
        let activityOk: boolean = true;
        const contentTimes: number[] = [];
        let homeworkCount: number = 0;
        let examCount: number = 0;
        let activityCount: number = 0;
        try {
          const homework: TaskItem[] = await this.fetchHomework(course, meta, forceDeep ? MAX_DETAIL_LOOKUPS_PER_COURSE : 0);
          homeworkCount = homework.length;
          for (const task of homework) {
            appendTask(task);
            pushDueSec(contentTimes, task.dueAt, task.startAt);
          }
        } catch (error) {
          const message: string = error instanceof Error ? error.message : '作业读取失败';
          if (error instanceof Error && this.isSecurityBlockError(error)) {
            blocked = true;
            blockedMessage = message;
            break;
          }
          homeworkOk = false;
          errors.push(`${course.name} 作业：${message.substring(0, 90)}`);
        }

        if (!blocked && (maxDurationMs <= 0 || Date.now() - syncStartedAt < maxDurationMs)) {
          try {
            const courseExams: TaskItem[] = await this.fetchCourseExams(course, meta);
            examCount = courseExams.length;
            for (const exam of courseExams) {
              appendTask(exam);
              pushDueSec(contentTimes, exam.dueAt, exam.startAt);
            }
          } catch (error) {
            const message: string = error instanceof Error ? error.message : '课程考试读取失败';
            if (error instanceof Error && this.isSecurityBlockError(error)) {
              blocked = true;
              blockedMessage = message;
              break;
            }
            examOk = false;
            errors.push(`${course.name} 考试：${message.substring(0, 80)}`);
          }
        }

        if (!blocked && (maxDurationMs <= 0 || Date.now() - syncStartedAt < maxDurationMs)) {
          try {
            const activities: TaskItem[] = await this.fetchCourseActivities(course, discussBudget);
            activityCount = activities.length;
            for (const act of activities) {
              appendTask(act);
              pushDueSec(contentTimes, act.dueAt, act.startAt);
            }
          } catch (error) {
            const message: string = error instanceof Error ? error.message : '活动读取失败';
            if (error instanceof Error && this.isSecurityBlockError(error)) {
              blocked = true;
              blockedMessage = message;
              break;
            }
            activityOk = false;
            errors.push(`${course.name} 活动：${message.substring(0, 80)}`);
          }
        }

        if (maxDurationMs > 0 && Date.now() - syncStartedAt >= maxDurationMs) {
          durationLimited = true;
          errors.push('后台执行时间预算已用完，章节与剩余课程将在后续同步继续读取。');
          break;
        }
        try {
          const chapter: TaskItem | undefined = await this.fetchChapter(course, meta.page);
          if (chapter !== undefined) {
            appendTask(chapter);
          }
        } catch (error) {
          const message: string = error instanceof Error ? error.message : '章节进度读取失败';
          if (error instanceof Error && this.isSecurityBlockError(error)) {
            blocked = true;
            blockedMessage = message;
            break;
          }
          chapterOk = false;
          errors.push(`${course.name} 章节：${message.substring(0, 70)}`);
        }

        const okAll: boolean = homeworkOk && chapterOk && examOk && activityOk;
        if (okAll) {
          readCourses += 1;
          scannedCourseKeys.push(course.courseKey);
        }
        const isEmpty: boolean = okAll && homeworkCount === 0 && examCount === 0 && activityCount === 0;
        restMap[course.courseKey] = restNext(prev, okAll, isEmpty, nowSec, newestContentSec(contentTimes));
        if (index < courses.length - 1) {
          const baseGap: number = maxDurationMs > 0 ? 450 : CX_COURSE_GAP_MS;
          const jitter: number = Math.floor(Math.random() * (maxDurationMs > 0 ? 200 : CX_COURSE_JITTER_MS));
          await ChaoxingService.sleep(baseGap + jitter);
        }
      }

      const harvested: TaskItem[] = this.harvestNoticeTasks(notices, allTasks);
      for (const item of harvested) {
        appendTask(item);
      }
      if (!blocked && !authExpired && forceDeep) {
        notify('正在核对任务状态与成绩…');
        const enrichDeadline: number = maxDurationMs > 0 ? syncStartedAt + maxDurationMs : 0;
        try {
          await this.enrichLinkedTasks(allTasks, enrichDeadline);
        } catch (error) {
          const message: string = error instanceof Error ? error.message : '作业状态核对失败';
          if (error instanceof Error && this.isSecurityBlockError(error)) {
            blocked = true;
            blockedMessage = message;
            errors.unshift(`${blockedMessage}（已保留已读取的任务）`);
          } else {
            errors.push(`状态核对：${message.substring(0, 90)}`);
          }
        }
      }
      const deduped: TaskItem[] = this.dropCoveredMailTasks(allTasks);
      allTasks.splice(0, allTasks.length);
      for (const item of deduped) {
        allTasks.push(item);
      }

      if (blocked) {
        const partial: string = readCourses > 0 ? `已读取 ${readCourses}/${courses.length} 门课程、${allTasks.length} 项任务` : '本轮尚未读到任务';
        errors.unshift(`${blockedMessage}（${partial}，已停止后续请求）`);
      } else if (!authExpired && !durationLimited && errors.length === 0) {
        this.lastBlockedUrl = '';
        this.busyUntil = 0;
      }
      return {
        tasks: allTasks,
        courseCount: courses.length,
        readCourses: readCourses,
        errors: errors,
        blocked: blocked,
        complete: !blocked && !authExpired && !durationLimited && errors.length === 0 && courses.length > 0,
        busyUntil: this.busyUntil,
        authExpired: authExpired,
        rest: restMap,
        notices: cloneNotices(notices),
        scannedCourseKeys: scannedCourseKeys,
        skippedCourses: skippedCourses
      };
    } finally {
      this.operationBusy = false;
    }
  }
}

function pushDueSec(times: number[], dueAt: string, startAt: string): void {
  const dueMs: number = Date.parse(dueAt);
  if (Number.isFinite(dueMs) && dueMs > 0) {
    times.push(Math.floor(dueMs / 1000));
  }
  const startMs: number = Date.parse(startAt);
  if (Number.isFinite(startMs) && startMs > 0) {
    times.push(Math.floor(startMs / 1000));
  }
}

