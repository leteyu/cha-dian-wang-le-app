/**
 * 学习通全功能只读同步与解析引擎（完整移植自 HarmonyOS v3.4.2 ChaoxingParse.ets + ChaoxingService.ets）
 * - 4 种官方登录：官方网页 WebView / 官方二维码扫码轮询 / 账号密码（AES-128-CBC）/ 短信验证码
 * - 6 源只读同步：课程列表双接口双镜像域 / stucoursemiddle 配对 stuenc+workEnc / 课程作业+详情补读
 *   / 课程考试 + 账号考试 / 课堂活动(签到/讨论/测验/通知) / 章节进度 / 收件箱通知+邮件任务核对与成绩提取
 * - 风控保护：450ms 单出口全局节流 / 课间 1.8s+随机抖动 / HTTP 202 15分钟冷静期 / 9010 安全验证直达 / 三态在线探针 / 冷课休眠 restMap
 */
(function () {
  'use strict';

  const Bridge = window.AndroidBridge || null;

  const PASSPORT_ORIGINS = ['https://passport2.xuexitong.com', 'https://passport2.chaoxing.com'];
  const PORTAL_BASES = ['https://i.xuexitong.com/base', 'https://i.chaoxing.com/base'];
  const COURSE_REF_URL = 'https://mooc2-ans.chaoxing.com/mooc2-ans/visit/interaction';
  const COURSE_PAGE_URL = 'https://mooc1.chaoxing.com/visit/stucoursemiddle';
  const WORK_LIST_URL = 'https://mooc1.chaoxing.com/mooc2/work/list';
  const EXAM_COURSE_LIST_URL = 'https://mooc1.chaoxing.com/exam-ans/mooc2/exam/exam-list';
  const ACTIVE_LIST_URL = 'https://mobilelearn.chaoxing.com/v2/apis/active/student/activelist';
  const NOTICE_LIST_URL = 'https://notice.chaoxing.com/pc/notice/getNoticeList';
  const NOTICE_REF_URL = 'https://notice.chaoxing.com/pc/notice/index';
  const CHAPTER_URL = 'https://mooc2-ans.chaoxing.com/mooc2-ans/mycourse/studentcourse';
  const DISCUSS_INFO_URL = 'https://mobilelearn.chaoxing.com/v2/apis/discuss/getTopicDiscussInfo';

  const CX_REQ_GAP_MS = 1250;
  const CX_REQ_JITTER_MS = 650;
  const CX_COURSE_GAP_MS = 2200;
  const CX_COURSE_JITTER_MS = 900;
  const CX_BUSY_COOLDOWN_MS = 15 * 60 * 1000;
  const CX_REACH_CACHE_MS = 20 * 1000;
  const CX_AUTH_STREAK_LIMIT = 3;
  const CX_NOTICE_PAGE_LIMIT_SMART = 3;
  const CX_NOTICE_PAGE_LIMIT_DEEP = 8;
  const MAX_DETAIL_LOOKUPS_SMART = 0;
  const MAX_DETAIL_LOOKUPS_DEEP = 2;
  const CX_DISCUSS_LOOKUP_LIMIT = 4;

  const CX_REST_STREAK = 3;
  const CX_REST_SPAN_SEC = 7 * 86400;
  const CX_COLD_DAY_SEC = 90 * 86400;
  const CX_COLD_NO_WHITE_SEC = 150 * 86400;
  const CX_ACT_PROBE_GAP_SEC = 7 * 86400;
  const CX_WARM_ACT_SEC = 30 * 86400;
  const CX_MAIL_LIVE_SEC = 45 * 86400;

  const CX_TODO_EXACT = ['未交', '未开始', '待互评'];
  const CX_DONE_EXACT = ['已完成', '待批阅', '已批阅', '已互评'];
  const CX_TODO_WORDS = ['未交', '未完成', '未提交', '未开始', '待提交', '待完成', '进行中'];
  const CX_DONE_WORDS = ['已完成', '已提交', '已交', '已批阅', '待批阅', '未批阅',
    '已通过', '已互评', '已作答', '已参加', '已批改', '已打分', '已得分', '成绩已出', '查看成绩'];
  const CX_DONE_EXAM = ['已完成', '已结束', '已交卷', '已参加', '待批阅', '已批阅', '已过期',
    '已提交', '已批改', '已作答', '成绩已出', '查看成绩'];

  // ==================== Native Fetch Bridge ====================
  const pendingFetches = new Map();
  let reqSeq = 1;

  window.__onNativeFetchResult = function (reqId, rawJson) {
    const resolver = pendingFetches.get(reqId);
    if (!resolver) return;
    pendingFetches.delete(reqId);
    try {
      resolver(JSON.parse(rawJson));
    } catch (_) {
      resolver({ ok: false, status: 0, error: '原生网络响应解析失败' });
    }
  };

  function rawNativeFetch(url, method, headers, body, binary, preferWebView) {
    if (!Bridge || !Bridge.nativeFetchAsync) {
      return Promise.resolve({ ok: false, status: 0, error: '当前环境不支持原生直连，请在 Android 设备运行' });
    }
    const id = 'cx_' + (reqSeq++);
    return new Promise((resolve) => {
      pendingFetches.set(id, resolve);
      if (preferWebView && !binary && Bridge.webViewFetchAsync) {
        Bridge.webViewFetchAsync(
          id,
          url,
          method || 'GET',
          JSON.stringify(headers || {}),
          body || ''
        );
        return;
      }
      Bridge.nativeFetchAsync(
        id,
        url,
        method || 'GET',
        JSON.stringify(headers || {}),
        body || '',
        !!binary
      );
    });
  }

  function sleep(ms) {
    return ms > 0 ? new Promise((r) => setTimeout(r, ms)) : Promise.resolve();
  }

  function trimText(v) {
    return String(v || '').replace(/^\s+|\s+$/g, '');
  }

  function htmlDecode(v) {
    return String(v || '')
      .replace(/&nbsp;/gi, ' ')
      .replace(/&amp;/gi, '&')
      .replace(/&quot;/gi, '"')
      .replace(/&#39;|&apos;/gi, "'")
      .replace(/&lt;/gi, '<')
      .replace(/&gt;/gi, '>')
      .replace(/&#(\d+);/g, (_, n) => String.fromCharCode(Number(n)));
  }

  function stripHtml(v) {
    return htmlDecode(
      String(v || '')
        .replace(/<script[\s\S]*?<\/script>|<style[\s\S]*?<\/style>/gi, ' ')
        .replace(/<[^>]+>/g, ' ')
    ).replace(/[\t\r\n ]+/g, ' ').trim();
  }

  function plainText(raw, limit) {
    let text = String(raw || '')
      .replace(/<(script|style)\b[\s\S]*?<\/\1>/gi, ' ')
      .replace(/<br\s*\/?>|<\/p>|<\/div>/gi, '\n')
      .replace(/<[^>]+>/g, '');
    text = htmlDecode(text).replace(/[ \t\r\f\v\u3000]+/g, ' ').replace(/\n[ \t]*(\n[ \t]*)+/g, '\n\n').trim();
    return text.length > limit ? text.substring(0, limit) : text;
  }

  function hostOf(url) {
    const m = String(url || '').match(/^https?:\/\/([^/:?#]+)/i);
    return m && m[1] ? m[1].toLowerCase() : '';
  }

  function isTrustedHost(host) {
    return host === 'chaoxing.com' || host.endsWith('.chaoxing.com') ||
      host === 'xuexitong.com' || host.endsWith('.xuexitong.com');
  }

  function absChaoxingUrl(raw) {
    let url = trimText(raw);
    if (!url) return '';
    if (url.startsWith('//')) url = 'https:' + url;
    if (url.startsWith('http://')) url = 'https://' + url.substring(7);
    if (!url.startsWith('https://')) return '';
    return isTrustedHost(hostOf(url)) ? url : '';
  }

  function normalizeTrustedUrl(rawUrl, fallbackOrigin) {
    let url = htmlDecode(rawUrl).trim();
    if (!url) return '';
    if (url.startsWith('//')) url = 'https:' + url;
    else if (url.startsWith('/')) url = fallbackOrigin + url;
    else if (url.startsWith('http://')) url = 'https://' + url.substring(7);
    if (!url.startsWith('https://')) return '';
    return isTrustedHost(hostOf(url)) ? url : '';
  }

  function queryUrl(base, pairs) {
    const parts = pairs.map((p) => encodeURIComponent(p[0]) + '=' + encodeURIComponent(p[1]));
    return base + (base.indexOf('?') >= 0 ? '&' : '?') + parts.join('&');
  }

  function encodeForm(pairs) {
    return pairs.map((p) => encodeURIComponent(p[0]) + '=' + encodeURIComponent(p[1])).join('&');
  }

  function hiddenValue(page, name) {
    const inputs = /<input\b[^>]*>/gi;
    let m;
    while ((m = inputs.exec(page)) !== null) {
      const tag = m[0];
      const idM = tag.match(/\bid\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i);
      const nameM = tag.match(/\bname\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i);
      const valM = tag.match(/\bvalue\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/i);
      const idV = idM ? (idM[1] || idM[2] || idM[3] || '') : '';
      const nameV = nameM ? (nameM[1] || nameM[2] || nameM[3] || '') : '';
      if (idV === name || nameV === name) {
        return htmlDecode((valM ? (valM[1] || valM[2] || valM[3] || '') : '').trim());
      }
    }
    return '';
  }

  function queryValue(url, aliases) {
    const decoded = htmlDecode(url).replace(/\\u0026/gi, '&').replace(/\\x26/gi, '&');
    const qAt = decoded.indexOf('?');
    const query = qAt >= 0 ? decoded.substring(qAt + 1) : decoded;
    for (const pair of query.split(/[&;]/)) {
      const eq = pair.indexOf('=');
      if (eq <= 0) continue;
      let k = pair.substring(0, eq).trim();
      let v = pair.substring(eq + 1).trim();
      try {
        k = decodeURIComponent(k.replace(/\+/g, ' '));
        v = decodeURIComponent(v.replace(/\+/g, ' '));
      } catch (_) {}
      if (aliases.some((a) => a.toLowerCase() === k.toLowerCase())) {
        return v.replace(/["'\\\s);,]+$/g, '').replace(/^["'(\s]+/g, '');
      }
    }
    return '';
  }

  function toLocalIso(date) {
    const pad = (n) => (n < 10 ? '0' + n : '' + n);
    const off = -date.getTimezoneOffset();
    const sign = off >= 0 ? '+' : '-';
    const abs = Math.abs(off);
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}${sign}${pad(Math.floor(abs / 60))}:${pad(abs % 60)}`;
  }

  function beijingLocalIso(dateText, timeText) {
    const m = `${dateText} ${timeText}`.match(/(\d{4})-(\d{1,2})-(\d{1,2})[T\s]+(\d{1,2}):(\d{2})/);
    if (!m) return '';
    const utcMs = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]) - 8, Number(m[5]), 0, 0);
    return Number.isFinite(utcMs) ? toLocalIso(new Date(utcMs)) : '';
  }

  function isoFromUnixSec(sec) {
    if (!sec || sec <= 0) return '';
    return toLocalIso(new Date(sec * 1000));
  }

  function msToUnixSec(val) {
    const n = Number(val);
    if (!Number.isFinite(n) || n <= 0) return 0;
    if (n > 1e12) return Math.floor(n / 1000);
    if (n > 1e9) return Math.floor(n);
    return 0;
  }

  function nearestDeadline(value) {
    const m = String(value || '').match(/(\d{1,2})-(\d{1,2})\s+(\d{1,2}):(\d{2})/);
    if (!m) return '';
    const now = new Date();
    let d = new Date(now.getFullYear(), Number(m[1]) - 1, Number(m[2]), Number(m[3]), Number(m[4]), 0, 0);
    if (d.getTime() < now.getTime() - 180 * 86400000) d.setFullYear(now.getFullYear() + 1);
    else if (d.getTime() > now.getTime() + 180 * 86400000) d.setFullYear(now.getFullYear() - 1);
    return toLocalIso(d);
  }

  // ==================== ChaoxingParse Rules ====================
  function looksLikeScoreStatus(status) {
    const s = trimText(status);
    if (!s) return false;
    if (/^\d+(?:\.\d+)?$/.test(s)) return true;
    if (/\d+(?:\.\d+)?\s*分/.test(s) && !s.includes('满分') && !s.includes('赋分') && !s.includes('分钟')) return true;
    return /(?:得分|成绩|分数)\s*[:：]?\s*\d+(?:\.\d+)?/.test(s);
  }

  function extractScoreLabel(text) {
    const raw = trimText(text).replace(/分钟/g, '');
    if (!raw) return '';
    const labeled = raw.match(/(?:得分|成绩|分数|我的得分)\s*[:：]?\s*(\d+(?:\.\d+)?)\s*分?/);
    if (labeled && labeled[1]) return labeled[1] + '分';
    const fen = raw.match(/(\d+(?:\.\d+)?)\s*分/);
    if (fen && fen[1] && !raw.includes('满分') && !raw.includes('赋分')) return fen[1] + '分';
    if (/^\d+(?:\.\d+)?$/.test(raw)) return raw + '分';
    return '';
  }

  function bucketWorkStatus(status) {
    const s = trimText(status);
    if (!s) return 'other';
    if (CX_TODO_EXACT.includes(s)) return 'todo';
    if (CX_DONE_EXACT.includes(s)) return 'done';
    if (CX_TODO_WORDS.some((w) => s.includes(w))) return 'todo';
    if (CX_DONE_WORDS.some((w) => s.includes(w))) return 'done';
    if (looksLikeScoreStatus(s)) return 'done';
    return 'other';
  }

  function isWorkDone(status) {
    return bucketWorkStatus(status) === 'done';
  }

  function isExamDone(status) {
    const s = trimText(status);
    if (!s) return false;
    if (CX_DONE_EXAM.some((w) => s.includes(w))) return true;
    return looksLikeScoreStatus(s);
  }

  function isPlatformDone(kind, status) {
    if (kind === 'exam') return isExamDone(status);
    if (kind === 'chapter' || kind === 'sign' || kind === 'topic' || kind === 'notice') return false;
    return isWorkDone(status);
  }

  function taskTypeOfKind(kind) {
    const map = {
      homework: '作业', work: '作业', exam: '考试', chapter: '章节学习',
      quiz: '测验', topic: '讨论', sign: '签到', notice: '通知'
    };
    return map[kind] || '其他';
  }

  function sourceKindOfActive(kind) {
    if (kind === 'work') return 'homework';
    if (['sign', 'topic', 'quiz', 'notice'].includes(kind)) return kind;
    return 'other';
  }

  function kindOfActiveType(activeType) {
    const raw = trimText(activeType).replace(/\.0$/, '');
    if (raw === '2' || raw === '74') return 'sign';
    if (raw === '5' || raw === '50') return 'topic';
    if (raw === '19') return 'work';
    if (raw === '34' || raw === '45') return 'notice';
    if (['42', '68', '14', '43'].includes(raw)) return 'quiz';
    return 'other';
  }

  function kindNameOfActiveType(activeType) {
    const map = {
      '2': '签到', '74': '签退', '5': '主题讨论', '50': '主题讨论', '19': '作业',
      '34': '通知', '45': '通知', '42': '随堂练习', '68': '互动练习',
      '14': '问卷', '43': '投票', '4': '抢答', '11': '选人', '17': '直播', '48': '课程章节'
    };
    return map[trimText(activeType).replace(/\.0$/, '')] || '活动';
  }

  function activePagePath(activeType) {
    const map = {
      '2': '/page/sign/signIn', '74': '/page/sign/signIn',
      '50': '/page/topicDiscuss/student/stu_reply_discuss',
      '42': '/page/quiz/stu/answerQuestion2',
      '14': '/page/quiz/stu/answerQuestion',
      '43': '/page/qvote/stu/answerQvote',
      '68': '/page/interactivepractice/stu/answerQu'
    };
    return map[trimText(activeType).replace(/\.0$/, '')] || '';
  }

  function signState(text) {
    const t = trimText(text);
    if (!t) return -1;
    if (t.includes('已签')) return 1;
    if (t.includes('未签') || t.includes('缺勤')) return 0;
    return -1;
  }

  function parseLinkedTaskPage(html, kind) {
    const text = stripHtml(html);
    const facts = { status: '', score: '', done: false, known: false };
    if (!text) return facts;
    facts.score = extractScoreLabel(text);
    const labeled = text.match(/(?:作业状态|提交状态|考试状态|作答状态|当前状态|状态)\s*[:：]?\s*(未提交|未完成|未交|待提交|待批阅|未批阅|已批阅|已批改|已提交|已完成|已作答|已交卷|已参加|待互评|已互评|进行中|未开始)/);
    if (labeled && labeled[1]) {
      facts.status = labeled[1];
    } else {
      const words = ['待批阅', '未批阅', '已批阅', '已批改', '已提交', '已完成', '已作答', '已交卷',
        '已参加', '已互评', '待互评', '未提交', '未完成', '未交', '待提交'];
      for (const w of words) {
        if (text.includes(w)) { facts.status = w; break; }
      }
    }
    if (!facts.status && facts.score) facts.status = '已出成绩 ' + facts.score;
    else if (facts.score && !facts.status.includes(facts.score)) facts.status += ' · ' + facts.score;
    if (!facts.status && !facts.score) return facts;
    facts.known = true;
    facts.done = kind === 'exam' ? isExamDone(facts.status) : isWorkDone(facts.status);
    if (!facts.done && facts.score && bucketWorkStatus(facts.status) !== 'todo') facts.done = true;
    return facts;
  }

  function labeledValue(text, labels) {
    const cutMarks = ['课程名称', '作业名称', '试卷名称', '考试名称', '开始时间', '结束时间',
      '截止时间', '考试时间', '答题时长', '考试时长', '提示', '你的作业'];
    for (const label of labels) {
      const at = text.indexOf(label);
      if (at < 0) continue;
      let rest = text.substring(at + label.length).replace(/^[\s:：]+/, '');
      let cut = rest.length;
      for (const mk of cutMarks) {
        const pos = rest.indexOf(mk);
        if (pos > 0 && pos < cut) cut = pos;
      }
      rest = trimText(rest.substring(0, cut).replace(/[\r\n]+/g, ' '));
      if (rest) return rest;
    }
    return '';
  }

  function firstDateTime(text) {
    const full = text.match(/(\d{4}-\d{1,2}-\d{1,2}[\sT]+\d{1,2}:\d{2}(?::\d{2})?)/);
    if (full && full[1]) return full[1];
    const shortDt = text.match(/(\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})/);
    return shortDt && shortDt[1] ? shortDt[1] : '';
  }

  function parseNoticeFacts(title, content) {
    const text = `${title}\n${content}`.replace(/&nbsp;/g, ' ');
    const facts = {
      course: labeledValue(text, ['课程名称']),
      workName: labeledValue(text, ['作业名称', '试卷名称', '考试名称']),
      startText: firstDateTime(labeledValue(text, ['开始时间'])),
      endText: firstDateTime(labeledValue(text, ['结束时间', '截止时间'])),
      examStartText: '',
      examEndText: '',
      duration: labeledValue(text, ['答题时长', '考试时长']),
      hintStatus: ''
    };
    const examPeriod = labeledValue(text, ['考试时间']);
    if (examPeriod) {
      const range = examPeriod.match(/(\d{4}-\d{1,2}-\d{1,2}[\sT]+\d{1,2}:\d{2}|\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})\s*至\s*(\d{4}-\d{1,2}-\d{1,2}[\sT]+\d{1,2}:\d{2}|\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})/);
      if (range) { facts.examStartText = range[1]; facts.examEndText = range[2]; }
      else facts.examStartText = firstDateTime(examPeriod);
    }
    if (/仍未提交|尚未提交|请尽快作答|请尽快提交/.test(text)) facts.hintStatus = '未提交';
    else if (extractScoreLabel(text) || /已批阅|成绩已/.test(text)) {
      const sc = extractScoreLabel(text);
      facts.hintStatus = sc ? ('已出成绩 ' + sc) : '已批阅';
    }
    if (!facts.course) {
      const book = title.match(/《([^》]+)》/);
      if (book && book[1]) facts.course = book[1];
    }
    return facts;
  }

  function normalizeCourseName(v) {
    return String(v || '')
      .replace(/Ⅰ/g, 'I').replace(/Ⅱ/g, 'II').replace(/Ⅲ/g, 'III').replace(/Ⅳ/g, 'IV')
      .replace(/[\s\u3000，,、;；/／\\|·•\-—_（）()【】\[\]《》<>“”"':：.。!！?？]/g, '')
      .toUpperCase();
  }

  function mailAlive(notices, courseId, courseName, nowSec) {
    if (!notices || notices.length === 0) return false;
    const name = normalizeCourseName(courseName);
    for (const item of notices) {
      const link = item.url || '';
      if (courseId && (link.includes('courseId=' + courseId) || link.includes('courseid=' + courseId) ||
        link.includes('"courseId":' + courseId) || link.includes('courseId%3D' + courseId))) {
        return true;
      }
      if (item.at > 0 && nowSec - item.at > CX_MAIL_LIVE_SEC) continue;
      if (name.length >= 4 && normalizeCourseName((item.title || '') + ' ' + (item.content || '')).includes(name)) {
        return true;
      }
    }
    return false;
  }

  function mailKindOfUrl(url) {
    const l = String(url || '').toLowerCase();
    if (l.includes('workorexam=exam')) return 'exam';
    if (l.includes('workorexam=work')) return 'homework';
    if (l.includes('dowork') || l.includes('workid') || l.includes('/work/')) return 'homework';
    if (l.includes('exam') && !l.includes('examorwork')) return 'exam';
    if (l.includes('examorwork')) return 'homework';
    if (l.includes('quiz') || l.includes('answerquestion') || l.includes('answerqu')) return 'quiz';
    return '';
  }

  function taskRefIdOfUrl(url) {
    const m = String(url || '').match(/[?&](?:taskrefId|workId|examId|workid|examid)=([^&]+)/i);
    return m && m[1] ? m[1] : '';
  }

  function emptyRestRecord() {
    return { streak: 0, since: 0, resting: false, lastAt: 0, newest: 0, cold: false, warm: 0, act: false };
  }

  function restNext(prev, okAll, isEmpty, nowSec, newestSec) {
    const st = prev ? Object.assign({}, prev) : emptyRestRecord();
    if (!okAll) return st;
    if (isEmpty) {
      const streak = st.streak + 1;
      const since = st.since > 0 ? st.since : nowSec;
      return {
        streak, since, lastAt: nowSec, newest: 0, cold: false, warm: st.warm, act: st.act,
        resting: streak >= CX_REST_STREAK && nowSec - since >= CX_REST_SPAN_SEC
      };
    }
    if (newestSec > 0 && (nowSec - newestSec) >= CX_COLD_DAY_SEC) {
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
      streak: 0, since: nowSec, lastAt: nowSec, newest: newestSec, cold: false,
      warm: newestSec > 0 && (nowSec - newestSec) < CX_WARM_ACT_SEC ? nowSec : st.warm,
      act: false, resting: false
    };
  }

  // ==================== ChaoxingService Engine ====================
  class ChaoxingEngine {
    constructor() {
      this.portalBase = PORTAL_BASES[1];
      this.qrOrigin = PASSPORT_ORIGINS[0];
      this.qrUuid = '';
      this.qrEnc = '';
      this.qrPageUrl = '';
      this.connected = Bridge ? !!Bridge.hasChaoxingSession() : false;
      this.operationBusy = false;
      this.lastBlockedUrl = '';
      this.lastRequestAt = 0;
      this.busyUntil = 0;
      this.reachCachedAt = 0;
      this.reachCachedVal = undefined;
      this.lastCourseCandidates = 0;
    }

    isConnected() { return this.connected; }
    isBusy() { return this.operationBusy; }
    getLastBlockedUrl() { return this.lastBlockedUrl; }
    /**
     * Align with HarmonyOS Index.ets openSecurityVerifyPage():
     * Load the EXACT blocked Chaoxing URL directly so the official 【9010】 captcha page renders!
     * Only substitute pure POST-only endpoints that cannot respond to GET.
     */
    getVerifyTargetUrl() {
      const raw = String(this.lastBlockedUrl || '').trim();
      const isPostOnly = /\/(getNoticeList|getauthstatus|fanyalogin|fanyaloginbycode|booleanCode|isPhoneExist)(?:$|\?)/i.test(raw);
      if (raw.startsWith('https://') && isTrustedHost(hostOf(raw)) && !isPostOnly) {
        return raw;
      }
      const h = hostOf(raw);
      if (h.startsWith('notice.')) {
        return h.endsWith('.xuexitong.com')
          ? 'https://notice.xuexitong.com/pc/notice/index'
          : 'https://notice.chaoxing.com/pc/notice/index';
      }
      if (h.includes('xuexitong.com') || this.portalBase.includes('xuexitong.com')) {
        return 'https://mooc1.xuexitong.com/visit/courses';
      }
      return 'https://mooc1.chaoxing.com/visit/courses';
    }
    hasSecurityBlock() { return this.lastBlockedUrl.length > 0; }
    getBusyUntil() { return this.busyUntil; }
    isBusyCoolingDown() { return this.busyUntil > Date.now(); }
    clearBusyCooldown() { this.busyUntil = 0; this.lastBlockedUrl = ''; }

    disconnect() {
      if (Bridge && Bridge.clearChaoxingSession) Bridge.clearChaoxingSession();
      this.qrUuid = '';
      this.qrEnc = '';
      this.qrPageUrl = '';
      this.connected = false;
      this.lastBlockedUrl = '';
      this.busyUntil = 0;
      this.reachCachedAt = 0;
      this.reachCachedVal = undefined;
    }

    abandonQrChallenge() {
      this.qrUuid = '';
      this.qrEnc = '';
    }

    isSecurityBlockError(err) {
      const m = err instanceof Error ? err.message : String(err || '');
      return /HTTP 202|HTTP 403|HTTP 429|\b9010\b|人机验证|安全验证|访问频率限制|请求过于频繁|排队限流|冷静期|请完成.{0,8}验证/.test(m);
    }

    isAuthError(err) {
      const m = err instanceof Error ? err.message : String(err || '');
      return /HTTP 401|登录态已失效|重新登录|未登录|跳到登录页|会话已失效/.test(m);
    }

    looksLikeSecurityBlock(bodyText) {
      if (!bodyText) return false;
      const plain = stripHtml(bodyText);
      if (/人机验证|安全验证|访问频率限制|请求过于频繁|请完成.{0,8}验证|请输入验证码|滑动验证|拖动滑块|行为验证|操作异常/.test(plain)) return true;
      return plain.includes('9010') && /验证码|验证/.test(plain);
    }

    looksLikeLoginPage(text) {
      const trimmed = String(text || '').trim();
      if (!trimmed) return false;
      const ch = trimmed.charAt(0);
      if (ch === '{' || ch === '[') return false;
      const plain = stripHtml(trimmed);
      if (/passport2\.(?:chaoxing|xuexitong)\.com\/(?:m?login|login)|用户登录|请先登录|登录后查看|用户未登录|登录超时|未登录|请登录|重新登录|扫码登录/.test(plain)) {
        return true;
      }
      return /(?:location\.href|location\.replace|location\.assign)\s*[=(]\s*['"][^'"]*(?:passport\d?\.(?:chaoxing|xuexitong)\.com|\/m?login)/i.test(trimmed)
        || /<meta[^>]+http-equiv\s*=\s*["']refresh["'][^>]*url\s*=\s*[^>]*(?:passport|\/m?login)/i.test(trimmed);
    }

    isJsonLoggedOut(payload) {
      if (!payload || typeof payload !== 'object') return false;
      const bad = payload.status === false || payload.result === 0 || payload.result === '0';
      if (!bad) return false;
      const msg = String(payload.msg || payload.errorMsg || payload.message || '');
      return msg.includes('登录') || /login/i.test(msg);
    }

    mirrorHosts(host) {
      const hosts = [host];
      if (host.endsWith('.chaoxing.com') || host === 'chaoxing.com') hosts.push(host.replace('chaoxing.com', 'xuexitong.com'));
      else if (host.endsWith('.xuexitong.com') || host === 'xuexitong.com') hosts.push(host.replace('xuexitong.com', 'chaoxing.com'));
      if (this.portalBase.includes('xuexitong.com')) hosts.reverse();
      return hosts;
    }

    parseJsonpOrJson(raw) {
      let s = String(raw || '').trim();
      const cb = s.match(/^[^(]+\(([\s\S]*)\);?$/);
      if (cb && cb[1]) s = cb[1].trim();
      return JSON.parse(s);
    }

    async requestWithMeta(url, method, body, referer, accept, binary, ajaxHeader) {
      const targetGap = CX_REQ_GAP_MS + Math.floor(Math.random() * CX_REQ_JITTER_MS);
      const elapsed = Date.now() - this.lastRequestAt;
      if (this.lastRequestAt > 0 && elapsed < targetGap) {
        await sleep(targetGap - elapsed);
      }
      this.lastRequestAt = Date.now();

      const headers = { Accept: accept || '*/*' };
      if (referer) headers.Referer = referer;
      if (ajaxHeader || method === 'POST') headers['X-Requested-With'] = 'XMLHttpRequest';
      if (method === 'POST') headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';

      // Option A: Route all post-login sync requests through the exact same Chromium cxWebView kernel
      // as 9010 verification (shared TLS JA3/JA4, HTTP/2, Sec-Fetch-*, CookieManager & acw_tc).
      const host = hostOf(url);
      const isPassport = host.startsWith('passport');
      const useSameKernelWebView = !binary && this.connected && !isPassport;

      const res = await rawNativeFetch(url, method || 'GET', headers, body || '', !!binary, useSameKernelWebView);
      if (!res || !res.ok) {
        throw new Error((res && res.error) ? res.error : '连不上学习通：网络未连通或校园网尚未认证。');
      }
      const code = Number(res.status || 0);
      const finalUrl = res.finalUrl || url;
      if (code === 202) {
        this.busyUntil = Date.now() + CX_BUSY_COOLDOWN_MS;
        this.lastBlockedUrl = finalUrl;
        throw new Error('学习通排队限流（HTTP 202），已暂停请求并进入 15 分钟冷静期。');
      }
      if (code === 401) throw new Error('学习通登录态已失效（HTTP 401），请重新连接。');
      if (code === 403 || code === 429) {
        this.lastBlockedUrl = finalUrl;
        throw new Error(`学习通拒绝请求（HTTP ${code}），请先在官方页面完成安全验证。`);
      }
      const bodyText = binary ? '' : String(res.body != null ? res.body : (res.bodyText || ''));
      if (!binary && this.looksLikeSecurityBlock(bodyText)) {
        this.lastBlockedUrl = finalUrl;
        throw new Error('学习通要求安全验证或限制访问，已停止自动请求。请在学习通官方页面完成验证。');
      }
      if (code === 0) throw new Error('连不上学习通：请检查网络连接。');
      if (code < 200 || code >= 400) throw new Error(`学习通服务器返回 HTTP ${code}，请稍后再试。`);
      return {
        statusCode: code,
        finalUrl,
        bodyText,
        bodyBase64: res.bodyBase64 || '',
        byteLength: Number(res.byteLength || 0),
        contentType: res.contentType || ''
      };
    }

    async getText(url, referer) {
      const out = await this.requestWithMeta(url, 'GET', '', referer || '',
        'text/html,application/xhtml+xml,application/json,text/plain,*/*', false, false);
      return out.bodyText;
    }

    async probeOnline(bypassCache) {
      if (!bypassCache && this.reachCachedAt > 0 && Date.now() - this.reachCachedAt < CX_REACH_CACHE_MS) {
        return this.reachCachedVal;
      }
      const form = 'type=0&notice_type=0&lastValue=&sort=0&folderUUID=&kw=&startTime=&endTime=&gKw=&gName=&year=&tag=&fidsCode=&filterSenderPuids=&filterTags=';
      let out;
      try {
        out = await this.requestWithMeta(NOTICE_LIST_URL, 'POST', form, NOTICE_REF_URL, 'application/json, text/plain, */*', false, true);
      } catch (err) {
        const res = this.isAuthError(err) ? false : undefined;
        this.reachCachedAt = Date.now();
        this.reachCachedVal = res;
        return res;
      }
      const landHost = hostOf(out.finalUrl);
      const trimmed = out.bodyText.trim();
      let result = undefined;
      if (/^passport\d*\./.test(landHost) || !trimmed || this.looksLikeLoginPage(trimmed)) {
        result = false;
      } else {
        try {
          const parsed = JSON.parse(trimmed);
          result = this.isJsonLoggedOut(parsed) ? false : true;
        } catch (_) {
          result = undefined;
        }
      }
      this.reachCachedAt = Date.now();
      this.reachCachedVal = result;
      return result;
    }

    async adoptWebViewSession() {
      if (this.operationBusy) throw new Error('已有学习通请求正在执行，请稍后重试。');
      this.lastBlockedUrl = '';
      this.busyUntil = 0;
      this.reachCachedAt = 0;
      this.reachCachedVal = undefined;
      if (!Bridge || !Bridge.hasChaoxingSession()) return false;
      this.operationBusy = true;
      try {
        const online = await this.probeOnline(true);
        if (online === true) {
          this.connected = true;
          return true;
        }
        let sawSecurityBlock = false;
        for (const portal of [PORTAL_BASES[1], PORTAL_BASES[0]]) {
          try {
            const ref = portal.includes('xuexitong.com') ? 'https://i.xuexitong.com/' : 'https://i.chaoxing.com/';
            const page = await this.getText(portal, ref);
            if (!this.looksLikeLoginPage(page)) {
              this.portalBase = portal;
              this.qrOrigin = portal === PORTAL_BASES[0] ? PASSPORT_ORIGINS[0] : PASSPORT_ORIGINS[1];
              this.connected = true;
              return true;
            }
          } catch (err) {
            if (this.isSecurityBlockError(err)) {
              sawSecurityBlock = true;
            }
          }
        }
        if (sawSecurityBlock) {
          this.connected = true;
          return true;
        }
        return false;
      } finally {
        this.operationBusy = false;
      }
    }

    isValidQrImageBase64(b64) {
      if (!b64 || b64.length < 16) return false;
      try {
        const bin = atob(b64.slice(0, 16));
        const b = [];
        for (let i = 0; i < bin.length; i++) b.push(bin.charCodeAt(i) & 0xff);
        const isPng = b.length >= 4 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4E && b[3] === 0x47;
        const isJpeg = b.length >= 3 && b[0] === 0xFF && b[1] === 0xD8 && b[2] === 0xFF;
        const isGif = b.length >= 3 && b[0] === 0x47 && b[1] === 0x49 && b[2] === 0x46;
        const isSvg = b.length >= 4 && b[0] === 0x3C && b[1] === 0x73 && b[2] === 0x76 && b[3] === 0x67;
        const isWebp = b.length >= 4 && b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46;
        return isPng || isJpeg || isGif || isSvg || isWebp;
      } catch (_) {
        return false;
      }
    }

    // ==================== 1. Official QR Login ====================
    async beginQrLogin() {
      if (this.operationBusy) throw new Error('已有学习通请求正在执行，请稍后重试。');
      this.operationBusy = true;
      this.disconnect();
      try {
        const attempts = [];
        let selectedOrigin = '', selectedPage = '', uuid = '', enc = '';
        for (const origin of PASSPORT_ORIGINS) {
          const refer = origin.includes('xuexitong.com') ? 'https://i.xuexitong.com/' : 'https://i.chaoxing.com/';
          for (const path of ['/login', '/mlogin']) {
            const url = queryUrl(origin + path, [['fid', '-1'], ['newversion', 'true'], ['refer', refer]]);
            try {
              const page = await this.getText(url, refer);
              const u = hiddenValue(page, 'uuid');
              const e = hiddenValue(page, 'enc');
              if (u && e) {
                selectedOrigin = origin;
                selectedPage = origin + path;
                uuid = u;
                enc = e;
                break;
              }
              if (page.includes('9010') || page.includes('验证码')) {
                throw new Error('学习通登录页面要求安全验证，已停止自动操作。');
              }
              attempts.push(origin + path + ' 未返回扫码参数');
            } catch (err) {
              if (this.isSecurityBlockError(err)) throw err;
              attempts.push(origin + path + ' 请求失败');
            }
          }
          if (uuid && enc) break;
        }
        if (!uuid || !enc) {
          throw new Error('学习通没有返回二维码挑战参数。' + attempts.slice(0, 3).join('；') + '。请改用「官方网页登录」或账号密码登录。');
        }
        const qrUrl = queryUrl(selectedOrigin + '/createqr', [['uuid', uuid], ['fid', '-1']]);
        const qrOut = await this.requestWithMeta(qrUrl, 'GET', '', selectedPage,
          'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8', true, false);
        if (!qrOut.bodyBase64 || qrOut.byteLength < 100) {
          throw new Error('学习通二维码图片数据异常，请刷新后重试。');
        }
        if (!this.isValidQrImageBase64(qrOut.bodyBase64)) {
          throw new Error('学习通二维码接口返回的不是图片，可能要求安全验证。请稍后重试，或改用「官方网页登录」。');
        }
        const mime = (qrOut.contentType && qrOut.contentType.includes('image/'))
          ? qrOut.contentType.split(';')[0].trim()
          : 'image/png';
        this.qrUuid = uuid;
        this.qrEnc = enc;
        this.qrOrigin = selectedOrigin;
        this.qrPageUrl = selectedPage;
        return `data:${mime};base64,${qrOut.bodyBase64}`;
      } finally {
        this.operationBusy = false;
      }
    }

    async pollQrLogin() {
      if (!this.qrUuid || !this.qrEnc) throw new Error('二维码会话已失效，请重新生成。');
      if (this.operationBusy) return { state: 'busy', message: '正在处理其他学习通请求，稍后自动重试扫码状态…' };
      this.operationBusy = true;
      try {
        const origins = [this.qrOrigin, ...PASSPORT_ORIGINS.filter((o) => o !== this.qrOrigin)];
        let payload = null, usedOrigin = this.qrOrigin;
        const failures = [];
        for (const origin of origins) {
          try {
            const out = await this.requestWithMeta(
              origin + '/getauthstatus', 'POST',
              encodeForm([['enc', this.qrEnc], ['uuid', this.qrUuid]]),
              this.qrPageUrl, 'application/json, text/javascript, */*; q=0.01', false, true
            );
            const parsed = this.parseJsonpOrJson(out.bodyText);
            const data = (parsed && typeof parsed.data === 'object' && parsed.data) ? parsed.data : parsed;
            if (data.status !== undefined || data.type !== undefined || parsed.status !== undefined || parsed.type !== undefined) {
              payload = parsed;
              usedOrigin = origin;
              break;
            }
            failures.push(origin + ' 返回格式不兼容');
          } catch (err) {
            if (this.isSecurityBlockError(err)) throw err;
            failures.push(origin + ' 查询失败');
          }
        }
        if (!payload) throw new Error('学习通扫码状态查询失败。' + failures.join('；'));
        const data = (payload.data && typeof payload.data === 'object') ? payload.data : payload;
        const rawStatus = data.status !== undefined ? data.status : (payload.status !== undefined ? payload.status : '');
        const stateType = String(data.type !== undefined ? data.type : (payload.type !== undefined ? payload.type : ''));
        const confirmed = rawStatus === true
          || String(rawStatus).toLowerCase() === 'true'
          || String(rawStatus) === '1'
          || String(rawStatus).toLowerCase() === 'success';
        if (confirmed) {
          let returned = String(data.url || payload.url || '');
          try { returned = decodeURIComponent(returned); } catch (_) {}
          const target = returned.startsWith('https://') ? returned
            : (returned.startsWith('//') ? 'https:' + returned : (usedOrigin + '/' + returned.replace(/^\//, '')));
          if (!isTrustedHost(hostOf(target))) throw new Error('扫码确认后的回跳地址不属于学习通域名，已阻止登录。');
          await this.getText(target, this.qrPageUrl);
          this.portalBase = hostOf(target).endsWith('.xuexitong.com') ? PORTAL_BASES[0] : PORTAL_BASES[1];
          const portalPage = await this.getText(this.portalBase, target);
          if (this.looksLikeLoginPage(portalPage)) throw new Error('扫码已确认，但门户没有建立有效登录态。请重新扫码。');
          this.connected = true;
          if (Bridge && Bridge.syncJarToWebView) Bridge.syncJarToWebView();
          this.qrUuid = '';
          this.qrEnc = '';
          return { state: 'confirmed', message: '学习通账号已连接，将读取当前账号可见的全部课程和任务。' };
        }
        if (stateType === '4') return { state: 'scanned', message: '已扫码，请在学习通 App 中确认登录。' };
        if (stateType === '6') return { state: 'cancelled', message: '扫码已取消，请重新生成二维码。' };
        if (stateType === '2') return { state: 'expired', message: '二维码已过期，请重新生成。' };
        return { state: 'waiting', message: '等待学习通 App 扫码…' };
      } finally {
        this.operationBusy = false;
      }
    }

    // ==================== 2. Password Login (AES-128-CBC) ====================
    encryptField(val) {
      if (!Bridge || !Bridge.encryptChaoxingField) {
        throw new Error('当前环境缺少原生加密支持，请改用「官方网页登录」。');
      }
      const out = Bridge.encryptChaoxingField(val);
      if (!out) throw new Error('登录参数加密失败');
      return out;
    }

    loginErrorMessage(serverMessage) {
      const message = trimText(serverMessage);
      if (!message) return '登录失败，请检查账号和密码后重试。';
      if (message === '密码错误' || message === '用户名或密码错误') return '手机号或密码错误';
      if (/验证码|验证|滑块|人机/.test(message)) {
        return '学习通要求完成安全验证，已停止自动登录。请改用「打开学习通官方登录页」完成验证。';
      }
      return message;
    }

    async loginByPassword(account, password) {
      const uname = trimText(account);
      if (!uname) throw new Error('请输入手机号/超星号');
      if (!password) throw new Error('请输入密码');
      if (this.operationBusy) throw new Error('已有学习通请求正在执行，请稍后重试。');
      this.operationBusy = true;
      this.disconnect();
      const failures = [];
      let lastMsg = '';
      try {
        for (const origin of PASSPORT_ORIGINS) {
          const referTarget = origin.includes('xuexitong.com') ? 'https://i.xuexitong.com/' : 'https://i.chaoxing.com/';
          const loginUrl = queryUrl(origin + '/mlogin', [['fid', '-1'], ['newversion', 'true'], ['refer', referTarget]]);
          try {
            const page = await this.getText(loginUrl, referTarget);
            if (this.looksLikeSecurityBlock(page)) {
              throw new Error('学习通要求安全验证或限制访问，已停止自动请求。请改用「官方网页登录」完成验证。');
            }
            const transfer = hiddenValue(page, 't') || 'true';
            const hiddenRefer = hiddenValue(page, 'refer');
            const referValue = hiddenRefer || encodeURIComponent(referTarget);
            const formUname = transfer === 'true' ? this.encryptField(uname) : uname;
            const formPassword = transfer === 'true' ? this.encryptField(password) : password;
            const out = await this.requestWithMeta(
              origin + '/fanyalogin', 'POST',
              encodeForm([
                ['fid', '-1'], ['uname', formUname], ['password', formPassword],
                ['refer', referValue], ['t', transfer], ['doubleFactorLogin', '0'],
                ['forbidotherlogin', '0'], ['independentId', '0'], ['independentNameId', '0']
              ]),
              loginUrl, 'application/json, text/javascript, */*; q=0.01', false, true
            );
            const payload = this.parseJsonpOrJson(out.bodyText);
            const accepted = payload.status === true || String(payload.status).toLowerCase() === 'true';
            if (accepted) {
              if (payload.containTwoFactorLogin === true || String(payload.containTwoFactorLogin).toLowerCase() === 'true') {
                throw new Error('该账号已开启二次验证，请改用「打开学习通官方登录页」完成验证。');
              }
              let returned = String(payload.url || '');
              try { returned = decodeURIComponent(returned); } catch (_) {}
              const target = returned.startsWith('https://') ? returned
                : (returned.startsWith('//') ? 'https:' + returned : origin + '/' + returned.replace(/^\//, ''));
              if (!isTrustedHost(hostOf(target))) throw new Error('登录回跳地址不属于学习通域名，已阻止登录。');
              await this.getText(target, loginUrl);
              this.portalBase = hostOf(target).endsWith('.xuexitong.com') ? PORTAL_BASES[0] : PORTAL_BASES[1];
              const portalPage = await this.getText(this.portalBase, target);
              if (this.looksLikeLoginPage(portalPage)) throw new Error('学习通已接受登录请求，但门户没有建立有效登录态，请改用官方登录页。');
              this.connected = true;
              if (Bridge && Bridge.syncJarToWebView) Bridge.syncJarToWebView();
              this.qrOrigin = origin;
              return '学习通账号已连接，将读取当前账号可见的全部课程和任务。';
            }
            if (payload.weakpwd === true || String(payload.weakpwd).toLowerCase() === 'true') {
              throw new Error('学习通提示当前密码为弱密码，请先在「打开学习通官方登录页」中完成验证或修改密码。');
            }
            const rawMsg = String(payload.msg2 || payload.msg || '').trim();
            lastMsg = this.loginErrorMessage(rawMsg);
            if (/账号|密码|用户名|冻结|锁定|禁用|频繁|安全验证/.test(lastMsg)) throw new Error(lastMsg);
            failures.push(lastMsg);
          } catch (err) {
            if (this.isSecurityBlockError(err) || /二次验证|已阻止登录|有效登录态|手机号或密码错误|请输入|滑块|安全验证/.test(err.message)) {
              throw err;
            }
            failures.push(err.message || '登录请求失败');
            lastMsg = err.message || lastMsg;
          }
        }
        if (lastMsg) throw new Error(lastMsg);
        throw new Error('学习通登录失败。' + failures.slice(0, 2).join('；') + '。请稍后重试或改用官方登录页。');
      } finally {
        this.operationBusy = false;
      }
    }

    // ==================== 3. SMS Login ====================
    async requestSmsCode(phone) {
      const uname = trimText(phone);
      if (!/^\d{11}$/.test(uname)) throw new Error('请输入 11 位手机号');
      if (this.operationBusy) throw new Error('已有学习通请求正在执行，请稍后重试。');
      this.operationBusy = true;
      this.disconnect();
      try {
        const origin = PASSPORT_ORIGINS[1];
        const loginPageUrl = queryUrl(origin + '/mlogin', [['fid', '-1'], ['newversion', 'true'], ['refer', 'https://i.chaoxing.com/'], ['loginType', '2']]);
        const loginPage = await this.getText(loginPageUrl, 'https://i.chaoxing.com/');
        if (this.looksLikeSecurityBlock(loginPage)) {
          throw new Error('学习通要求安全验证或限制访问，已停止自动请求。请改用「官方网页登录」完成验证。');
        }
        // 1) 短信上限检查：返回 "alert" 表示今日已达上限
        const limOut = await this.requestWithMeta(origin + '/num/booleanCode?key=' + encodeURIComponent(uname) + '&type=1', 'POST', '', loginPageUrl, '*/*', false, true);
        const limText = trimText(limOut.bodyText);
        if (limText === 'alert') throw new Error('发送失败，超出今日短信发送上限，请改用密码或官方登录页。');
        if (this.looksLikeSecurityBlock(limText)) {
          throw new Error('学习通要求安全验证或限制访问，已停止自动请求。请改用「官方网页登录」完成验证。');
        }
        // 2) 手机号存在性检查（对齐鸿蒙 ChaoxingService.ets:1108-1121）
        try {
          const existOut = await this.requestWithMeta(origin + '/isPhoneExist?phone=' + encodeURIComponent(uname), 'POST', '', loginPageUrl, '*/*', false, true);
          if (trimText(existOut.bodyText).toLowerCase() === 'false') {
            throw new Error('该手机号尚未注册学习通，请先注册或改用其他登录方式。');
          }
        } catch (err) {
          if (err && err.message && err.message.includes('尚未注册')) throw err;
        }
        // 3) 请求下发短信
        const sendUrl = queryUrl(origin + '/num/phonecode', [
          ['phone', uname], ['code', ''], ['type', '1'], ['needcode', 'true'],
          ['countrycode', '86'], ['validate', ''], ['fid', '-1']
        ]);
        const sendOut = await this.requestWithMeta(sendUrl, 'GET', '', loginPageUrl, 'application/json, text/javascript, */*; q=0.01', false, true);
        let payload;
        try {
          payload = this.parseJsonpOrJson(sendOut.bodyText);
        } catch (_) {
          throw new Error('学习通短信接口返回异常，请稍后重试。');
        }
        if (payload.result === true || String(payload.result).toLowerCase() === 'true') {
          return '验证码已发送，请注意查收短信。';
        }
        const msg = String(payload.msg || '');
        if (/验证串|验证|滑块/.test(msg)) {
          throw new Error('学习通要求先完成滑块安全验证才能发送短信。请改用「打开学习通官方登录页」，在官方页面内完成滑块后发送验证码并登录。');
        }
        throw new Error(msg || '验证码发送失败，请稍后重试。');
      } finally {
        this.operationBusy = false;
      }
    }

    async loginBySmsCode(phone, smsCode) {
      const uname = trimText(phone);
      const code = trimText(smsCode);
      if (!/^\d{11}$/.test(uname)) throw new Error('请输入 11 位手机号');
      if (!/^\d{6}$/.test(code)) throw new Error('请输入 6 位短信验证码');
      if (this.operationBusy) throw new Error('已有学习通请求正在执行，请稍后重试。');
      this.operationBusy = true;
      this.disconnect();
      try {
        const origin = PASSPORT_ORIGINS[1];
        const loginPageUrl = queryUrl(origin + '/mlogin', [['fid', '-1'], ['newversion', 'true'], ['refer', 'https://i.chaoxing.com/'], ['loginType', '2']]);
        const page = await this.getText(loginPageUrl, 'https://i.chaoxing.com/');
        if (this.looksLikeSecurityBlock(page)) {
          throw new Error('学习通要求安全验证或限制访问，已停止自动请求。请改用「官方网页登录」完成验证。');
        }
        const hiddenRefer = hiddenValue(page, 'refer') || encodeURIComponent('https://i.chaoxing.com/');
        const encryptedCode = this.encryptField(code);
        const out = await this.requestWithMeta(
          origin + '/fanyaloginbycode', 'POST',
          encodeForm([
            ['fid', '-1'], ['uname', uname], ['verCode', encodeURIComponent(encryptedCode)],
            ['refer', hiddenRefer], ['doubleFactorLogin', '0'], ['independentNameId', '0'], ['countrycode', '86']
          ]),
          loginPageUrl, 'application/json, text/javascript, */*; q=0.01', false, true
        );
        const payload = this.parseJsonpOrJson(out.bodyText);
        if (!(payload.status === true || String(payload.status).toLowerCase() === 'true')) {
          const rawMsg = String(payload.msg2 || payload.msg || '');
          if (/验证码|验证/.test(rawMsg)) throw new Error('短信验证码错误或已过期，请重新获取。');
          throw new Error(rawMsg || '验证码登录失败，请重试。');
        }
        if (payload.containTwoFactorLogin === true || String(payload.containTwoFactorLogin).toLowerCase() === 'true') {
          throw new Error('该账号已开启二次验证，请改用「打开学习通官方登录页」完成验证。');
        }
        let returned = String(payload.url || '');
        try { returned = decodeURIComponent(returned); } catch (_) {}
        const target = returned.startsWith('https://') ? returned
          : (returned.startsWith('//') ? 'https:' + returned : (origin + '/' + returned.replace(/^\//, '')));
        if (!isTrustedHost(hostOf(target))) throw new Error('登录回跳地址不属于学习通域名，已阻止登录。');
        await this.getText(target, loginPageUrl);
        this.portalBase = hostOf(target).endsWith('.xuexitong.com') ? PORTAL_BASES[0] : PORTAL_BASES[1];
        const portalPage = await this.getText(this.portalBase, target);
        if (this.looksLikeLoginPage(portalPage)) {
          throw new Error('学习通已接受登录请求，但门户没有建立有效登录态，请改用官方登录页。');
        }
        this.connected = true;
        if (Bridge && Bridge.syncJarToWebView) Bridge.syncJarToWebView();
        this.qrOrigin = origin;
        return '学习通账号已连接，将读取当前账号可见的全部课程和任务。';
      } finally {
        this.operationBusy = false;
      }
    }

    // ==================== Course & Task Parsers ====================
    detectSemester(text) {
      const m = String(text || '').match(/(20\d{2})\s*[-~至]\s*(20\d{2})\s*学年\s*(春|秋|第?一|第?二)?/);
      if (m) return m[0].replace(/\s+/g, '');
      const t = String(text || '').match(/(20\d{2})\s*年?\s*(春|秋)季?/);
      return t ? t[0].replace(/\s+/g, '') : '';
    }

    stableId(kind, courseKey, seed) {
      const source = `${kind}|${courseKey}|${seed}`;
      let hash = 2166136261;
      for (let i = 0; i < source.length; i++) {
        hash ^= source.charCodeAt(i);
        hash = Math.imul(hash, 16777619);
      }
      return 'cx-' + (hash >>> 0).toString(36);
    }

    makeTask(course, kind, title, status, dueAt, startAt, url, done, progress, note, seed) {
      const id = this.stableId(kind, course.courseKey, seed);
      const now = new Date().toISOString();
      return {
        id,
        title,
        course: course.name,
        type: taskTypeOfKind(kind),
        semester: course.semester || '',
        courseKey: course.courseKey || '',
        dueAt: dueAt || '',
        startAt: startAt || '',
        publishedAt: '',
        progress: progress || 0,
        done: !!done,
        note: note || '',
        source: 'chaoxing',
        sourceKind: kind,
        sourceId: id,
        sourceStatus: status || '',
        sourceUrl: url || '',
        webUrl: url || '',
        manualOverride: false,
        pinned: false,
        createdAt: now,
        updatedAt: now
      };
    }

    parseChaoxingDue(raw) {
      if (!raw) return '';
      let text = String(raw).trim();
      if (!(text.includes('开始') && !text.includes('结束') && !text.includes('截止'))) {
        for (const kw of ['结束时间', '截止时间', '结束', '截止']) {
          const at = text.indexOf(kw);
          if (at >= 0) { text = text.substring(at); break; }
        }
        const full = text.match(/(\d{4})-(\d{1,2})-(\d{1,2})[\sT]+(\d{1,2}):(\d{2})/);
        if (full) return beijingLocalIso(`${full[1]}-${full[2]}-${full[3]}`, `${full[4]}:${full[5]}`);
        const sh = nearestDeadline(text);
        if (sh) return sh;
      }
      if (raw.includes('剩余')) {
        const dM = raw.match(/(\d+)\s*天/);
        const hM = raw.match(/(\d+)\s*小时/);
        const mM = raw.match(/(\d+)\s*分/);
        const totalMin = (dM ? Number(dM[1]) * 1440 : 0) + (hM ? Number(hM[1]) * 60 : 0) + (mM ? Number(mM[1]) : 0);
        if (totalMin > 0) return toLocalIso(new Date(Date.now() + totalMin * 60000));
      }
      return '';
    }

    extractCoursesFromJson(payload) {
      const data = (payload && typeof payload.data === 'object' && payload.data) ? payload.data : {};
      const channels = payload.channelList || payload.channels || data.channelList || data.channels;
      if (!Array.isArray(channels)) return [];
      const result = [], seen = new Set();
      for (const ch of channels) {
        if (!ch || typeof ch !== 'object') continue;
        const src = (ch.content && typeof ch.content === 'object' && Object.keys(ch.content).length > 0) ? ch.content : ch;
        const cw = (src.course && typeof src.course === 'object') ? src.course : {};
        const course = (Array.isArray(cw.data) && cw.data.length > 0) ? cw.data[0] : cw;
        const courseid = String(course.id || src.courseId || src.courseid || '');
        const clazzid = String(src.id || src.classId || src.clazzid || ch.id || '');
        const cpi = String(src.cpi || ch.cpi || course.cpi || '');
        if (!courseid || !clazzid || !cpi) continue;
        const courseKey = `${courseid}:${clazzid}`;
        if (seen.has(courseKey)) continue;
        seen.add(courseKey);
        const name = htmlDecode(String(course.name || src.name || src.courseName || ch.name || '未命名课程'));
        const schoolId = String(course.belongSchoolId || src.belongSchoolId || src.fid || '');
        const semester = this.detectSemester(`${name} ${src.termName || ''} ${src.schoolYear || ''}`);
        result.push({ name, courseid, clazzid, cpi, schoolId, courseKey, semester });
      }
      return result;
    }

    courseNameFromHtml(page, anchorIndex) {
      const nameTagRe = /<(p|span|div|h1|h2|h3|h4|a)\b[^>]*class\s*=\s*(["'])[^"']*(?:course-name|courseName|course_name|course-title|courseTitle)[^"']*\2[^>]*>/gi;
      const lowerPage = page.toLowerCase();
      let bestName = '';
      let bestDistance = Infinity;
      let match;
      while ((match = nameTagRe.exec(page)) !== null) {
        const openingTag = match[0];
        const tagName = match[1].toLowerCase();
        let name = '';
        const titleM = openingTag.match(/\btitle\s*=\s*(["'])([\s\S]*?)\1/i);
        if (titleM && titleM[2]) {
          name = stripHtml(titleM[2]).trim();
        } else {
          const contentStart = match.index + openingTag.length;
          const closeStart = lowerPage.indexOf(`</${tagName}`, contentStart);
          if (closeStart > contentStart) {
            name = stripHtml(page.substring(contentStart, closeStart)).trim();
          }
        }
        if (name) {
          const dist = Math.abs(match.index - anchorIndex);
          if (dist < bestDistance) {
            bestDistance = dist;
            bestName = name.slice(0, 160);
          }
        }
      }
      return bestName || '未命名课程';
    }

    schoolIdFromPage(page, anchorIndex) {
      const snippet = page.substring(Math.max(0, anchorIndex - 1200), Math.min(page.length, anchorIndex + 1200));
      const fromSnippet = queryValue(snippet, ['fid', 'belongSchoolId', 'schoolId']);
      if (/^\d{1,16}$/.test(fromSnippet)) return fromSnippet;
      const hiddenFid = hiddenValue(page, 'fid');
      if (/^\d{1,16}$/.test(hiddenFid)) return hiddenFid;
      const meta = page.match(/["'](?:belongSchoolId|schoolId|fid)["']?\s*[:=]\s*["']?(\d{1,16})["']?/i);
      return meta ? meta[1] : '';
    }

    extractCoursesFromScriptData(page) {
      const result = [], seen = new Set();
      const objRe = /\{[^{}]{0,1500}?\}/g;
      const field = (chunk, aliases) => {
        for (const alias of aliases) {
          const m = chunk.match(new RegExp(`["']?${alias}["']?\\s*[:=]\\s*(?:"([^"]*)"|'([^']*)'|(\\d+))`, 'i'));
          if (m) {
            const v = (m[1] || m[2] || m[3] || '').trim();
            if (v) return v;
          }
        }
        return '';
      };
      let m;
      while ((m = objRe.exec(page)) !== null) {
        const chunk = m[0];
        if (!/courseid|courseId|course_id/i.test(chunk) || !/clazzid|classId|classid/i.test(chunk)) continue;
        const courseid = field(chunk, ['courseid', 'courseId', 'course_id']);
        const clazzid = field(chunk, ['clazzid', 'classId', 'classid', 'class_id']);
        const cpi = field(chunk, ['cpi', 'courseCpi', 'course_cpi']);
        if (!/^\d{1,16}$/.test(courseid) || !/^\d{1,16}$/.test(clazzid) || !cpi) continue;
        const courseKey = `${courseid}:${clazzid}`;
        if (seen.has(courseKey)) continue;
        seen.add(courseKey);
        const name = field(chunk, ['name', 'courseName', 'course_name', 'title']);
        const schoolId = field(chunk, ['belongSchoolId', 'schoolId', 'fid']);
        result.push({
          name: name ? htmlDecode(name).slice(0, 160) : '未命名课程',
          courseid, clazzid, cpi, schoolId, courseKey,
          semester: this.detectSemester(chunk)
        });
      }
      return result;
    }

    extractCoursesFromHtml(page) {
      const result = [], seen = new Set();
      this.lastCourseCandidates = 0;
      const addLink = (rawLink, anchorIndex) => {
        const candidateText = htmlDecode(rawLink).replace(/\\\//g, '/').replace(/\\u0026/gi, '&').replace(/\\x26/gi, '&');
        if (/(?:courseid|courseId)\s*=/i.test(candidateText)
          && /(?:clazzid|classid|classId)\s*=/i.test(candidateText) && /cpi\s*=/i.test(candidateText)) {
          this.lastCourseCandidates++;
        }
        let link = candidateText;
        try { link = decodeURIComponent(link); } catch (_) {}
        const courseid = queryValue(link, ['courseid', 'courseId', 'course_id']);
        const clazzid = queryValue(link, ['clazzid', 'classId', 'classid', 'clazzId', 'class_id']);
        const cpi = queryValue(link, ['cpi', 'courseCpi', 'course_cpi']);
        if (!/^\d{1,16}$/.test(courseid) || !/^\d{1,16}$/.test(clazzid) || !cpi) return;
        const courseKey = `${courseid}:${clazzid}`;
        if (seen.has(courseKey)) return;
        seen.add(courseKey);
        const name = this.courseNameFromHtml(page, anchorIndex);
        const schoolId = this.schoolIdFromPage(page, anchorIndex);
        const snippet = page.substring(Math.max(0, anchorIndex - 900), Math.min(page.length, anchorIndex + 2600));
        result.push({ name, courseid, clazzid, cpi, schoolId, courseKey, semester: this.detectSemester(stripHtml(snippet)) });
      };
      const attrRe = /(?:href|data-href|data-url|data-course-url|onclick)\s*=\s*(["'])([\s\S]*?)\1/gi;
      let m;
      while ((m = attrRe.exec(page)) !== null) addLink(m[2], m.index);
      const scriptLinkRe = /(?:https?:\/\/[^"'<>\s]+|\/?[^"'<>\s]*(?:stucoursemiddle|courseid|courseId)[^"'<>\s]*)/gi;
      while ((m = scriptLinkRe.exec(page)) !== null) addLink(m[0], m.index);
      const embedded = this.extractCoursesFromScriptData(page);
      for (const c of embedded) {
        if (!seen.has(c.courseKey)) { seen.add(c.courseKey); result.push(c); }
      }
      return result;
    }

    resolveRedirect(baseUrl, location) {
      let target = trimText(location);
      if (!target) return '';
      if (target.startsWith('//')) target = 'https:' + target;
      else if (target.startsWith('/')) target = 'https://' + hostOf(baseUrl) + target;
      else if (!/^https?:\/\//i.test(target)) {
        const om = baseUrl.match(/^(https?:\/\/[^/]+)/i);
        const pm = baseUrl.match(/^https?:\/\/[^/?#]+([^?#]*)/i);
        const bp = pm && pm[1] ? pm[1] : '/';
        target = (om ? om[1] : '') + bp.substring(0, bp.lastIndexOf('/') + 1) + target;
      }
      if (!isTrustedHost(hostOf(target))) return '';
      if (target.startsWith('http://')) target = 'https://' + target.substring(7);
      return target.startsWith('https://') ? target : '';
    }

    async followScriptRedirect(baseUrl, raw) {
      if (!raw || raw.length > 2000) return '';
      let target = '';
      const sm = raw.match(/location(?:\.href)?\s*=\s*['"]([^'"]+)['"]|location\.replace\(\s*['"]([^'"]+)['"]\s*\)/i);
      if (sm) target = sm[1] || sm[2] || '';
      if (!target) {
        const mm = raw.match(/http-equiv\s*=\s*["']refresh["'][^>]*content\s*=\s*["'][^"']*url=([^"'>\s]+)/i);
        if (mm) target = mm[1];
      }
      const resolved = this.resolveRedirect(baseUrl, htmlDecode(target));
      if (!resolved || resolved === baseUrl) return '';
      try {
        return await this.getText(resolved, baseUrl);
      } catch (err) {
        if (this.isSecurityBlockError(err)) throw err;
        return '';
      }
    }

    responseSnippet(raw) {
      const plain = stripHtml(raw).replace(/\s+/g, ' ').trim();
      return plain ? plain.substring(0, 80) : '响应为空';
    }

    async fetchCourses() {
      let courses = [];
      let sawAuth = false;
      let primaryDiag = '课程主接口未返回可识别数据';
      for (const apiHost of this.mirrorHosts('mooc1-api.chaoxing.com')) {
        const url = queryUrl(`https://${apiHost}/mycourse/backclazzdata`, [['view', 'json'], ['rss', '1']]);
        try {
          let out = await this.requestWithMeta(url, 'GET', '', COURSE_REF_URL, 'application/json, text/plain, */*', false, false);
          let raw = out.bodyText;
          if (!raw.trim()) {
            await sleep(900);
            out = await this.requestWithMeta(url, 'GET', '', COURSE_REF_URL, 'application/json, text/plain, */*', false, false);
            raw = out.bodyText;
          }
          primaryDiag = `${apiHost} 主接口 HTTP ${out.statusCode}，响应 ${raw.length} 字符`;
          if (!raw.trim()) { primaryDiag += '，响应为空（平台排队或限流）'; continue; }
          if (/^passport\d*\./.test(hostOf(out.finalUrl)) || this.looksLikeLoginPage(raw)) {
            sawAuth = true;
            primaryDiag += `，疑似登录页（${this.responseSnippet(raw)}）`;
            continue;
          }
          if (raw.length <= 2000 && !/^\s*[[{]/.test(raw)) {
            const followed = await this.followScriptRedirect(url, raw);
            if (followed) raw = followed;
          }
          const trimmed = raw.trim();
          if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
            const payload = JSON.parse(trimmed);
            if (this.isJsonLoggedOut(payload)) { sawAuth = true; primaryDiag += '，接口返回未登录'; continue; }
            courses = this.extractCoursesFromJson(payload);
            if (courses.length > 0) return courses;
            primaryDiag += `，识别课程 0 门`;
          } else {
            courses = this.extractCoursesFromHtml(trimmed);
            if (courses.length > 0) return courses;
          }
        } catch (err) {
          if (this.isSecurityBlockError(err)) throw err;
          primaryDiag = `主接口请求失败：${String(err.message || '').slice(0, 90)}`;
        }
      }

      let legacyDiag = '旧版课程接口未返回';
      for (const legacyHost of this.mirrorHosts('mooc2-ans.chaoxing.com')) {
        const url = queryUrl(`https://${legacyHost}/mooc2-ans/visit/courselistdata`, [['courseType', '1'], ['courseTeacherid', '0'], ['courseOrderBy', '0']]);
        try {
          let page = await this.getText(url, this.portalBase);
          legacyDiag = `${legacyHost} 旧版接口响应 ${page.length} 字符`;
          if (page.length <= 2000 && !page.includes('courseid') && !page.includes('courseId')) {
            const followed = await this.followScriptRedirect(url, page);
            if (followed) page = followed;
          }
          if (this.looksLikeLoginPage(page)) { sawAuth = true; continue; }
          courses = this.extractCoursesFromHtml(page);
          if (courses.length > 0) return courses;
        } catch (err) {
          if (this.isSecurityBlockError(err)) throw err;
          legacyDiag = `旧版接口失败：${String(err.message || '').slice(0, 90)}`;
        }
      }

      if (sawAuth) {
        const alive = await this.probeOnline(true);
        if (alive === false) throw new Error('学习通登录态已失效，请重新连接学习通后再同步。');
      }
      throw new Error(`学习通账号没有读取到课程列表。${primaryDiag}；${legacyDiag}。请稍后重试或检查登录状态。`);
    }

    async fetchCourseMeta(course) {
      const url = queryUrl(COURSE_PAGE_URL, [
        ['courseid', course.courseid], ['clazzid', course.clazzid],
        ['cpi', course.cpi], ['ismooc2', '1'], ['v', '2']
      ]);
      const out = await this.requestWithMeta(url, 'GET', '', COURSE_REF_URL, 'text/html,application/xhtml+xml,*/*', false, false);
      if (/^passport\d*\./.test(hostOf(out.finalUrl)) || this.looksLikeLoginPage(out.bodyText)) {
        throw new Error(`课程「${course.name}」跳到登录页，登录态可能已失效。`);
      }
      const page = out.bodyText;
      const stuM = out.finalUrl.match(/[?&]enc=([0-9a-fA-F]{32})/i);
      const stuenc = stuM ? stuM[1] : hiddenValue(page, 'enc');
      let workEnc = hiddenValue(page, 'workEnc');
      if (!workEnc) {
        const wm = page.match(/id=["']workEnc["'][^>]*value=["']([0-9a-fA-F]{32})["']/i);
        if (wm) workEnc = wm[1];
      }
      const openc = hiddenValue(page, 'openc');
      return { page, stuenc, workEnc, openc, referer: out.finalUrl || url };
    }

    async fetchHomework(course, meta, detailLimit) {
      const maxDetails = typeof detailLimit === 'number' ? detailLimit : MAX_DETAIL_LOOKUPS_SMART;
      if (!meta.workEnc || !meta.stuenc) {
        throw new Error(`课程「${course.name}」缺少 stuenc/workEnc`);
      }
      const pairs = [
        ['courseId', course.courseid], ['classId', course.clazzid], ['cpi', course.cpi],
        ['ut', 's'], ['t', String(Date.now())], ['stuenc', meta.stuenc], ['enc', meta.workEnc]
      ];
      if (meta.openc) pairs.push(['openc', meta.openc]);
      const url = queryUrl(WORK_LIST_URL, pairs);
      const out = await this.requestWithMeta(url, 'GET', '', meta.referer, 'text/html,application/xhtml+xml,*/*', false, false);
      const html = out.bodyText;
      if (/^passport\d*\./.test(hostOf(out.finalUrl)) || this.looksLikeLoginPage(html)) {
        throw new Error(`课程「${course.name}」作业页跳到登录页`);
      }
      if (/没有此页面访问权限|无权限的操作|无效的用户/.test(html)) {
        throw new Error(`课程「${course.name}」作业页校验失败`);
      }

      const items = [];
      let detailLookups = 0;
      const liRe = /<li\b[\s\S]*?<\/li>/gi;
      let m;
      while ((m = liRe.exec(html)) !== null) {
        const li = m[0];
        if (!li.includes('goTask(this)') && !li.includes('aria-label=') && !li.includes('right-content')) continue;
        const dataM = li.match(/\bdata\s*=\s*(["'])(.*?)\1/i);
        const ariaM = li.match(/\baria-label\s*=\s*(["'])(.*?)\1/i);
        let title = '', status = '';
        if (ariaM) {
          const lab = htmlDecode(ariaM[2]).trim();
          const cut = lab.lastIndexOf(';');
          title = (cut >= 0 ? lab.substring(0, cut) : lab).trim();
          status = cut >= 0 ? lab.substring(cut + 1).trim() : '';
        }
        if (!title) {
          const tm = li.match(/<p\s+class=["'][^"']*overHidden2[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
          if (tm) title = stripHtml(tm[1]);
        }
        if (!status) {
          const sm = li.match(/<p\s+class=["'][^"']*status[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
          if (sm) status = stripHtml(sm[1]);
        }
        if (!title) continue;

        const detailUrl = dataM ? normalizeTrustedUrl(dataM[2], 'https://mooc1.chaoxing.com') : '';
        let resolvedStatus = status;
        let done = isWorkDone(resolvedStatus);
        const timeM = li.match(/<(?:div|p|span)\s+class=["'][^"']*time[^"']*["'][^>]*>([\s\S]*?)<\/(?:div|p|span)>/i);
        let dueAt = this.parseChaoxingDue(timeM ? stripHtml(timeM[1]) : stripHtml(li));

        if (detailUrl && detailLookups < maxDetails && (!dueAt || !resolvedStatus)) {
          detailLookups++;
          try {
            const dHtml = await this.getText(detailUrl, url);
            if (!dueAt) dueAt = this.parseChaoxingDue(stripHtml(dHtml));
            const facts = parseLinkedTaskPage(dHtml, 'homework');
            if (facts.known) {
              resolvedStatus = facts.status || resolvedStatus;
              done = facts.done || isWorkDone(resolvedStatus);
            }
          } catch (err) {
            if (this.isSecurityBlockError(err)) throw err;
          }
        }
        items.push(this.makeTask(
          course, 'homework', title, resolvedStatus, dueAt, '',
          detailUrl || url, done, done ? 100 : 0,
          `学习通状态：${resolvedStatus || (done ? '已完成' : '未完成')}`,
          detailUrl || title
        ));
      }
      if (items.length === 0 && (html.includes('right-content') || html.includes('aria-label='))
        && !/暂无作业|没有作业|还没有作业/.test(stripHtml(html))) {
        throw new Error(`课程「${course.name}」作业列表有条目但没解析出来，已保留旧记录。`);
      }
      return items;
    }

    async fetchCourseExams(course, meta) {
      if (!meta.stuenc) throw new Error(`课程「${course.name}」没给考试入口（stuenc 缺失），本门考试未读到。`);
      const url = queryUrl(EXAM_COURSE_LIST_URL, [
        ['courseid', course.courseid], ['clazzid', course.clazzid],
        ['cpi', course.cpi], ['ut', 's'], ['t', String(Date.now())], ['stuenc', meta.stuenc]
      ]);
      const out = await this.requestWithMeta(url, 'GET', '', meta.referer, 'text/html,application/xhtml+xml,*/*', false, false);
      const html = out.bodyText;
      if (/^passport\d*\./.test(hostOf(out.finalUrl)) || this.looksLikeLoginPage(html)) {
        throw new Error(`课程「${course.name}」考试页跳到登录页`);
      }
      if (html.includes('无权限的操作') || html.includes('无效的用户')) {
        throw new Error(`课程「${course.name}」考试列表被拒。`);
      }
      if (html.includes('这次操作没成功，重试一次')) {
        throw new Error(`课程「${course.name}」考试列表这次没成功，已保留旧记录。`);
      }
      const items = [];
      const liRe = /<li\b[\s\S]*?<\/li>/gi;
      let m;
      while ((m = liRe.exec(html)) !== null) {
        const li = m[0];
        if (!li.includes('aria-label=') && !li.includes('right-content') && !li.includes('overHidden2')) continue;
        const dataM = li.match(/\bdata\s*=\s*(["'])(.*?)\1/i);
        const ariaM = li.match(/\baria-label\s*=\s*(["'])(.*?)\1/i);
        let title = '', status = '';
        if (ariaM) {
          const lab = htmlDecode(ariaM[2]).trim();
          const cut = lab.lastIndexOf(';');
          title = (cut >= 0 ? lab.substring(0, cut) : lab).trim();
          status = cut >= 0 ? lab.substring(cut + 1).trim() : '';
        }
        if (!title) {
          const tm = li.match(/<p\s+class=["'][^"']*overHidden2[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
          if (tm) title = stripHtml(tm[1]);
        }
        if (!status) {
          const sm = li.match(/<p\s+class=["'][^"']*status[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
          if (sm) status = stripHtml(sm[1]);
        }
        if (!title) continue;
        const detailUrl = dataM ? normalizeTrustedUrl(dataM[2], 'https://mooc1.chaoxing.com') : '';
        const done = isExamDone(status);
        const timeM = li.match(/<(?:div|p|span)\s+class=["'][^"']*time[^"']*["'][^>]*>([\s\S]*?)<\/(?:div|p|span)>/i);
        const timeRaw = timeM ? stripHtml(timeM[1]) : stripHtml(li);
        const dueAt = this.parseChaoxingDue(timeRaw);
        const startM = timeRaw.match(/开始[时间：:\s]*(\d{4}-\d{1,2}-\d{1,2})[\sT]+(\d{1,2}:\d{2})/)
          || timeRaw.match(/(\d{4}-\d{1,2}-\d{1,2})[\sT]+(\d{1,2}:\d{2})\s*至/);
        const startAt = startM ? beijingLocalIso(startM[1], startM[2]) : '';
        items.push(this.makeTask(
          course, 'exam', title, status, dueAt, startAt, detailUrl || url,
          done, done ? 100 : 0,
          `课程考试｜状态：${status}${timeRaw ? '｜' + timeRaw.substring(0, 60) : ''}`,
          detailUrl || title
        ));
      }
      return items;
    }

    async fetchCourseActivities(course, discussBudget) {
      if (!course.schoolId) {
        throw new Error(`课程「${course.name}」缺少学校编号，活动列表未读到。`);
      }
      const url = queryUrl(ACTIVE_LIST_URL, [
        ['fid', course.schoolId], ['courseId', course.courseid], ['classId', course.clazzid],
        ['showNotStartedActive', '0'], ['_', String(Date.now())]
      ]);
      const referer = queryUrl(COURSE_PAGE_URL, [['courseid', course.courseid], ['clazzid', course.clazzid], ['cpi', course.cpi]]);
      const out = await this.requestWithMeta(url, 'GET', '', referer, 'application/json, text/plain, */*', false, true);
      const trimmed = out.bodyText.trim();
      if (!trimmed) throw new Error(`课程「${course.name}」活动列表响应为空。`);
      if (trimmed[0] !== '{' && trimmed[0] !== '[') {
        if (this.looksLikeLoginPage(trimmed) || /^passport\d*\./.test(hostOf(out.finalUrl))) {
          throw new Error(`课程「${course.name}」活动列表跳到登录页。`);
        }
        throw new Error(`课程「${course.name}」活动列表返回了无法识别的内容。`);
      }
      let payload;
      try {
        payload = JSON.parse(trimmed);
      } catch (_) {
        throw new Error(`课程「${course.name}」活动列表 JSON 无法解析。`);
      }
      if (this.isJsonLoggedOut(payload)) throw new Error(`课程「${course.name}」活动列表返回未登录状态。`);
      if (!(payload.result === 1 || payload.result === '1' || payload.result === true)) {
        throw new Error(String(payload.errorMsg || payload.msg || '活动列表返回失败'));
      }
      const list = (payload.data && Array.isArray(payload.data.activeList)) ? payload.data.activeList : [];
      const items = [];
      for (const act of list) {
        if (!act || typeof act !== 'object') continue;
        const title = trimText(act.nameOne || act.name || '');
        if (!title) continue;
        const activeType = trimText(act.activeType).replace(/\.0$/, '');
        const kind = kindOfActiveType(activeType);
        if (kind === 'other' || kind === 'work') continue;
        const statusCode = trimText(act.status);
        const statusText = trimText(act.nameTwo || '');
        let state = statusCode === '1' ? 'live' : (statusCode === '2' ? 'ended' : 'pending');
        if ((kind === 'quiz' || kind === 'work') && bucketWorkStatus(statusText) === 'done') state = 'done';
        const aid = trimText(act.id);
        let pageUrl = '';
        if (act.content) {
          try {
            const cObj = typeof act.content === 'string' ? JSON.parse(act.content) : act.content;
            if (cObj && cObj.stuUrl) pageUrl = absChaoxingUrl(cObj.stuUrl);
          } catch (_) {}
        }
        if (!pageUrl) {
          const p = activePagePath(activeType);
          if (p && aid) {
            pageUrl = `https://mobilelearn.chaoxing.com${p}?courseId=${encodeURIComponent(course.courseid)}&classId=${encodeURIComponent(course.clazzid)}&activeId=${encodeURIComponent(aid)}&fid=${encodeURIComponent(course.schoolId)}`;
            if (p.includes('stu_reply_discuss')) {
              if (course.cpi) pageUrl += `&cpi=${encodeURIComponent(course.cpi)}`;
              pageUrl += '&showOnScreenShare=true';
            }
          }
        }
        if (kind === 'topic' && activeType === '5' && !pageUrl && discussBudget[0] < CX_DISCUSS_LOOKUP_LIMIT) {
          discussBudget[0]++;
          try {
            const dOut = await this.requestWithMeta(queryUrl(DISCUSS_INFO_URL, [['activeId', aid]]), 'GET', '', 'https://mooc1.chaoxing.com/', 'application/json, text/plain, */*', false, true);
            const dTrim = dOut.bodyText.trim();
            if (dTrim.startsWith('{')) {
              const dJson = JSON.parse(dTrim);
              if (dJson && (dJson.result === 1 || dJson.result === '1' || dJson.result === true) && dJson.data && dJson.data.uuid) {
                let dom = trimText(dJson.data.groupwebDomain || 'https://groupweb.chaoxing.com').replace(/\/+$/, '');
                if (dom.startsWith('http://')) dom = 'https://' + dom.substring(7);
                if (!dom.startsWith('https://')) dom = 'https://' + dom;
                pageUrl = `${dom}/course/topicDiscuss/info?uuid=${encodeURIComponent(dJson.data.uuid)}`
                  + `&activeId=${encodeURIComponent(dJson.data.activeId || aid)}`
                  + `&startTime=${encodeURIComponent(dJson.data.startTime || '')}`
                  + `&timeLong=${encodeURIComponent(dJson.data.timeLong || '')}`
                  + `&activeStatus=${encodeURIComponent(dJson.data.activeStatus || '')}`
                  + `&courseId=${encodeURIComponent(course.courseid)}`;
              }
            }
          } catch (err) {
            if (this.isSecurityBlockError(err)) throw err;
          }
        }
        const signed = kind === 'sign' ? signState(statusText) : -1;
        let done = state === 'done' || state === 'ended';
        if (kind === 'sign') done = signed === 1;
        if (kind === 'topic' && state !== 'ended') done = false;
        const showStatus = statusText || (state === 'live' ? '进行中' : (state === 'ended' ? '已结束' : '未开始'));
        const kName = kindNameOfActiveType(activeType);
        items.push(this.makeTask(
          course, sourceKindOfActive(kind), htmlDecode(title), showStatus,
          kind === 'notice' ? '' : isoFromUnixSec(msToUnixSec(act.endTime)),
          isoFromUnixSec(msToUnixSec(act.startTime)),
          pageUrl, done, done ? 100 : 0,
          kind === 'sign' ? `学习通${kName}（只读，不代签）｜${showStatus}` : `学习通${kName}｜${showStatus}`,
          'active-' + (aid || title)
        ));
      }
      return items;
    }

    async fetchChapter(course, page) {
      const url = queryUrl(CHAPTER_URL, [
        ['courseid', course.courseid], ['clazzid', course.clazzid], ['cpi', course.cpi],
        ['enc', hiddenValue(page, 'enc')], ['openc', hiddenValue(page, 'openc')],
        ['fromMiddle', '1'], ['ut', 's'], ['t', String(Date.now())]
      ]);
      const html = await this.getText(url, COURSE_PAGE_URL);
      if (html.includes('没有此页面访问权限')) {
        throw new Error(`课程「${course.name}」章节页面无读取权限，无法确认进度。`);
      }
      const m = html.match(/已完成任务点:\s*<span[^>]*>\s*(\d+)\s*<\/span>\s*\/\s*(\d+)/i);
      if (!m) {
        if (/暂无章节任务点|暂无任务点|没有任务点|未开放章节|暂无章节/.test(stripHtml(html))) {
          return null;
        }
        throw new Error(`课程「${course.name}」章节进度格式无法识别，已保留旧记录。`);
      }
      const completed = Number(m[1]), total = Number(m[2]);
      const progress = total > 0 ? Math.round((completed / total) * 100) : 100;
      return this.makeTask(
        course, 'chapter', `章节任务点（${completed}/${total}）`,
        `已完成 ${completed}/${total} 个任务点`, '', '', url,
        progress >= 100, progress,
        '学习通章节任务进度汇总；此项是课程总进度，不是单个作业。', 'course-overview'
      );
    }

    async fetchAccountExams() {
      let page = '', examListUrl = '', examDiag = '';
      for (const h of this.mirrorHosts('mooc1-api.chaoxing.com')) {
        const u = `https://${h}/exam-ans/exam/test/examcode/examlist`;
        try {
          const candidate = await this.getText(u, this.portalBase);
          if (this.looksLikeLoginPage(candidate)) { examDiag += `${h} 返回登录页壳；`; continue; }
          page = candidate; examListUrl = u; break;
        } catch (err) {
          if (this.isSecurityBlockError(err)) throw err;
          examDiag += `${h} 请求失败；`;
        }
      }
      if (!page) throw new Error(`考试列表读取失败。${examDiag}`);
      const tasks = [];
      const rowRe = /<tr[^>]*class=["'][^"']*dataTr[^"']*["'][^>]*>([\s\S]*?)<\/tr>/gi;
      const linkPatterns = [
        /(?:href\s*=\s*|location\.href\s*=\s*["']?)["']?(\/[^"'\s>]+|https?:\/\/[^"'\s>]+)["']?/i,
        /(?:window\.open|location\.assign|location\.replace)\s*\(\s*["']([^"']+)["']/i,
        /["'](\/exam-ans\/[^"'\s]+)["']/i,
        /["'](https?:\/\/[^"'\s]*exam-ans[^"'\s]*)["']/i
      ];
      let rm, rowCount = 0;
      while ((rm = rowRe.exec(page)) !== null) {
        rowCount++;
        const rowHtml = rm[0];
        let examUrl = '';
        for (const pat of linkPatterns) {
          const lm = rowHtml.match(pat);
          if (lm && lm[1]) {
            const cand = normalizeTrustedUrl(lm[1], 'https://mooc1-api.chaoxing.com');
            if (cand) { examUrl = cand; break; }
          }
        }
        if (!examUrl) examUrl = examListUrl;
        const cells = [];
        const tdRe = /<td[^>]*>([\s\S]*?)<\/td>/gi;
        let cm;
        while ((cm = tdRe.exec(rm[1])) !== null) cells.push(stripHtml(cm[1]));
        if (cells.length >= 6 && cells[1]) {
          const name = cells[1], period = cells[2] || '', status = cells[5] || cells[4] || '考试状态待确认';
          const done = isExamDone(status);
          const dm = period.match(/(\d{4}-\d{2}-\d{2})\s+(\d{1,2}:\d{2})(?:\s*至\s*(\d{4}-\d{2}-\d{2})\s+(\d{1,2}:\d{2}))?/);
          let startAt = '', dueAt = '';
          if (dm) {
            startAt = beijingLocalIso(dm[1], dm[2]);
            if (dm[3] && dm[4]) dueAt = beijingLocalIso(dm[3], dm[4]);
            else {
              const durM = (cells[3] || '').match(/(\d+)\s*分钟/);
              const sm = Date.parse(startAt);
              if (Number.isFinite(sm)) dueAt = toLocalIso(new Date(sm + (durM ? Number(durM[1]) * 60000 : 0)));
            }
          } else {
            const dateOnly = period.match(/(\d{4}-\d{2}-\d{2})/);
            if (dateOnly) startAt = dateOnly[1];
          }
          tasks.push(this.makeTask(
            { name: '学习通考试', courseKey: 'exam', semester: this.detectSemester(period) },
            'exam', name, status, dueAt, startAt, examUrl, done, done ? 100 : 0,
            `考试时间：${period}；状态：${status}`, `${name}|${period}`
          ));
        }
      }
      if (rowCount === 0 && !/暂无考试|没有考试|暂时没有考试|当前没有考试|暂无考试安排/.test(stripHtml(page))) {
        throw new Error('考试列表格式无法确认，已保留旧考试记录。');
      }
      if (rowCount > 0 && tasks.length === 0) {
        throw new Error('考试列表存在记录但字段结构无法识别，已保留旧考试记录。');
      }
      return tasks;
    }

    noticeUrlOf(rec) {
      let atts = null;
      if (typeof rec.attachment === 'string' && rec.attachment) {
        try { const p = JSON.parse(rec.attachment); if (Array.isArray(p)) atts = p; } catch (_) {}
      } else if (Array.isArray(rec.attachment)) atts = rec.attachment;
      if (atts) {
        for (const it of atts) {
          if (!it || typeof it !== 'object') continue;
          for (const k of Object.keys(it)) {
            if (it[k] && it[k].url) {
              const u = absChaoxingUrl(it[k].url);
              if (u) return u;
            }
          }
        }
      }
      for (const k of ['url', 'linkUrl', 'link', 'jumpUrl', 'jumpLink', 'targetUrl', 'href']) {
        const u = absChaoxingUrl(rec[k]);
        if (u) return u;
      }
      const c = String(rec.content || rec.body || '');
      if (!c) return '';
      const hm = c.match(/href\s*=\s*["']([^"']+)["']/i);
      if (hm && hm[1]) {
        const u = absChaoxingUrl(hm[1]);
        if (u) return u;
      }
      const stripped = c.replace(/<[^>]*>/g, ' ');
      const bare = /(?:https?:)?\/\/[^\s"'<>()]+/gi;
      let bm;
      while ((bm = bare.exec(stripped)) !== null) {
        const found = absChaoxingUrl(bm[0]);
        if (found) return found;
      }
      return '';
    }

    noticeTimeSec(raw) {
      const s = trimText(raw);
      if (!s) return 0;
      if (/^\d+$/.test(s)) return msToUnixSec(s);
      const m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})[ T](\d{1,2}):(\d{2})/);
      if (m) {
        const ms = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), 0).getTime();
        return Number.isFinite(ms) ? Math.floor(ms / 1000) : 0;
      }
      const parsed = Date.parse(s);
      return Number.isFinite(parsed) ? Math.floor(parsed / 1000) : 0;
    }

    async fetchNotices(maxPages) {
      const pageLimit = typeof maxPages === 'number' ? maxPages : CX_NOTICE_PAGE_LIMIT_SMART;
      const collected = [], seen = new Set();
      let lastValue = '';
      for (let page = 0; page < pageLimit; page++) {
        const form = 'type=0&notice_type=0&lastValue=' + encodeURIComponent(lastValue) +
          '&sort=0&folderUUID=&kw=&startTime=&endTime=&gKw=&gName=&year=&tag=&fidsCode=&filterSenderPuids=&filterTags=';
        const out = await this.requestWithMeta(NOTICE_LIST_URL, 'POST', form, NOTICE_REF_URL, 'application/json, text/plain, */*', false, true);
        if (/^passport\d*\./.test(hostOf(out.finalUrl)) || this.looksLikeLoginPage(out.bodyText)) {
          throw new Error('学习通收件箱跳到登录页。');
        }
        const trimmed = out.bodyText.trim();
        if (!trimmed || (trimmed[0] !== '{' && trimmed[0] !== '[')) {
          throw new Error('学习通收件箱返回了无法识别的内容。');
        }
        const payload = JSON.parse(trimmed);
        if (this.isJsonLoggedOut(payload)) throw new Error('学习通收件箱返回未登录状态。');
        const noticesObj = payload.notices || {};
        const list = Array.isArray(noticesObj.list) ? noticesObj.list : (Array.isArray(payload.list) ? payload.list : []);
        for (const it of list) {
          if (!it || typeof it !== 'object') continue;
          const id = String(it.id || it.noticeId || it.nid || it.idCode || '');
          const title = plainText(it.title || it.subject || '', 80) || '（无标题）';
          const atRaw = String(it.completeTime || it.createTime || it.sendTime || it.time || '');
          const at = this.noticeTimeSec(atRaw);
          const key = id || `${title}|${at}`;
          if (seen.has(key)) continue;
          seen.add(key);
          collected.push({
            id,
            title,
            content: plainText(it.content || it.body || '', 400),
            sender: plainText(it.createrName || it.senderName || it.createName || it.sender || '', 30),
            at,
            url: this.noticeUrlOf(it),
            unread: String(it.isread === undefined ? '1' : it.isread) === '0'
          });
          if (collected.length >= pageLimit * 20) return collected;
        }
        lastValue = String(noticesObj.lastGetId || payload.lastGetId || '');
        if (noticesObj.lastPage === true || payload.lastPage === true || !lastValue || list.length === 0) break;
      }
      return collected;
    }

    harvestNoticeTasks(notices, existing) {
      const harvested = [], seenUrls = new Set(), seenRefs = new Set();
      for (const t of existing) {
        [t.sourceUrl, t.webUrl].forEach((u) => {
          if (u) { seenUrls.add(u); const r = taskRefIdOfUrl(u); if (r) seenRefs.add(r); }
        });
      }
      for (const n of notices) {
        if (!n.url) continue;
        const kind = mailKindOfUrl(n.url);
        const ref = taskRefIdOfUrl(n.url);
        if (!kind || seenUrls.has(n.url) || (ref && seenRefs.has(ref))) continue;
        seenUrls.add(n.url);
        if (ref) seenRefs.add(ref);
        const facts = parseNoticeFacts(n.title, n.content);
        const cid = queryValue(n.url, ['courseId', 'courseid']);
        const clz = queryValue(n.url, ['classId', 'clazzid', 'clazzId']);
        const startRaw = facts.examStartText || facts.startText;
        const endRaw = facts.examEndText || facts.endText;
        const hint = facts.hintStatus || '待核对';
        const done = kind === 'exam' ? isExamDone(hint) : isWorkDone(hint);
        const id = this.stableId(kind, 'mail', n.url);
        const now = new Date().toISOString();
        harvested.push({
          id,
          title: facts.workName || n.title,
          course: facts.course || '消息',
          type: taskTypeOfKind(kind),
          semester: '',
          courseKey: cid && clz ? `${cid}:${clz}` : '',
          dueAt: endRaw ? this.parseChaoxingDue(endRaw) : '',
          startAt: startRaw ? this.parseChaoxingDue(startRaw) : '',
          publishedAt: isoFromUnixSec(n.at),
          progress: done ? 100 : 0,
          done,
          note: n.content || '来自学习通收件箱',
          source: 'chaoxing',
          sourceKind: kind,
          sourceId: id,
          sourceStatus: hint,
          sourceUrl: n.url,
          webUrl: n.url,
          manualOverride: false,
          pinned: false,
          createdAt: now,
          updatedAt: now
        });
        if (harvested.length >= 40) break;
      }
      return harvested;
    }

    async enrichLinkedTasks(tasks, maxLookups) {
      const cap = typeof maxLookups === 'number' ? maxLookups : 0;
      if (cap <= 0) return;
      let lookups = 0;
      for (const t of tasks) {
        const url = t.webUrl || t.sourceUrl;
        if (!url || !['homework', 'exam', 'quiz'].includes(t.sourceKind)) continue;
        const fromMail = !t.courseKey || t.sourceStatus === '待核对' || t.note.includes('课程名称') || t.note.includes('试卷名称');
        if (!fromMail && (t.done || (t.sourceStatus && t.sourceStatus !== '待核对'))) continue;
        if (lookups >= cap) break;
        lookups++;
        try {
          const html = await this.getText(url, 'https://notice.chaoxing.com/');
          const facts = parseLinkedTaskPage(html, t.sourceKind);
          if (facts.known) {
            t.sourceStatus = facts.status;
            t.done = facts.done;
            t.progress = facts.done ? 100 : 0;
            if (facts.score && !t.note.includes(facts.score)) t.note = `成绩：${facts.score}\n${t.note}`;
            t.updatedAt = new Date().toISOString();
          }
        } catch (err) {
          if (this.isSecurityBlockError(err)) throw err;
        }
        await sleep(420);
      }
    }

    dropCoveredMailTasks(tasks) {
      return tasks.filter((t) => {
        const mailLike = t.note.includes('课程名称') || t.note.includes('试卷名称') || t.sourceStatus === '待核对' || t.course === '消息';
        if (!mailLike) return true;
        const ref = taskRefIdOfUrl(t.webUrl || t.sourceUrl);
        for (const o of tasks) {
          if (o.id === t.id) continue;
          const oMail = o.note.includes('课程名称') || o.note.includes('试卷名称') || o.course === '消息';
          if (oMail) continue;
          const oRef = taskRefIdOfUrl(o.webUrl || o.sourceUrl);
          if (ref && oRef && ref === oRef) return false;
          if (t.courseKey && o.courseKey === t.courseKey && o.sourceKind === t.sourceKind &&
            (o.title.includes(t.title) || t.title.includes(o.title))) return false;
        }
        return true;
      });
    }

    // ==================== Full Sync Orchestrator ====================
    async syncTasks(prevRest, forceDeep, onProgress) {
      if (!this.connected) throw new Error('请先连接学习通账号。');
      if (this.operationBusy) throw new Error('学习通正在处理其他请求，请稍后重试。');
      const restMap = Object.assign({}, prevRest || {});
      if (this.isBusyCoolingDown()) {
        const remMin = Math.max(1, Math.ceil((this.busyUntil - Date.now()) / 60000));
        return {
          tasks: [], courseCount: 0, readCourses: 0, skippedCourses: 0, notices: [], rest: restMap,
          blocked: true, complete: false, busyUntil: this.busyUntil, authExpired: false, scannedCourseKeys: [],
          errors: [`学习通处于限流冷静期，请约 ${remMin} 分钟后再试（已保留本地原有任务）。`]
        };
      }

      this.operationBusy = true;
      const nowSec = Math.floor(Date.now() / 1000);
      let blocked = false, authExpired = false, blockedMsg = '';
      let readCourses = 0, skippedCourses = 0, consecutiveAuthFails = 0;
      const allTasks = [], seenIds = new Set(), seenExamTitles = new Set(), scannedKeys = [], errors = [];
      let courses = [], notices = [];
      const discussBudget = [0];

      const notify = (msg) => { if (typeof onProgress === 'function') onProgress(msg); };
      const appendTask = (t) => {
        if (!t || seenIds.has(t.id)) return;
        seenIds.add(t.id);
        if (t.sourceKind === 'exam') seenExamTitles.add(t.title.trim().toLowerCase());
        allTasks.push(t);
      };

      try {
        notify('正在读取课程列表…');
        try {
          courses = await this.fetchCourses();
        } catch (err) {
          if (this.isSecurityBlockError(err)) {
            return { tasks: [], courseCount: 0, readCourses: 0, skippedCourses: 0, notices: [], rest: restMap, blocked: true, complete: false, busyUntil: this.busyUntil, authExpired: false, scannedCourseKeys: [], errors: [err.message] };
          }
          if (this.isAuthError(err)) {
            return { tasks: [], courseCount: 0, readCourses: 0, skippedCourses: 0, notices: [], rest: restMap, blocked: false, complete: false, busyUntil: this.busyUntil, authExpired: true, scannedCourseKeys: [], errors: [err.message] };
          }
          throw err;
        }

        // Option B: Aggregate-first order (account exams + limited inbox notices BEFORE per-course scan)
        notify('正在汇总考试列表…');
        try {
          const accExams = await this.fetchAccountExams();
          for (const ex of accExams) {
            if (!seenExamTitles.has(ex.title.trim().toLowerCase())) appendTask(ex);
          }
        } catch (err) {
          if (this.isSecurityBlockError(err)) { blocked = true; blockedMsg = err.message; }
        }

        if (!blocked && !authExpired) {
          notify('正在读取收件箱通知…');
          try {
            notices = await this.fetchNotices(forceDeep ? CX_NOTICE_PAGE_LIMIT_DEEP : CX_NOTICE_PAGE_LIMIT_SMART);
          } catch (err) {
            if (this.isSecurityBlockError(err)) { blocked = true; blockedMsg = err.message; }
            else errors.push('收件箱：' + (err.message || '读取失败'));
          }
        }

        for (let i = 0; i < courses.length; i++) {
          if (blocked || authExpired) break;
          const course = courses[i];
          const prev = restMap[course.courseKey] || emptyRestRecord();
          const mailOk = mailAlive(notices, course.courseid, course.name, nowSec);
          const tier = (!forceDeep && prev.cold && !mailOk) ? 'act' : 'deep';
          if (tier === 'act' && !forceDeep && prev.act && nowSec - prev.lastAt < CX_ACT_PROBE_GAP_SEC) {
            skippedCourses++;
            continue;
          }

          notify(`正在同步 (${i + 1}/${courses.length}) ${course.name}`);

          if (tier === 'act') {
            let actOk = true, actCount = 0;
            const times = [];
            try {
              const acts = await this.fetchCourseActivities(course, discussBudget);
              consecutiveAuthFails = 0;
              actCount = acts.length;
              acts.forEach((a) => {
                appendTask(a);
                const d = Date.parse(a.dueAt || a.startAt || '');
                if (Number.isFinite(d)) times.push(Math.floor(d / 1000));
              });
            } catch (err) {
              if (this.isSecurityBlockError(err)) { blocked = true; blockedMsg = err.message; break; }
              if (this.isAuthError(err)) {
                consecutiveAuthFails++;
                errors.push(`${course.name} 活动：${(err.message || '未登录').slice(0, 80)}`);
                if (consecutiveAuthFails >= CX_AUTH_STREAK_LIMIT) {
                  const alive = await this.probeOnline(true);
                  if (alive === false) { authExpired = true; errors.unshift('经在线核验，学习通登录态已失效，请重新连接。'); break; }
                  consecutiveAuthFails = 0;
                }
                continue;
              }
              actOk = false;
              errors.push(`${course.name} 活动：${(err.message || '活动读取失败').slice(0, 80)}`);
            }
            const nr = restNext(prev, actOk, actOk && actCount === 0, nowSec, times.length ? Math.max(...times) : 0);
            nr.act = true; nr.cold = prev.cold;
            restMap[course.courseKey] = nr;
            if (i < courses.length - 1) await sleep(CX_COURSE_GAP_MS + Math.floor(Math.random() * CX_COURSE_JITTER_MS));
            continue;
          }

          let meta;
          try {
            meta = await this.fetchCourseMeta(course);
            consecutiveAuthFails = 0;
          } catch (err) {
            if (this.isSecurityBlockError(err)) { blocked = true; blockedMsg = err.message; break; }
            if (this.isAuthError(err)) {
              consecutiveAuthFails++;
              if (consecutiveAuthFails >= CX_AUTH_STREAK_LIMIT) {
                const alive = await this.probeOnline(true);
                if (alive === false) { authExpired = true; errors.unshift('经在线核验，学习通登录态已失效，请重新连接。'); break; }
                consecutiveAuthFails = 0;
              }
            }
            errors.push(`${course.name}：${(err.message || '课程页失败').slice(0, 60)}`);
            continue;
          }

          let hwOk = true, exOk = true, actOk = true, chOk = true;
          let hwCnt = 0, exCnt = 0, actCnt = 0;
          const times = [];
          const pushTime = (t) => {
            const ms = Date.parse(t.dueAt || t.startAt || '');
            if (Number.isFinite(ms)) times.push(Math.floor(ms / 1000));
          };

          try {
            const hws = await this.fetchHomework(course, meta, forceDeep ? MAX_DETAIL_LOOKUPS_DEEP : MAX_DETAIL_LOOKUPS_SMART);
            hwCnt = hws.length;
            hws.forEach((x) => { appendTask(x); pushTime(x); });
          } catch (err) {
            if (this.isSecurityBlockError(err)) { blocked = true; blockedMsg = err.message; break; }
            hwOk = false; errors.push(`${course.name}作业：${err.message.slice(0, 60)}`);
          }

          if (!blocked) {
            try {
              const exs = await this.fetchCourseExams(course, meta);
              exCnt = exs.length;
              exs.forEach((x) => { appendTask(x); pushTime(x); });
            } catch (err) {
              if (this.isSecurityBlockError(err)) { blocked = true; blockedMsg = err.message; break; }
              exOk = false;
            }
          }

          if (!blocked) {
            try {
              const acts = await this.fetchCourseActivities(course, discussBudget);
              actCnt = acts.length;
              acts.forEach((x) => { appendTask(x); pushTime(x); });
            } catch (err) {
              if (this.isSecurityBlockError(err)) { blocked = true; blockedMsg = err.message; break; }
              actOk = false;
            }
          }

          if (!blocked) {
            try {
              const ch = await this.fetchChapter(course, meta.page);
              if (ch) appendTask(ch);
            } catch (err) {
              if (this.isSecurityBlockError(err)) { blocked = true; blockedMsg = err.message; break; }
              chOk = false;
            }
          }

          const okAll = hwOk && exOk && actOk && chOk;
          if (okAll) { readCourses++; scannedKeys.push(course.courseKey); }
          restMap[course.courseKey] = restNext(prev, okAll, okAll && hwCnt === 0 && exCnt === 0 && actCnt === 0, nowSec, times.length ? Math.max(...times) : 0);

          if (i < courses.length - 1 && !blocked) {
            await sleep(CX_COURSE_GAP_MS + Math.floor(Math.random() * CX_COURSE_JITTER_MS));
          }
        }

        const harvested = this.harvestNoticeTasks(notices, allTasks);
        harvested.forEach(appendTask);

        if (!blocked && !authExpired && forceDeep) {
          notify('正在核对任务状态与成绩…');
          try {
            await this.enrichLinkedTasks(allTasks, 4);
          } catch (err) {
            if (this.isSecurityBlockError(err)) { blocked = true; blockedMsg = err.message; }
          }
        }

        const finalTasks = this.dropCoveredMailTasks(allTasks);
        if (blocked) {
          errors.unshift(`${blockedMsg}（已保留已读取的 ${finalTasks.length} 条任务）`);
        } else if (!authExpired && errors.length === 0) {
          this.lastBlockedUrl = '';
          this.busyUntil = 0;
        }

        return {
          tasks: finalTasks,
          courseCount: courses.length,
          readCourses,
          skippedCourses,
          notices,
          rest: restMap,
          blocked,
          busyUntil: this.busyUntil,
          authExpired,
          complete: !blocked && !authExpired && errors.length === 0 && courses.length > 0,
          scannedCourseKeys: scannedKeys,
          errors
        };
      } finally {
        this.operationBusy = false;
      }
    }
  }

  // ==================== Smart Merge & Task Utilities (from TaskLogic.ets) ====================
  function ignoredKeysForTask(t) {
    const keys = [t.id];
    if (t.sourceUrl) keys.push('url:' + t.sourceUrl.trim());
    keys.push(`record:${t.sourceKind || ''}:${t.courseKey || ''}:${(t.title || '').trim().toLowerCase()}:${t.startAt || ''}:${t.dueAt || ''}`);
    return keys;
  }

  function mergeChaoxingTasks(current, incoming, ignoredIds, complete, scannedKeys) {
    const ignored = new Set(ignoredIds || []);
    const isIgnored = (t) => ignoredKeysForTask(t).some((k) => ignored.has(k));
    const byId = new Map();
    const byUrl = new Map();
    const byKeyTitle = new Map();
    current.forEach((t) => {
      byId.set(t.id, t);
      const u = t.webUrl || t.sourceUrl;
      if (u && !/examlist|exam-list|\/work\/list/i.test(u)) byUrl.set(u, t);
      if (t.source === 'chaoxing') byKeyTitle.set(`${t.sourceKind}|${t.courseKey}|${(t.title || '').trim()}`, t);
    });

    const matchedIds = new Set();
    const mergedIncoming = [];
    let newlyAddedCount = 0;

    for (const inc of incoming) {
      if (isIgnored(inc)) continue;
      const u = inc.webUrl || inc.sourceUrl;
      const old = byId.get(inc.id) || (u ? byUrl.get(u) : null) || byKeyTitle.get(`${inc.sourceKind}|${inc.courseKey}|${(inc.title || '').trim()}`);
      if (old) {
        matchedIds.add(old.id);
        if (old.manualOverride) {
          // Align with HarmonyOS TaskLogic.ets: keep all user-edited fields & customSkin, only backfill empty URL
          const oldUrl = old.webUrl || old.sourceUrl || '';
          const newUrl = inc.webUrl || inc.sourceUrl || '';
          mergedIncoming.push(Object.assign({}, old, (!oldUrl && newUrl) ? {
            sourceUrl: newUrl,
            webUrl: newUrl,
            updatedAt: inc.updatedAt
          } : {}));
        } else {
          const done = inc.done || isPlatformDone(inc.sourceKind, inc.sourceStatus);
          mergedIncoming.push(Object.assign({}, inc, {
            id: old.id,
            pinned: !!old.pinned,
            customSkin: old.customSkin || '',
            manualOverride: false,
            done,
            progress: inc.sourceKind === 'chapter' ? inc.progress : (done ? 100 : 0),
            createdAt: old.createdAt || inc.createdAt
          }));
        }
      } else {
        newlyAddedCount++;
        const done = inc.done || isPlatformDone(inc.sourceKind, inc.sourceStatus);
        mergedIncoming.push(Object.assign({}, inc, { done, progress: done ? 100 : inc.progress }));
      }
    }

    const keptOld = [];
    for (const old of current) {
      if (matchedIds.has(old.id)) continue;
      if (old.source !== 'chaoxing' || old.manualOverride) {
        keptOld.push(old);
        continue;
      }
      if (complete && Array.isArray(scannedKeys)) {
        const isExam = old.sourceKind === 'exam' || old.type === '考试';
        if (!isExam && old.courseKey && !scannedKeys.includes(old.courseKey)) {
          keptOld.push(old);
        }
      } else {
        keptOld.push(old);
      }
    }

    return { tasks: keptOld.concat(mergedIncoming), newlyAddedCount };
  }

  function taskFactText(task) {
    const note = String((task && task.note) || '');
    if (!note) return '';
    const facts = parseNoticeFacts('', note);
    const parts = [];
    if (facts.workName && !(task.title || '').includes(facts.workName)) parts.push(facts.workName);
    if (facts.duration) parts.push(facts.duration);
    if (parts.length === 0 && !note.includes('学习通状态') && !note.includes('来自学习通收件箱')) {
      const c = note.replace(/\s+/g, ' ').trim();
      parts.push(c.length > 64 ? c.slice(0, 64) + '…' : c);
    }
    return parts.join(' · ');
  }

  function fallbackChaoxingUrl(task) {
    if (task.webUrl && absChaoxingUrl(task.webUrl)) return absChaoxingUrl(task.webUrl);
    if (task.sourceUrl && absChaoxingUrl(task.sourceUrl)) return absChaoxingUrl(task.sourceUrl);
    if (task.sourceKind === 'exam' || task.type === '考试') {
      return 'https://mooc1-api.chaoxing.com/exam-ans/exam/test/examcode/examlist';
    }
    const parts = String(task.courseKey || '').split(':');
    if (parts.length >= 2 && parts[0] && parts[1]) {
      return `https://mooc1.chaoxing.com/visit/stucoursemiddle?courseid=${parts[0]}&clazzid=${parts[1]}&ismooc2=1&v=2`;
    }
    return 'https://i.chaoxing.com/base';
  }

  window.ChaoxingEngine = new ChaoxingEngine();
  window.ChaoxingParse = {
    extractScoreLabel,
    isPlatformDone,
    mergeChaoxingTasks,
    ignoredKeysForTask,
    taskFactText,
    fallbackChaoxingUrl
  };
})();
