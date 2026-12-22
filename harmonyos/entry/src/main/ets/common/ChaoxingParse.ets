/**
 * 学习通只读解析层。规则对齐航院通 Harmony 包内 native.js（mobile/chaoxing.py 的手机端实现）：
 * 1. 只读：不签到、不刷课、不答题、不代交。
 * 2. 「没读到」不等于「没有」；未知状态不兜底成已完成或待办。
 * 3. 否定词先于肯定词；考试只有明确考完才算完成。
 */

export const CX_TODO_EXACT: string[] = ['未交', '未开始', '待互评'];
export const CX_DONE_EXACT: string[] = ['已完成', '待批阅', '已批阅', '已互评'];
export const CX_TODO_WORDS: string[] = ['未交', '未完成', '未提交', '未开始', '待提交', '待完成', '进行中'];
export const CX_DONE_WORDS: string[] = ['已完成', '已提交', '已交', '已批阅', '待批阅', '未批阅',
  '已通过', '已互评', '已作答', '已参加', '已批改', '已打分', '已得分', '成绩已出', '查看成绩'];
export const CX_DONE_EXAM: string[] = ['已完成', '已结束', '已交卷', '已参加', '待批阅', '已批阅', '已过期',
  '已提交', '已批改', '已作答', '成绩已出', '查看成绩'];

export const CX_REST_STREAK: number = 3;
export const CX_REST_SPAN_SEC: number = 7 * 86400;
export const CX_REST_GAP_SEC: number = 7 * 86400;
export const CX_COLD_DAY_SEC: number = 90 * 86400;
export const CX_COLD_NO_WHITE_SEC: number = 150 * 86400;
export const CX_ACT_PROBE_GAP_SEC: number = 7 * 86400;
export const CX_WARM_ACT_SEC: number = 30 * 86400;
export const CX_MAIL_LIVE_SEC: number = 45 * 86400;
export const CX_DISCUSS_LOOKUP_LIMIT: number = 8;

export interface ChaoxingRestRecord {
  streak: number;
  since: number;
  resting: boolean;
  lastAt: number;
  newest: number;
  cold: boolean;
  warm: number;
  act: boolean;
}

export interface ChaoxingNoticeItem {
  id: string;
  title: string;
  content: string;
  sender: string;
  at: number;
  url: string;
  unread: boolean;
}

export interface ChaoxingActiveItem {
  kind: string;
  kindName: string;
  title: string;
  status: string;
  state: string;
  startAt: number;
  endAt: number;
  signed: number;
  url: string;
  aid: string;
  activeType: string;
}

export function emptyRestRecord(): ChaoxingRestRecord {
  return {
    streak: 0,
    since: 0,
    resting: false,
    lastAt: 0,
    newest: 0,
    cold: false,
    warm: 0,
    act: false
  };
}

export function cloneRestRecord(raw: ChaoxingRestRecord): ChaoxingRestRecord {
  return {
    streak: raw.streak,
    since: raw.since,
    resting: raw.resting,
    lastAt: raw.lastAt,
    newest: raw.newest,
    cold: raw.cold,
    warm: raw.warm,
    act: raw.act
  };
}

export function cloneRestMap(raw: Record<string, ChaoxingRestRecord> | undefined): Record<string, ChaoxingRestRecord> {
  const next: Record<string, ChaoxingRestRecord> = {};
  if (raw === undefined || raw === null) {
    return next;
  }
  const keys: string[] = Object.keys(raw);
  for (const key of keys) {
    const item: ChaoxingRestRecord | undefined = raw[key];
    if (item === undefined || item === null) {
      continue;
    }
    next[key] = cloneRestRecord(item);
  }
  return next;
}

export function cloneNotice(item: ChaoxingNoticeItem): ChaoxingNoticeItem {
  return {
    id: item.id,
    title: item.title,
    content: item.content,
    sender: item.sender,
    at: item.at,
    url: item.url,
    unread: item.unread
  };
}

export function cloneNotices(list: ChaoxingNoticeItem[] | undefined): ChaoxingNoticeItem[] {
  const next: ChaoxingNoticeItem[] = [];
  if (list === undefined || list === null || !Array.isArray(list)) {
    return next;
  }
  for (const item of list) {
    if (item === undefined || item === null) {
      continue;
    }
    next.push(cloneNotice(item));
  }
  return next;
}

function trimText(value: string): string {
  return value.replace(/^\s+|\s+$/g, '');
}

