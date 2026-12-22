/**
 * Pure Domain Task, Skin & Filter Counts Engine (v5.0)
 * - 6 Iridescent Pastel Skins (晨曦金 / 冰川蓝 / 青柠绿 / 樱桃粉 / 星云紫 / 琥珀桃) with smart anti-collision
 * - Unified quickFilter counts for both Card Deck & List Catalog (single-handed Status Menu linkage)
 */
(function () {
  'use strict';

  const TASK_TYPES = ['作业', '考试', '章节学习', '测验', '讨论', '签到', '通知', '其他'];
  const LEAD_OPTIONS = [15, 30, 60, 120, 180];

  const SKINS = [
    { key: 'gold',   name: '晨曦金', swatch: 'linear-gradient(135deg, #FFF5CC, #F7C272)' },
    { key: 'sky',    name: '冰川蓝', swatch: 'linear-gradient(135deg, #E8F2FF, #8DC0FC)' },
    { key: 'mint',   name: '青柠绿', swatch: 'linear-gradient(135deg, #E2FAEC, #DCE89A)' },
    { key: 'rose',   name: '樱桃粉', swatch: 'linear-gradient(135deg, #FFEBF1, #F79A92)' },
    { key: 'violet', name: '星云紫', swatch: 'linear-gradient(135deg, #EFEAFF, #A5B8FC)' },
    { key: 'amber',  name: '琥珀桃', swatch: 'linear-gradient(135deg, #FFF0E0, #F8A67C)' },
  ];
  const SKIN_KEYS = SKINS.map((s) => s.key);

  function newId() {
    return Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 7);
  }

  function pad2(n) {
    return n < 10 ? '0' + n : String(n);
  }

  function todayKey(date) {
    const d = date || new Date();
    return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
  }

  function parseDueMs(val) {
    if (!val) return NaN;
    if (/^\d{4}-\d{2}-\d{2}$/.test(val)) {
      const p = val.split('-');
      return new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]), 23, 59, 0, 0).getTime();
    }
    const ms = Date.parse(val);
    return Number.isFinite(ms) ? ms : NaN;
  }

  function isTaskDone(t) {
    if (!t) return false;
    if (t.done || Number(t.progress) >= 100) return true;
    if (!t.manualOverride && t.source === 'chaoxing' && window.ChaoxingParse) {
      return window.ChaoxingParse.isPlatformDone(t.sourceKind, t.sourceStatus);
    }
    return false;
  }

  function taskKindKey(t) {
    if (t.sourceKind && ['homework', 'exam', 'chapter', 'quiz', 'topic', 'sign', 'notice'].includes(t.sourceKind)) {
      return t.sourceKind;
    }
    const map = { '作业': 'homework', '考试': 'exam', '章节学习': 'chapter', '测验': 'quiz', '讨论': 'topic', '签到': 'sign', '通知': 'notice' };
    return map[t.type] || 'other';
  }

  function kindLabel(t) {
    const map = { homework: '作业', exam: '考试', quiz: '练习', sign: '签到', topic: '讨论', notice: '通知', chapter: '章节', other: '其他' };
    return map[taskKindKey(t)] || (t && t.type) || '其他';
  }

  function taskScoreText(t) {
    if (!t || !window.ChaoxingParse) return '';
    return window.ChaoxingParse.extractScoreLabel(t.sourceStatus || '') || window.ChaoxingParse.extractScoreLabel(t.note || '');
  }

  function fromMail(t) {
    return !!(t && (t.course === '消息' || (t.note || '').includes('收件箱') || (t.note || '').includes('课程名称') ||
      (t.note || '').includes('试卷名称') || t.sourceStatus === '待核对'));
  }

  function dueTone(t, now) {
    if (isTaskDone(t)) return 0;
    const ms = parseDueMs(t.dueAt);
    if (!Number.isFinite(ms)) return 0;
    const diff = ms - (now || Date.now());
    if (diff < 0) return 2;
    if (diff <= 24 * 3600 * 1000) return 1;
    return 0;
  }

  function formatDateTime(ms) {
    const d = new Date(ms);
    return `${d.getMonth() + 1}/${d.getDate()} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
  }

  function formatFullDateTime(ms) {
    const d = new Date(ms);
    return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
  }

  function countdownText(t, now) {
    const ms = parseDueMs(t.dueAt);
    if (!Number.isFinite(ms)) return '';
    const diff = ms - (now || Date.now());
    const absMin = Math.round(Math.abs(diff) / 60000);
    if (diff < 0) {
      if (absMin < 60) return `已逾期 ${absMin} 分钟`;
      const h = Math.floor(absMin / 60);
      return h < 24 ? `已逾期 ${h} 小时` : `已逾期 ${Math.floor(h / 24)} 天`;
    }
    if (absMin < 60) return `剩 ${Math.max(1, absMin)} 分钟`;
    const h = Math.floor(absMin / 60);
    if (h < 24) return `剩 ${h} 小时`;
    const days = Math.floor(h / 24), remH = h % 24;
    return remH > 0 ? `剩 ${days} 天 ${remH} 时` : `剩 ${days} 天`;
  }

  function passesSettingsVisibility(t, settings) {
    if (!settings) return true;
    if (t.source === 'chaoxing') {
      const k = taskKindKey(t);
      if (k === 'homework' && !settings.showChaoxingHomework) return false;
      if (k === 'exam' && !settings.showChaoxingExam) return false;
      if (k === 'chapter' && !settings.showChaoxingChapter) return false;
      if (k === 'quiz' && !settings.showChaoxingQuiz) return false;
      if (k === 'topic' && !settings.showChaoxingTopic) return false;
      if (k === 'sign' && !settings.showChaoxingSign) return false;
      if (k === 'notice' && !settings.showChaoxingNotice) return false;
    }
    if (settings.dateRangeEnabled) {
      const ms = parseDueMs(t.dueAt || t.startAt);
      if (Number.isFinite(ms)) {
        if (settings.dateStart) {
          const st = Date.parse(settings.dateStart + 'T00:00:00');
          if (Number.isFinite(st) && ms < st) return false;
        }
        if (settings.dateEnd) {
          const ed = Date.parse(settings.dateEnd + 'T23:59:59');
          if (Number.isFinite(ed) && ms > ed) return false;
        }
      }
    }
    return true;
  }

  function matchesQuickFilter(t, quickFilter, nowMs) {
    if (!quickFilter || quickFilter === 'all') return true;
    const now = nowMs || Date.now();
    const todayEnd = new Date(now);
    todayEnd.setHours(23, 59, 59, 999);
    const ms = parseDueMs(t.dueAt);
    if (quickFilter === 'today') return !isTaskDone(t) && Number.isFinite(ms) && ms >= now && ms <= todayEnd.getTime();
    if (quickFilter === 'soon') return !isTaskDone(t) && Number.isFinite(ms) && ms >= now && ms - now <= 48 * 3600 * 1000;
    if (quickFilter === 'exam') return taskKindKey(t) === 'exam';
    if (quickFilter === 'overdue') return dueTone(t, now) === 2;
    if (quickFilter === 'pinned') return !!t.pinned && !isTaskDone(t);
    return true;
  }

  function computeFilterCounts(tasks, settings, nowMs) {
    const now = nowMs || Date.now();
    const scoped = (tasks || []).filter((t) => passesSettingsVisibility(t, settings));
    const counts = { all: 0, today: 0, soon: 0, exam: 0, overdue: 0, pinned: 0, archived: 0 };
    scoped.forEach((t) => {
      if (isTaskDone(t)) {
        counts.archived++;
        if (taskKindKey(t) === 'exam') counts.exam++;
        return;
      }
      counts.all++;
      if (matchesQuickFilter(t, 'today', now)) counts.today++;
      if (matchesQuickFilter(t, 'soon', now)) counts.soon++;
      if (taskKindKey(t) === 'exam') counts.exam++;
      if (dueTone(t, now) === 2) counts.overdue++;
      if (t.pinned) counts.pinned++;
    });
    return counts;
  }

  function computeStats(tasks, nowMs) {
    const now = nowMs || Date.now();
    const todayEnd = new Date(now);
    todayEnd.setHours(23, 59, 59, 999);
    let total = 0, done = 0, overdue = 0, soon = 0, today = 0, progSum = 0;
    (tasks || []).forEach((t) => {
      total++;
      const d = isTaskDone(t);
      progSum += d ? 100 : Math.min(100, Math.max(0, Number(t.progress) || 0));
      if (d) {
        done++;
      } else {
        const ms = parseDueMs(t.dueAt);
        if (Number.isFinite(ms)) {
          if (ms < now) overdue++;
          else if (ms <= todayEnd.getTime()) today++;
          if (ms >= now && ms - now <= 48 * 3600 * 1000) soon++;
        }
      }
    });
    const todo = total - done;
    return {
      total, todo, done, overdue, soon, today,
      rate: total > 0 ? Math.round((done / total) * 100) : 0,
      progress: total > 0 ? Math.round(progSum / total) : 0
    };
  }

  function computeDailyLog(tasks, dateKey, nowMs) {
    const s = computeStats(tasks, nowMs);
    return { date: dateKey, total: s.total, done: s.done, unfinished: s.todo, progress: s.progress };
  }

  function buildWeekBars(logs, nowMs) {
    const now = nowMs || Date.now();
    const labels = ['日', '一', '二', '三', '四', '五', '六'];
    const todayStr = todayKey(new Date(now));
    const bars = [];
    for (let offset = 6; offset >= 0; offset--) {
      const dt = new Date(now - offset * 86400000);
      const key = todayKey(dt);
      const entry = logs && logs[key];
      bars.push({
        key,
        label: labels[dt.getDay()],
        shortDate: `${dt.getMonth() + 1}/${dt.getDate()}`,
        progress: entry ? Math.min(100, Math.max(0, Number(entry.progress) || 0)) : 0,
        done: entry ? (Number(entry.done) || 0) : 0,
        total: entry ? (Number(entry.total) || 0) : 0,
        isToday: key === todayStr
      });
    }
    return bars;
  }

  function computeStreakDays(logs, nowMs) {
    if (!logs) return 0;
    const now = nowMs || Date.now();
    let streak = 0;
    for (let offset = 0; offset < 90; offset++) {
      const key = todayKey(new Date(now - offset * 86400000));
      const entry = logs[key];
      if (entry && (entry.done > 0 || entry.progress >= 50)) {
        streak++;
      } else if (offset === 0) {
        continue;
      } else {
        break;
      }
    }
    return streak;
  }

  function buildCategoryBreakdown(tasks) {
    const order = [
      { key: 'homework', label: '作业', color: '#5DA6FA' },
      { key: 'exam', label: '考试', color: '#9D8AF8' },
      { key: 'chapter', label: '章节', color: '#43C984' },
      { key: 'quiz', label: '练习', color: '#F59E56' },
      { key: 'topic', label: '讨论', color: '#F0BC4D' },
      { key: 'sign', label: '签到', color: '#F27874' },
      { key: 'notice', label: '通知', color: '#7B8498' },
      { key: 'other', label: '其他', color: '#9AA3B5' }
    ];
    const map = {};
    order.forEach((o) => (map[o.key] = { key: o.key, label: o.label, color: o.color, total: 0, done: 0 }));
    (tasks || []).forEach((t) => {
      const k = taskKindKey(t);
      const b = map[k] || map.other;
      b.total++;
      if (isTaskDone(t)) b.done++;
    });
    return order.map((o) => map[o.key]).filter((x) => x.total > 0);
  }

  function getDeckTasks(tasks, settings, quickFilter) {
    const now = Date.now();
    return (tasks || [])
      .filter((t) => passesSettingsVisibility(t, settings) && !isTaskDone(t) && matchesQuickFilter(t, quickFilter || 'all', now))
      .sort((a, b) => {
        if (!!a.pinned !== !!b.pinned) return a.pinned ? -1 : 1;
        const ma = parseDueMs(a.dueAt), mb = parseDueMs(b.dueAt);
        if (Number.isFinite(ma) && Number.isFinite(mb)) return ma - mb;
        if (Number.isFinite(ma)) return -1;
        if (Number.isFinite(mb)) return 1;
        return (b.updatedAt || '').localeCompare(a.updatedAt || '');
      });
  }

  function filterAndSortTasks(tasks, opts) {
    const now = opts.nowMs || Date.now();
    const q = (opts.searchText || '').trim().toLowerCase();

    const list = (tasks || []).filter((t) => {
      if (!passesSettingsVisibility(t, opts.settings)) return false;
      if (opts.semester && opts.semester !== 'all' && (t.semester || '') !== opts.semester) return false;
      if (q && !`${t.title} ${t.course} ${t.type} ${t.note} ${t.semester || ''} ${t.sourceStatus || ''}`.toLowerCase().includes(q)) return false;
      if (opts.kindFilter && opts.kindFilter !== 'all' && taskKindKey(t) !== opts.kindFilter) return false;
      return matchesQuickFilter(t, opts.quickFilter || 'all', now);
    });

    list.sort((a, b) => {
      if (opts.sortMode === 'created') return (b.createdAt || '').localeCompare(a.createdAt || '');
      if (opts.sortMode === 'progress') return (b.progress || 0) - (a.progress || 0);
      if (!!a.pinned !== !!b.pinned) return a.pinned ? -1 : 1;
      const ma = parseDueMs(a.dueAt), mb = parseDueMs(b.dueAt);
      if (Number.isFinite(ma) && Number.isFinite(mb)) return ma - mb;
      if (Number.isFinite(ma)) return -1;
      if (Number.isFinite(mb)) return 1;
      return 0;
    });
    return list;
  }

  /** Smart iridescent skin resolver with customSkin override & neighbor anti-collision */
  function taskThemeKey(t, idx, prevSkinKey) {
    if (t && t.customSkin && SKIN_KEYS.includes(t.customSkin)) {
      return t.customSkin;
    }
    let candidate;
    if (isTaskDone(t)) candidate = 'mint';
    else {
      const tone = dueTone(t, Date.now());
      if (tone === 2) candidate = (idx % 2 === 1) ? 'amber' : 'rose';
      else if (t.type === '考试' || t.sourceKind === 'exam') candidate = (idx % 2 === 0) ? 'violet' : 'sky';
      else if (tone === 1) candidate = (idx % 2 === 0) ? 'amber' : 'gold';
      else {
        const cycle = ['sky', 'gold', 'mint', 'violet', 'amber', 'rose'];
        candidate = cycle[((idx % cycle.length) + cycle.length) % cycle.length];
      }
    }
    if (prevSkinKey && candidate === prevSkinKey) {
      const curIdx = SKIN_KEYS.indexOf(candidate);
      candidate = SKIN_KEYS[(curIdx + 1) % SKIN_KEYS.length];
    }
    return candidate;
  }

  function heroThemeKey(stats) {
    if (stats.overdue > 0) return 'rose';
    if (stats.todo === 0) return 'mint';
    return 'sky';
  }

  function calendarKey(t) {
    return `${t.id}|${t.startAt || ''}|${t.dueAt || ''}`;
  }

  function escapeHtml(s) {
    return String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }

  /** Unified 1.9px Hollow Apple-Style Micro SVG Icon Registry (zero system emojis!) */
  function svgIcon(name, size) {
    const s = size || 14;
    const paths = {
      pin: '<path d="M14.5 4.5l5 5-2.5 2.5-1.5-.5-3.2 3.2.5 2.3-2 2-3.3-3.3-3.5 3.5M8.5 11.5L5.2 8.2l2-2 2.3.5 3.2-3.2-.5-1.5 2.3-1.5"/>',
      flame: '<path d="M12.3 3.2c2.4 2.1 5.7 5.2 5.7 9.4 0 3.7-2.6 6.9-6 6.9-3.4 0-6-2.7-6-6.3 0-2.4 1.1-4.5 2.8-6 .1 1.4.7 2.2 1.6 2.8-.2-2.6.5-5 1.9-6.8z"/>',
      calendar: '<rect x="3.5" y="5" width="17" height="15.5" rx="3"/><path d="M8 3v4M16 3v4M3.5 9.8h17"/>',
      check: '<path d="M5.5 12.5l4.2 4.2L18.5 7.8"/>',
      timer: '<circle cx="12" cy="13.5" r="7.5"/><path d="M9.5 3h5M12 3v3M12 10v3.5l2.5 1.5"/>',
      close: '<path d="M6.5 6.5l11 11M17.5 6.5l-11 11"/>',
      chevRight: '<path d="M9.5 6.5l5.5 5.5-5.5 5.5"/>',
      chevDown: '<path d="M6.5 9.5l5.5 5.5 5.5-5.5"/>',
      arrowUp: '<path d="M12 18.5v-13M6.5 11L12 5.5 17.5 11"/>',
      external: '<path d="M14 5h5v5M19 5l-9 9M10 6H6.5A2.5 2.5 0 0 0 4 8.5v9A2.5 2.5 0 0 0 6.5 20h9a2.5 2.5 0 0 0 2.5-2.5V14"/>',
      copy: '<rect x="9" y="9" width="11" height="11" rx="2.5"/><path d="M5 15H4.5A1.5 1.5 0 0 1 3 13.5v-9A1.5 1.5 0 0 1 4.5 3h9A1.5 1.5 0 0 1 15 4.5V5"/>',
      edit: '<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4L16.5 3.5z"/>',
      info: '<circle cx="12" cy="12" r="9"/><path d="M12 16v-4.5"/><circle cx="12" cy="8.2" r="0.6" fill="currentColor"/>',
      palette: '<circle cx="12" cy="12" r="9"/><circle cx="8.5" cy="10" r="1.1" fill="currentColor"/><circle cx="12" cy="7.8" r="1.1" fill="currentColor"/><circle cx="15.5" cy="10" r="1.1" fill="currentColor"/><path d="M14.5 15.5c.8 0 1.5.7 1.5 1.5 0 1.4-1.6 2-3.5 2"/>',
      trash: '<path d="M4 7h16M9.5 7V4.8c0-.7.6-1.3 1.3-1.3h2.4c.7 0 1.3.6 1.3 1.3V7M6.5 7l1 12.5c.1.8.8 1.5 1.6 1.5h5.8c.8 0 1.5-.7 1.6-1.5L17.5 7"/>',
      spark: '<path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9L12 3z"/>',
    };
    const p = paths[name] || paths.spark;
    return `<span class="ui-ic"><svg viewBox="0 0 24 24" width="${s}" height="${s}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${p}</svg></span>`;
  }

  window.CD = window.CD || {};
  window.CD.Icons = { svg: svgIcon };
  window.CD.Logic = {
    TASK_TYPES, LEAD_OPTIONS, SKINS, SKIN_KEYS, newId, pad2, todayKey, parseDueMs, isTaskDone,
    taskKindKey, kindLabel, taskScoreText, fromMail, dueTone, formatDateTime,
    formatFullDateTime, countdownText, passesSettingsVisibility, matchesQuickFilter,
    computeFilterCounts, computeStats, computeDailyLog, buildWeekBars, computeStreakDays,
    buildCategoryBreakdown, getDeckTasks, filterAndSortTasks, taskThemeKey, heroThemeKey,
    calendarKey, escapeHtml
  };
})();
