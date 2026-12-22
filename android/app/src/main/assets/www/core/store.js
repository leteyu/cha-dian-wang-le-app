/**
 * Centralized Reactive AppState Store (v5.0 Apple Liquid Glass Edition)
 * - 90-day rolling dailyLogs snapshot
 * - Persistent customSkin per card + global quickFilter sync
 * - Privacy consent gate enforcement + native SharedPreferences persistence
 * - Liquid Glass Undo Toast with EMA swipe-down-to-dismiss
 */
(function () {
  'use strict';

  const Bridge = window.AndroidBridge || null;

  function defaultSettings() {
    return {
      themeMode: 'system',
      dailyReminderEnabled: true,
      dailyReminderTime: '20:00',
      deadlineReminderEnabled: true,
      reminderLeadMinutes: 60,
      dateRangeEnabled: false,
      dateStart: '',
      dateEnd: '',
      showChaoxingHomework: true,
      showChaoxingExam: true,
      showChaoxingChapter: true,
      showChaoxingQuiz: true,
      showChaoxingTopic: true,
      showChaoxingSign: true,
      showChaoxingNotice: true,
      autoSyncEnabled: true,
      syncIntervalMinutes: 60,
      notifyNewTasksEnabled: true,
      lastSyncAt: '',
      lastSyncSummary: '',
      ignoredTaskIds: [],
      calendarExportedKeys: [],
      privacyAcceptedVersion: '',
    };
  }

  function defaultState() {
    return {
      version: 7,
      tasks: [],
      notices: [],
      dailyLogs: {},
      chaoxingRest: {},
      settings: defaultSettings(),
      updatedAt: new Date().toISOString(),
    };
  }

  function loadInitialState() {
    try {
      const raw = Bridge ? Bridge.loadState() : localStorage.getItem('chadian_v4_state');
      if (raw) {
        const p = JSON.parse(raw);
        if (p && Array.isArray(p.tasks)) {
          return {
            version: 7,
            tasks: p.tasks,
            notices: Array.isArray(p.notices) ? p.notices : [],
            dailyLogs: (p.dailyLogs && typeof p.dailyLogs === 'object') ? p.dailyLogs : {},
            chaoxingRest: (p.chaoxingRest && typeof p.chaoxingRest === 'object') ? p.chaoxingRest : {},
            settings: Object.assign(defaultSettings(), p.settings || {}),
            updatedAt: p.updatedAt || new Date().toISOString(),
          };
        }
      }
    } catch (_) {}
    return defaultState();
  }

  let state = loadInitialState();
  let quickFilter = 'all';
  const listeners = new Set();
  let undoSnapshot = null;
  let undoTimer = null;
  let toastDragBound = false;
  let persistTimer = null;
  let lastAppliedDark = null;
  let lastSchedulerKey = '';

  function refreshDailyLogsSnapshot() {
    const Logic = window.CD.Logic;
    const now = Date.now();
    const cutoff = Logic.todayKey(new Date(now - 90 * 86400000));
    const pruned = {};
    Object.keys(state.dailyLogs || {}).forEach((k) => {
      if (k >= cutoff) pruned[k] = state.dailyLogs[k];
    });
    const scoped = state.tasks.filter((t) => Logic.passesSettingsVisibility(t, state.settings));
    const today = Logic.todayKey(new Date(now));
    pruned[today] = Logic.computeDailyLog(scoped, today, now);
    state.dailyLogs = pruned;
  }

  function syncNativeSchedulers(force) {
    if (!Bridge) return;
    const accepted = state.settings.privacyAcceptedVersion === window.CD.PrivacyDocs.VERSION;
    if (!accepted) return;
    if (Bridge.configureAutoSync) {
      const interval = Number(state.settings.syncIntervalMinutes) || 60;
      const enabled = !!state.settings.autoSyncEnabled;
      const key = `${enabled}|${interval}`;
      if (!force && key === lastSchedulerKey) return;
      lastSchedulerKey = key;
      const cxOn = enabled && Bridge.hasChaoxingSession();
      Bridge.configureAutoSync(cxOn, interval);
    }
  }

  function applyTheme() {
    const mode = state.settings.themeMode || 'system';
    const sysDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
    const isDark = mode === 'dark' || (mode === 'system' && sysDark);
    if (lastAppliedDark !== isDark) {
      lastAppliedDark = isDark;
      document.body.classList.toggle('dark', isDark);
      if (Bridge && Bridge.setSystemBarTheme) Bridge.setSystemBarTheme(isDark);
    }
  }

  function flushPersistNow() {
    if (persistTimer) {
      clearTimeout(persistTimer);
      persistTimer = null;
    }
    refreshDailyLogsSnapshot();
    state.updatedAt = new Date().toISOString();
    const json = JSON.stringify(state);
    try {
      if (Bridge) Bridge.saveState(json);
      else localStorage.setItem('chadian_v4_state', json);
    } catch (_) {}
    syncNativeSchedulers(false);
  }

  function schedulePersist() {
    if (persistTimer) clearTimeout(persistTimer);
    persistTimer = setTimeout(flushPersistNow, 90);
  }

  window.addEventListener('pagehide', flushPersistNow);
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden' && persistTimer) flushPersistNow();
  });

  function emit() {
    applyTheme();
    listeners.forEach((fn) => { try { fn(state); } catch (_) {} });
  }

  function commit() {
    // Update UI FIRST on the current frame (<1ms), then persist JSON+JNI asynchronously!
    emit();
    schedulePersist();
  }

  function hideToast() {
    const toast = document.getElementById('undo-toast');
    if (toast) toast.classList.add('hidden');
    if (undoTimer) { clearTimeout(undoTimer); undoTimer = null; }
  }

  function showToast(msg, allowUndo) {
    const toast = document.getElementById('undo-toast');
    const msgEl = document.getElementById('undo-msg');
    const btnEl = document.getElementById('btn-undo');
    if (!toast || !msgEl) return;
    if (!toastDragBound && window.CD.Motion && window.CD.Motion.attachToastDismissDrag) {
      toastDragBound = true;
      window.CD.Motion.attachToastDismissDrag(toast, () => {
        hideToast();
        undoSnapshot = null;
      });
    }
    msgEl.textContent = msg;
    if (btnEl) btnEl.classList.toggle('hidden', !allowUndo);
    toast.style.transform = '';
    toast.style.opacity = '';
    toast.style.transition = '';
    toast.classList.remove('hidden');
    if (undoTimer) clearTimeout(undoTimer);
    undoTimer = setTimeout(() => {
      hideToast();
      undoSnapshot = null;
    }, allowUndo ? 4600 : 2800);
  }

  function pushUndo(msg) {
    undoSnapshot = JSON.parse(JSON.stringify({
      tasks: state.tasks,
      ignoredTaskIds: state.settings.ignoredTaskIds
    }));
    showToast(msg, true);
  }

  function performUndo() {
    if (!undoSnapshot) return;
    state.tasks = undoSnapshot.tasks;
    state.settings.ignoredTaskIds = undoSnapshot.ignoredTaskIds || [];
    undoSnapshot = null;
    hideToast();
    commit();
  }

  function isPrivacyAccepted() {
    return state.settings.privacyAcceptedVersion === window.CD.PrivacyDocs.VERSION;
  }

  function acceptPrivacyPolicy() {
    state.settings.privacyAcceptedVersion = window.CD.PrivacyDocs.VERSION;
    commit();
    if (Bridge && Bridge.rescheduleReminders) Bridge.rescheduleReminders();
    showToast('已同意隐私政策，欢迎使用差点忘了', false);
  }

  function recordIgnoredIfChaoxing(t) {
    if (t && t.source === 'chaoxing' && window.ChaoxingParse) {
      window.ChaoxingParse.ignoredKeysForTask(t).forEach((k) => {
        if (!state.settings.ignoredTaskIds.includes(k)) state.settings.ignoredTaskIds.push(k);
      });
    }
  }

  window.CD = window.CD || {};
  window.CD.Store = {
    getState: () => state,
    getQuickFilter: () => quickFilter,
    setQuickFilter: (next) => {
      const safe = next || 'all';
      if (quickFilter === safe) return;
      quickFilter = safe;
      emit();
    },
    defaultSettings,
    defaultState,
    subscribe: (fn) => { listeners.add(fn); return () => listeners.delete(fn); },
    commit,
    emit,
    applyTheme,
    syncNativeSchedulers: () => syncNativeSchedulers(true),
    isPrivacyAccepted,
    acceptPrivacyPolicy,
    showToast,
    hideToast,
    pushUndo,
    performUndo,
    recordIgnoredIfChaoxing,
    replaceState: (next) => {
      state = Object.assign(defaultState(), next, {
        settings: Object.assign(defaultSettings(), (next && next.settings) || {})
      });
      commit();
    },
    toggleTaskDone: (id) => {
      const t = state.tasks.find((x) => x.id === id);
      if (!t) return;
      const willDone = !window.CD.Logic.isTaskDone(t);
      pushUndo(willDone ? `已完成「${t.title}」` : `已恢复「${t.title}」`);
      t.done = willDone;
      t.progress = willDone ? 100 : 0;
      t.manualOverride = true;
      t.updatedAt = new Date().toISOString();
      commit();
    },
    toggleTaskPin: (id) => {
      const t = state.tasks.find((x) => x.id === id);
      if (!t) return;
      t.pinned = !t.pinned;
      t.updatedAt = new Date().toISOString();
      commit();
    },
    setTaskSkin: (id, skinKey) => {
      const t = state.tasks.find((x) => x.id === id);
      if (!t) return;
      t.customSkin = skinKey || '';
      t.updatedAt = new Date().toISOString();
      commit();
    },
    updateTaskProgress: (id, prog) => {
      const t = state.tasks.find((x) => x.id === id);
      if (!t) return;
      const p = Math.max(0, Math.min(100, Math.round(prog)));
      t.progress = p;
      t.done = p >= 100;
      t.manualOverride = true;
      t.updatedAt = new Date().toISOString();
      commit();
    },
    deferTaskOneDay: (id) => {
      const t = state.tasks.find((x) => x.id === id);
      if (!t) return;
      pushUndo(`已将「${t.title}」延后 1 天`);
      const base = window.CD.Logic.parseDueMs(t.dueAt);
      t.dueAt = (Number.isFinite(base) ? new Date(base + 86400000) : new Date(Date.now() + 86400000)).toISOString();
      t.manualOverride = true;
      t.updatedAt = new Date().toISOString();
      commit();
    },
    deferTaskDays: (id, days) => {
      const t = state.tasks.find((x) => x.id === id);
      if (!t) return;
      const d = Number(days) || 1;
      pushUndo(`已将「${t.title}」延后 ${d} 天`);
      const base = window.CD.Logic.parseDueMs(t.dueAt);
      t.dueAt = (Number.isFinite(base) ? new Date(base + d * 86400000) : new Date(Date.now() + d * 86400000)).toISOString();
      t.manualOverride = true;
      t.updatedAt = new Date().toISOString();
      commit();
    },
    setTaskDueAt: (id, iso, label) => {
      const t = state.tasks.find((x) => x.id === id);
      if (!t) return;
      pushUndo(label ? `已将截止时间设为 ${label}` : '已更新截止时间');
      t.dueAt = iso || '';
      t.manualOverride = true;
      t.updatedAt = new Date().toISOString();
      commit();
    },
    updateTaskNote: (id, note) => {
      const t = state.tasks.find((x) => x.id === id);
      if (!t) return;
      t.note = String(note || '').trim();
      t.manualOverride = true;
      t.updatedAt = new Date().toISOString();
      commit();
    },
    deleteTask: (id) => {
      const t = state.tasks.find((x) => x.id === id);
      if (!t) return;
      pushUndo(`已删除「${t.title}」`);
      recordIgnoredIfChaoxing(t);
      state.tasks = state.tasks.filter((x) => x.id !== id);
      commit();
    },
    deleteTasksBatch: (idsSet) => {
      const arr = Array.from(idsSet);
      if (arr.length === 0) return;
      pushUndo(`已删除 ${arr.length} 项任务`);
      state.tasks.filter((t) => idsSet.has(t.id)).forEach(recordIgnoredIfChaoxing);
      state.tasks = state.tasks.filter((t) => !idsSet.has(t.id));
      commit();
    },
    clearCompleted: () => {
      const done = state.tasks.filter(window.CD.Logic.isTaskDone);
      if (done.length === 0) return;
      pushUndo(`已清空 ${done.length} 项已完成票卡`);
      done.forEach(recordIgnoredIfChaoxing);
      state.tasks = state.tasks.filter((t) => !window.CD.Logic.isTaskDone(t));
      commit();
    },
    upsertTask: (item) => {
      const idx = state.tasks.findIndex((x) => x.id === item.id);
      if (idx >= 0) state.tasks[idx] = item;
      else state.tasks.unshift(item);
      commit();
    }
  };
})();