/** 作业状态三档：todo / done / other。空状态与未知状态一律 other。 */
export function bucketWorkStatus(status: string): string {
  const s: string = trimText(status);
  if (s.length === 0) {
    return 'other';
  }
  for (const item of CX_TODO_EXACT) {
    if (s === item) {
      return 'todo';
    }
  }
  for (const item of CX_DONE_EXACT) {
    if (s === item) {
      return 'done';
    }
  }
  for (const word of CX_TODO_WORDS) {
    if (s.indexOf(word) >= 0) {
      return 'todo';
    }
  }
  for (const word of CX_DONE_WORDS) {
    if (s.indexOf(word) >= 0) {
      return 'done';
    }
  }
  if (looksLikeScoreStatus(s)) {
    return 'done';
  }
  return 'other';
}

export function isWorkDone(status: string): boolean {
  return bucketWorkStatus(status) === 'done';
}

/** 考试：只有明确考完/交卷的才算完成；没见过的取值留在待办。 */
export function isExamDone(status: string): boolean {
  const s: string = trimText(status);
  if (s.length === 0) {
    return false;
  }
  for (const word of CX_DONE_EXAM) {
    if (s.indexOf(word) >= 0) {
      return true;
    }
  }
  return looksLikeScoreStatus(s);
}

/** 状态栏直接给出分数，例如 95、95.5、95分、得分：95。否定词已在前面判过。 */
export function looksLikeScoreStatus(status: string): boolean {
  const s: string = trimText(status);
  if (s.length === 0) {
    return false;
  }
  if (/^\d+(?:\.\d+)?$/.test(s)) {
    return true;
  }
  if (/\d+(?:\.\d+)?\s*分/.test(s) && s.indexOf('满分') < 0 && s.indexOf('赋分') < 0 && s.indexOf('分钟') < 0) {
    return true;
  }
  return /(?:得分|成绩|分数)\s*[:：]?\s*\d+(?:\.\d+)?/.test(s);
}

export function extractScoreLabel(text: string): string {
  const raw: string = trimText(text).replace(/分钟/g, '');
  if (raw.length === 0) {
    return '';
  }
  const labeled: RegExpMatchArray | null = raw.match(/(?:得分|成绩|分数|我的得分)\s*[:：]?\s*(\d+(?:\.\d+)?)\s*分?/);
  if (labeled !== null && labeled.length > 1) {
    return labeled[1] + '分';
  }
  const fen: RegExpMatchArray | null = raw.match(/(\d+(?:\.\d+)?)\s*分/);
  if (fen !== null && fen.length > 1 && raw.indexOf('满分') < 0 && raw.indexOf('赋分') < 0) {
    return fen[1] + '分';
  }
  if (/^\d+(?:\.\d+)?$/.test(raw)) {
    return raw + '分';
  }
  return '';
}

export function isPlatformDone(kind: string, status: string): boolean {
  if (kind === 'exam') {
    return isExamDone(status);
  }
  if (kind === 'chapter' || kind === 'sign' || kind === 'topic' || kind === 'notice') {
    return false;
  }
  return isWorkDone(status);
}

export interface NoticeFacts {
  course: string;
  workName: string;
  startText: string;
  endText: string;
  examStartText: string;
  examEndText: string;
  duration: string;
  hintStatus: string;
}

export interface LinkedTaskFacts {
  status: string;
  score: string;
  done: boolean;
  known: boolean;
}

function labeledValue(text: string, labels: string[]): string {
  for (const label of labels) {
    const at: number = text.indexOf(label);
    if (at < 0) {
      continue;
    }
    let rest: string = text.substring(at + label.length).replace(/^[\s:：]+/, '');
    const cutMarks: string[] = ['课程名称', '作业名称', '试卷名称', '考试名称', '开始时间', '结束时间',
      '截止时间', '考试时间', '答题时长', '考试时长', '提示', '你的作业'];
    let cut: number = rest.length;
    for (const mark of cutMarks) {
      const pos: number = rest.indexOf(mark);
      if (pos > 0 && pos < cut) {
        cut = pos;
      }
    }
    rest = trimText(rest.substring(0, cut).replace(/[\r\n]+/g, ' '));
    if (rest.length > 0) {
      return rest;
    }
  }
  return '';
}

function firstDateTime(text: string): string {
  const full: RegExpMatchArray | null = text.match(/(\d{4}-\d{1,2}-\d{1,2}[\sT]+\d{1,2}:\d{2}(?::\d{2})?)/);
  if (full !== null && full.length > 1) {
    return full[1];
  }
  const shortDt: RegExpMatchArray | null = text.match(/(\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})/);
  return shortDt !== null && shortDt.length > 1 ? shortDt[1] : '';
}

/** 从收件箱正文抽出课程、作业名、起止时间和督促语气，避免把通知一律当成未完成。 */
export function parseNoticeFacts(title: string, content: string): NoticeFacts {
  const text: string = `${title}\n${content}`.replace(/&nbsp;/g, ' ');
  const facts: NoticeFacts = {
    course: labeledValue(text, ['课程名称']),
    workName: labeledValue(text, ['作业名称', '试卷名称', '考试名称']),
    startText: firstDateTime(labeledValue(text, ['开始时间'])),
    endText: firstDateTime(labeledValue(text, ['结束时间', '截止时间'])),
    examStartText: '',
    examEndText: '',
    duration: labeledValue(text, ['答题时长', '考试时长']),
    hintStatus: ''
  };
  const examPeriod: string = labeledValue(text, ['考试时间']);
  if (examPeriod.length > 0) {
    const range: RegExpMatchArray | null = examPeriod.match(
      /(\d{4}-\d{1,2}-\d{1,2}[\sT]+\d{1,2}:\d{2}|\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})\s*至\s*(\d{4}-\d{1,2}-\d{1,2}[\sT]+\d{1,2}:\d{2}|\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})/);
    if (range !== null && range.length > 2) {
      facts.examStartText = range[1];
      facts.examEndText = range[2];
    } else {
      facts.examStartText = firstDateTime(examPeriod);
    }
  }
  if (text.indexOf('仍未提交') >= 0 || text.indexOf('尚未提交') >= 0 || text.indexOf('请尽快作答') >= 0 ||
    text.indexOf('请尽快提交') >= 0) {
    facts.hintStatus = '未提交';
  } else if (extractScoreLabel(text).length > 0 || text.indexOf('已批阅') >= 0 || text.indexOf('成绩已') >= 0) {
    facts.hintStatus = extractScoreLabel(text).length > 0 ? ('已出成绩 ' + extractScoreLabel(text)) : '已批阅';
  }
  if (facts.course.length === 0) {
    const book: RegExpMatchArray | null = title.match(/《([^》]+)》/);
    if (book !== null && book.length > 1) {
      facts.course = book[1];
    }
  }
  return facts;
}

function plainHtml(html: string): string {
  return html
    .replace(/<script[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/\s+/g, ' ')
    .trim();
}

function pickStatusPhrase(text: string): string {
  const labeled: RegExpMatchArray | null = text.match(
    /(?:作业状态|提交状态|考试状态|作答状态|当前状态|状态)\s*[:：]?\s*(未提交|未完成|未交|待提交|待批阅|未批阅|已批阅|已批改|已提交|已完成|已作答|已交卷|已参加|待互评|已互评|进行中|未开始)/);
  if (labeled !== null && labeled.length > 1) {
    return labeled[1];
  }
  const words: string[] = ['待批阅', '未批阅', '已批阅', '已批改', '已提交', '已完成', '已作答', '已交卷',
    '已参加', '已互评', '待互评', '未提交', '未完成', '未交', '待提交'];
  for (const word of words) {
    if (text.indexOf(word) >= 0) {
      return word;
    }
  }
  return '';
}

/** 打开作业/考试落地页后，从页面文字判断是否已交、是否已出分。读不到就 known=false。 */
export function parseLinkedTaskPage(html: string, kind: string): LinkedTaskFacts {
  const text: string = plainHtml(html);
  const facts: LinkedTaskFacts = { status: '', score: '', done: false, known: false };
  if (text.length === 0) {
    return facts;
  }
  facts.score = extractScoreLabel(text);
  facts.status = pickStatusPhrase(text);
  if (facts.status.length === 0 && facts.score.length > 0) {
    facts.status = '已出成绩 ' + facts.score;
  } else if (facts.score.length > 0 && facts.status.indexOf(facts.score) < 0) {
    facts.status = facts.status + ' · ' + facts.score;
  }
  if (facts.status.length === 0 && facts.score.length === 0) {
    return facts;
  }
  facts.known = true;
  facts.done = kind === 'exam' ? isExamDone(facts.status) : isWorkDone(facts.status);
  if (!facts.done && facts.score.length > 0 && bucketWorkStatus(facts.status) !== 'todo') {
    facts.done = true;
  }
  return facts;
}

/** 签到：已签 true=1，未签/缺勤 false=0，认不出 -1。绝不把未知兜成未签。 */
export function signState(text: string): number {
  const t: string = trimText(text);
  if (t.length === 0) {
    return -1;
  }
  if (t.indexOf('已签') >= 0) {
    return 1;
  }
  if (t.indexOf('未签') >= 0 || t.indexOf('缺勤') >= 0) {
    return 0;
  }
  return -1;
}

export function kindOfActiveType(activeType: string): string {
  const raw: string = trimText(activeType).replace(/\.0$/, '');
  if (raw === '2' || raw === '74') {
    return 'sign';
  }
  if (raw === '5' || raw === '50') {
    return 'topic';
  }
  if (raw === '19') {
    return 'work';
  }
  if (raw === '34' || raw === '45') {
    return 'notice';
  }
  if (raw === '42' || raw === '68' || raw === '14' || raw === '43') {
    return 'quiz';
  }
  return 'other';
}

export function kindNameOfActiveType(activeType: string): string {
  const raw: string = trimText(activeType).replace(/\.0$/, '');
  if (raw === '2') {
    return '签到';
  }
  if (raw === '74') {
    return '签退';
  }
  if (raw === '5' || raw === '50') {
    return '主题讨论';
  }
  if (raw === '19') {
    return '作业';
  }
  if (raw === '34' || raw === '45') {
    return '通知';
  }
  if (raw === '42') {
    return '随堂练习';
  }
  if (raw === '68') {
    return '互动练习';
  }
  if (raw === '14') {
    return '问卷';
  }
  if (raw === '43') {
    return '投票';
  }
  if (raw === '4') {
    return '抢答';
  }
  if (raw === '11') {
    return '选人';
  }
  if (raw === '17') {
    return '直播';
  }
  if (raw === '48') {
    return '课程章节';
  }
  return '活动';
}

export function taskTypeOfKind(kind: string): string {
  if (kind === 'homework' || kind === 'work') {
    return '作业';
  }
  if (kind === 'exam') {
    return '考试';
  }
  if (kind === 'chapter') {
    return '章节学习';
  }
  if (kind === 'quiz') {
    return '测验';
  }
  if (kind === 'topic') {
    return '讨论';
  }
  if (kind === 'sign') {
    return '签到';
  }
  if (kind === 'notice') {
    return '通知';
  }
  return '其他';
}

export function sourceKindOfActive(kind: string): string {
  if (kind === 'work') {
    return 'homework';
  }
  if (kind === 'sign') {
    return 'sign';
  }
  if (kind === 'topic') {
    return 'topic';
  }
  if (kind === 'quiz') {
    return 'quiz';
  }
  if (kind === 'notice') {
    return 'notice';
  }
  return 'other';
}

export function activePagePath(activeType: string): string {
  const raw: string = trimText(activeType).replace(/\.0$/, '');
  if (raw === '2' || raw === '74') {
    return '/page/sign/signIn';
  }
  if (raw === '50') {
    return '/page/topicDiscuss/student/stu_reply_discuss';
  }
  if (raw === '42') {
    return '/page/quiz/stu/answerQuestion2';
  }
  if (raw === '14') {
    return '/page/quiz/stu/answerQuestion';
  }
  if (raw === '43') {
    return '/page/qvote/stu/answerQvote';
  }
  if (raw === '68') {
    return '/page/interactivepractice/stu/answerQu';
  }
  return '';
}

export function absChaoxingUrl(raw: string): string {
  let url: string = trimText(raw);
  if (url.length === 0) {
    return '';
  }
  if (url.indexOf('//') === 0) {
    url = 'https:' + url;
  }
  if (url.indexOf('http://') === 0) {
    url = 'https://' + url.substring(7);
  }
  if (url.indexOf('https://') !== 0) {
    return '';
  }
  const hostMatch: RegExpMatchArray | null = url.match(/^https:\/\/([^/:?#]+)/i);
  if (hostMatch === null || hostMatch.length < 2) {
    return '';
  }
  const host: string = hostMatch[1].toLowerCase();
  if (host === 'chaoxing.com' || host.endsWith('.chaoxing.com') ||
    host === 'xuexitong.com' || host.endsWith('.xuexitong.com')) {
    return url;
  }
  return '';
}

export function msToUnixSec(value: Object | string | number | undefined): number {
  if (value === undefined || value === null) {
    return 0;
  }
  const n: number = Number(value);
  if (!Number.isFinite(n) || n <= 0) {
    return 0;
  }
  if (n > 1e12) {
    return Math.floor(n / 1000);
  }
  if (n > 1e9) {
    return Math.floor(n);
  }
  return 0;
}

export function noticeTimeSec(raw: string): number {
  const s: string = trimText(raw);
  if (s.length === 0) {
    return 0;
  }
  if (/^\d+$/.test(s)) {
    return msToUnixSec(s);
  }
  const match: RegExpMatchArray | null = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})[ T](\d{1,2}):(\d{2})/);
  if (match === null) {
    return 0;
  }
  const date: Date = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]),
    Number(match[4]), Number(match[5]), 0);
  const ms: number = date.getTime();
  return Number.isFinite(ms) ? Math.floor(ms / 1000) : 0;
}

export function plainText(raw: string, limit: number): string {
  let text: string = raw;
  text = text.replace(/<(script|style)\b[\s\S]*?<\/\1>/gi, ' ');
  text = text.replace(/<br\s*\/?>|<\/p>|<\/div>/gi, '\n');
  text = text.replace(/<[^>]+>/g, '');
  text = text.replace(/&nbsp;/g, ' ').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&');
  text = text.replace(/[ \t\r\f\v\u3000]+/g, ' ');
  text = text.replace(/\n[ \t]*(\n[ \t]*)+/g, '\n\n');
  text = trimText(text);
  return text.length > limit ? text.substring(0, limit) : text;
}

function objectRecord(value: Object | undefined): Record<string, Object> {
  if (value === undefined || value === null || typeof value !== 'object' || Array.isArray(value)) {
    return {};
  }
  return value as Record<string, Object>;
}

function fieldText(record: Record<string, Object>, key: string): string {
  const value: Object | undefined = record[key];
  if (value === undefined || value === null) {
    return '';
  }
  return String(value);
}

export function noticeUrlOf(record: Record<string, Object>): string {
  const rawAttachment: Object | undefined = record['attachment'];
  let attachments: Array<Object> | undefined = undefined;
  if (typeof rawAttachment === 'string' && String(rawAttachment).length > 0) {
    try {
      const parsed: Object = JSON.parse(String(rawAttachment)) as Object;
      if (Array.isArray(parsed)) {
        attachments = parsed as Array<Object>;
      }
    } catch (error) {
      attachments = undefined;
    }
  } else if (Array.isArray(rawAttachment)) {
    attachments = rawAttachment as Array<Object>;
  }
  if (attachments !== undefined) {
    for (const rawItem of attachments) {
      const item: Record<string, Object> = objectRecord(rawItem);
      const keys: string[] = Object.keys(item);
      for (const key of keys) {
        const sub: Record<string, Object> = objectRecord(item[key]);
        const url: string = absChaoxingUrl(fieldText(sub, 'url'));
        if (url.length > 0) {
          return url;
        }
      }
    }
  }
  const topKeys: string[] = ['url', 'linkUrl', 'link', 'jumpUrl', 'jumpLink', 'targetUrl', 'href'];
  for (const key of topKeys) {
    const url: string = absChaoxingUrl(fieldText(record, key));
    if (url.length > 0) {
      return url;
    }
  }
  const content: string = fieldText(record, 'content').length > 0 ? fieldText(record, 'content') : fieldText(record, 'body');
  if (content.length === 0) {
    return '';
  }
  const hrefMatch: RegExpMatchArray | null = content.match(/href\s*=\s*["']([^"']+)["']/i);
  if (hrefMatch !== null && hrefMatch.length > 1) {
    const hrefUrl: string = absChaoxingUrl(hrefMatch[1]);
    if (hrefUrl.length > 0) {
      return hrefUrl;
    }
  }
  const stripped: string = content.replace(/<[^>]*>/g, ' ');
  const bare: RegExp = /(?:https?:)?\/\/[^\s"'<>()]+/gi;
  let match: RegExpExecArray | null = bare.exec(stripped);
  while (match !== null) {
    const found: string = absChaoxingUrl(match[0]);
    if (found.length > 0) {
      return found;
    }
    match = bare.exec(stripped);
  }
  return '';
}

export function parseNoticePage(payload: Record<string, Object>): ChaoxingNoticeItem[] {
  const noticesObj: Record<string, Object> = objectRecord(payload['notices']);
  let rowsRaw: Object | undefined = noticesObj['list'];
  if (!Array.isArray(rowsRaw) && Array.isArray(payload['list'])) {
    rowsRaw = payload['list'];
  }
  const result: ChaoxingNoticeItem[] = [];
  if (!Array.isArray(rowsRaw)) {
    return result;
  }
  for (const rawItem of rowsRaw as Array<Object>) {
    const item: Record<string, Object> = objectRecord(rawItem);
    const title: string = plainText(fieldText(item, 'title').length > 0 ? fieldText(item, 'title') : fieldText(item, 'subject'), 80);
    const timeRaw: string = fieldText(item, 'completeTime').length > 0 ? fieldText(item, 'completeTime')
      : (fieldText(item, 'createTime').length > 0 ? fieldText(item, 'createTime') : fieldText(item, 'time'));
    const isread: string = item['isread'] === undefined || item['isread'] === null ? '1' : String(item['isread']);
    result.push({
      id: fieldText(item, 'id').length > 0 ? fieldText(item, 'id')
        : (fieldText(item, 'noticeId').length > 0 ? fieldText(item, 'noticeId') : fieldText(item, 'nid')),
      title: title.length > 0 ? title : '（无标题）',
      content: plainText(fieldText(item, 'content').length > 0 ? fieldText(item, 'content') : fieldText(item, 'body'), 400),
      sender: plainText(
        fieldText(item, 'createrName').length > 0 ? fieldText(item, 'createrName')
          : (fieldText(item, 'senderName').length > 0 ? fieldText(item, 'senderName')
            : (fieldText(item, 'createName').length > 0 ? fieldText(item, 'createName') : fieldText(item, 'sender'))),
        30),
      at: noticeTimeSec(timeRaw),
      url: noticeUrlOf(item),
      unread: isread === '0'
    });
  }
  return result;
}

export function noticeLastGetId(payload: Record<string, Object>): string {
  const noticesObj: Record<string, Object> = objectRecord(payload['notices']);
  const last: string = fieldText(noticesObj, 'lastGetId');
  return last.length > 0 ? last : fieldText(payload, 'lastGetId');
}

export function noticeIsLastPage(payload: Record<string, Object>): boolean {
  const noticesObj: Record<string, Object> = objectRecord(payload['notices']);
  return noticesObj['lastPage'] === true || payload['lastPage'] === true;
}

export function mailAlive(notices: ChaoxingNoticeItem[], courseId: string, courseName: string, nowSec: number): boolean {
  if (notices.length === 0) {
    return false;
  }
  const name: string = normalizeCourseName(courseName);
  for (const item of notices) {
    const link: string = item.url;
    if (courseId.length > 0) {
      if (link.indexOf('courseId=' + courseId) >= 0 || link.indexOf('courseid=' + courseId) >= 0 ||
        link.indexOf('"courseId":' + courseId) >= 0 || link.indexOf('courseId%3D' + courseId) >= 0) {
        return true;
      }
    }
    if (item.at > 0 && nowSec - item.at > CX_MAIL_LIVE_SEC) {
      continue;
    }
    const blob: string = normalizeCourseName(item.title + ' ' + item.content);
    if (name.length >= 4 && blob.indexOf(name) >= 0) {
      return true;
    }
  }
  return false;
}

export function normalizeCourseName(value: string): string {
  let text: string = value;
  text = text.replace(/[Ⅰ]/g, 'I').replace(/[Ⅱ]/g, 'II').replace(/[Ⅲ]/g, 'III')
    .replace(/[Ⅳ]/g, 'IV').replace(/[Ⅴ]/g, 'V').replace(/[Ⅵ]/g, 'VI')
    .replace(/[Ⅶ]/g, 'VII').replace(/[Ⅷ]/g, 'VIII');
  text = text.replace(/[\s\u3000]/g, '');
  text = text.replace(/[，,、;；/／\\|·•\-—_（）()【】\[\]《》<>“”"':：.。!！?？]/g, '');
  return text.toUpperCase();
}

/**
 * 结课状态推进。okAll=false 时原样返回：失败不是空。
 * newestSec=0 表示「有内容但没给时间」，不判冷。
 */
export function restNext(prev: ChaoxingRestRecord | undefined, okAll: boolean, isEmpty: boolean,
  nowSec: number, newestSec: number): ChaoxingRestRecord {
  const st: ChaoxingRestRecord = prev === undefined ? emptyRestRecord() : cloneRestRecord(prev);
  if (!okAll) {
    return st;
  }
  if (isEmpty) {
    const streak: number = st.streak + 1;
    const since: number = st.since > 0 ? st.since : nowSec;
    return {
      streak: streak,
      since: since,
      lastAt: nowSec,
      newest: 0,
      cold: false,
      warm: st.warm,
      act: st.act,
      resting: streak >= CX_REST_STREAK && nowSec - since >= CX_REST_SPAN_SEC
    };
  }
  const cold: boolean = newestSec > 0 && (nowSec - newestSec) >= CX_COLD_DAY_SEC;
  if (cold) {
    return {
      streak: st.streak + 1,
      since: st.since > 0 ? st.since : nowSec,
      lastAt: nowSec,
      newest: newestSec,
      cold: (nowSec - newestSec) >= CX_COLD_NO_WHITE_SEC,
      warm: st.warm,
      act: st.act,
      resting: true
    };
  }
  return {
    streak: 0,
    since: nowSec,
    lastAt: nowSec,
    newest: newestSec,
    cold: false,
    warm: newestSec > 0 && (nowSec - newestSec) < CX_WARM_ACT_SEC ? nowSec : st.warm,
    act: false,
    resting: false
  };
}

/** 无教务课表时：只有冷课且收件箱也没提到，才降为只读活动。手动强制全扫。 */
export function courseScanTier(prev: ChaoxingRestRecord | undefined, force: boolean, mailOk: boolean): string {
  if (force) {
    return 'deep';
  }
  const st: ChaoxingRestRecord = prev === undefined ? emptyRestRecord() : prev;
  const coldNow: boolean = st.cold === true && !mailOk;
  return coldNow ? 'act' : 'deep';
}

export function shouldPauseEndedCourse(prev: ChaoxingRestRecord | undefined, force: boolean, nowSec: number): boolean {
  if (force || prev === undefined) {
    return false;
  }
  return prev.act === true && nowSec - prev.lastAt < CX_ACT_PROBE_GAP_SEC;
}

export function mailKindOfUrl(url: string): string {
  const lower: string = url.toLowerCase();
  if (lower.indexOf('workorexam=exam') >= 0) {
    return 'exam';
  }
  if (lower.indexOf('workorexam=work') >= 0) {
    return 'homework';
  }
  if (lower.indexOf('dowork') >= 0 || lower.indexOf('workid') >= 0 || lower.indexOf('/work/') >= 0) {
    return 'homework';
  }
  if (lower.indexOf('exam') >= 0 && lower.indexOf('examorwork') < 0) {
    return 'exam';
  }
  if (lower.indexOf('examorwork') >= 0) {
    return 'homework';
  }
  if (lower.indexOf('quiz') >= 0 || lower.indexOf('answerquestion') >= 0 || lower.indexOf('answerqu') >= 0) {
    return 'quiz';
  }
  return '';
}

export function taskRefIdOfUrl(url: string): string {
  const match: RegExpMatchArray | null = url.match(/[?&](?:taskrefId|workId|examId|workid|examid)=([^&]+)/i);
  return match !== null && match.length > 1 ? match[1] : '';
}

export function contentStuUrl(contentRaw: Object | undefined): string {
  let content: Object | undefined = contentRaw;
  if (typeof contentRaw === 'string' && String(contentRaw).length > 0) {
    try {
      content = JSON.parse(String(contentRaw)) as Object;
    } catch (error) {
      return '';
    }
  }
  const record: Record<string, Object> = objectRecord(content);
  return absChaoxingUrl(fieldText(record, 'stuUrl'));
}

export function discussUrlFromPayload(payload: Record<string, Object>, courseId: string, fallbackAid: string): string {
  const resultVal: Object | undefined = payload['result'];
  if (!(resultVal === 1 || resultVal === '1' || resultVal === true)) {
    return '';
  }
  const data: Record<string, Object> = objectRecord(payload['data']);
  const uuid: string = fieldText(data, 'uuid').trim();
  if (uuid.length === 0) {
    return '';
  }
  let domain: string = fieldText(data, 'groupwebDomain').trim().replace(/\/+$/, '');
  if (domain.length === 0) {
    domain = 'https://groupweb.chaoxing.com';
  }
  if (domain.indexOf('http://') === 0) {
    domain = 'https://' + domain.substring(7);
  }
  if (domain.indexOf('https://') !== 0) {
    domain = 'https://' + domain;
  }
  const aid: string = fieldText(data, 'activeId').length > 0 ? fieldText(data, 'activeId') : fallbackAid;
  return domain + '/course/topicDiscuss/info?uuid=' + encodeURIComponent(uuid) +
    '&activeId=' + encodeURIComponent(aid) +
    '&startTime=' + encodeURIComponent(fieldText(data, 'startTime')) +
    '&timeLong=' + encodeURIComponent(fieldText(data, 'timeLong')) +
    '&activeStatus=' + encodeURIComponent(fieldText(data, 'activeStatus')) +
    '&courseId=' + encodeURIComponent(courseId);
}

export function parseActiveList(payload: Record<string, Object>, courseId: string, classId: string,
  schoolId: string, cpi: string): ChaoxingActiveItem[] {
  const resultVal: Object | undefined = payload['result'];
  if (!(resultVal === 1 || resultVal === '1' || resultVal === true)) {
    const msg: string = fieldText(payload, 'errorMsg').length > 0 ? fieldText(payload, 'errorMsg')
      : (fieldText(payload, 'msg').length > 0 ? fieldText(payload, 'msg') : '活动列表返回失败');
    throw new Error(msg);
  }
  const data: Record<string, Object> = objectRecord(payload['data']);
  const rowsRaw: Object | undefined = data['activeList'];
  const result: ChaoxingActiveItem[] = [];
  if (!Array.isArray(rowsRaw)) {
    return result;
  }
  for (const rawItem of rowsRaw as Array<Object>) {
    const act: Record<string, Object> = objectRecord(rawItem);
    const title: string = trimText(fieldText(act, 'nameOne').length > 0 ? fieldText(act, 'nameOne') : fieldText(act, 'name'));
    if (title.length === 0) {
      continue;
    }
    const statusCode: string = trimText(fieldText(act, 'status'));
    const statusText: string = trimText(fieldText(act, 'nameTwo'));
    const activeType: string = trimText(fieldText(act, 'activeType')).replace(/\.0$/, '');
    const kind: string = kindOfActiveType(activeType);
    let state: string = statusCode === '1' ? 'live' : (statusCode === '2' ? 'ended' : 'pending');
    if ((kind === 'quiz' || kind === 'work') && bucketWorkStatus(statusText) === 'done') {
      state = 'done';
    }
    const aid: string = trimText(fieldText(act, 'id'));
    let url: string = contentStuUrl(act['content']);
    if (url.length === 0) {
      const path: string = activePagePath(activeType);
      if (path.length > 0 && courseId.length > 0 && classId.length > 0 && schoolId.length > 0 && aid.length > 0) {
        url = 'https://mobilelearn.chaoxing.com' + path +
          '?courseId=' + encodeURIComponent(courseId) +
          '&classId=' + encodeURIComponent(classId) +
          '&activeId=' + encodeURIComponent(aid) +
          '&fid=' + encodeURIComponent(schoolId);
        if (path.indexOf('stu_reply_discuss') >= 0) {
          if (cpi.length > 0) {
            url += '&cpi=' + encodeURIComponent(cpi);
          }
          url += '&showOnScreenShare=true';
        }
      }
    }
    result.push({
      kind: kind,
      kindName: kindNameOfActiveType(activeType),
      title: title,
      status: statusText,
      state: state,
      startAt: msToUnixSec(act['startTime']),
      endAt: kind === 'notice' ? 0 : msToUnixSec(act['endTime']),
      signed: kind === 'sign' ? signState(statusText) : -1,
      url: url,
      aid: aid,
      activeType: activeType
    });
  }
  return result;
}

export function newestContentSec(times: number[]): number {
  let newest: number = 0;
  for (const value of times) {
    if (value > newest) {
      newest = value;
    }
  }
  return newest;
}

export function isoFromUnixSec(sec: number): string {
  if (sec <= 0) {
    return '';
  }
  const date: Date = new Date(sec * 1000);
  const offsetMin: number = -date.getTimezoneOffset();
  const sign: string = offsetMin >= 0 ? '+' : '-';
  const abs: number = Math.abs(offsetMin);
  const pad = (n: number): string => (n < 10 ? '0' + String(n) : String(n));
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}${sign}${pad(Math.floor(abs / 60))}:${pad(abs % 60)}`;
}
