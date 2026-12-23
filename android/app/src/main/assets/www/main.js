/**
 * Application Bootstrap & Orchestrator (v5.0 Apple Liquid Glass Flagship)
 * - Coordinates Minimalist Liquid Glass Top Bar, 3D Iridescent Deck, 90° Card Detail Morph,
 *   120Hz Zero-Blur Catalog List, and Floating 4-Slot Liquid Glass Dock with Live Scrub-Peek
 * - Layered Android back interception: Modals -> CardDetail -> LiquidDockMenu -> List -> Exit
 * - 100% Chaoxing 4-way auth, staged post-verify retry (6s -> 20s -> 45s), Calendar, Backup & Privacy Gate
 */
(function () {
  'use strict';

  const Bridge = window.AndroidBridge || null;
  const Store = window.CD.Store;
  const Logic = window.CD.Logic;
  const DeckView = window.CD.DeckView;
  const ListView = window.CD.ListView;
  const LiquidDock = window.CD.LiquidDock;
  const Modals = window.CD.Modals;
  const StatsSheet = window.CD.StatsSheet;
  const cx = window.ChaoxingEngine || null;

  let activeTab = 0; // 0 = deck, 1 = list
  let syncing = false;
  let syncStatusText = '';
  let syncProgressPct = 0;
  let fgAutoSyncTimer = null;
  let postVerifyTimer = null;
  let lastManualSyncAt = 0;

  function computeSyncProgressPct(msg) {
    const s = String(msg || '');
    if (s.includes('课程列表')) return 15;
    if (s.includes('汇总考试')) return 28;
    if (s.includes('收件箱')) return 40;
    if (s.includes('核对任务')) return 95;
    const m = s.match(/\((\d+)\/(\d+)\)/);
    if (m) {
      const cur = Number(m[1]);
      const total = Math.max(1, Number(m[2]));
      return Math.min(92, 40 + Math.round((cur / total) * 52));
    }
    return syncProgressPct || 8;
  }

  function clearPostVerifyTimer() {
    if (postVerifyTimer) {
      clearTimeout(postVerifyTimer);
      postVerifyTimer = null;
    }
  }

  function formatLocalHHMM(isoStr) {
    const ms = Date.parse(isoStr || '');
    if (!Number.isFinite(ms)) return '';
    const d = new Date(ms);
    const pad = (n) => (n < 10 ? '0' + n : '' + n);
    return `${pad(d.getHours())}:${pad(d.getMinutes())}`;
  }

  // ==================== View Switching ====================
  function setTab(nextIdx) {
    const idx = nextIdx === 1 ? 1 : 0;
    if (DeckView.isDetailOpen()) DeckView.closeCardDetail(false);
    activeTab = idx;
    const deckEl = document.getElementById('view-deck');
    const listEl = document.getElementById('view-list');
    const auraEl = document.getElementById('deck-ambient-aura');
    if (deckEl) deckEl.classList.toggle('hidden', activeTab !== 0);
    if (listEl) listEl.classList.toggle('hidden', activeTab !== 1);
    if (auraEl) auraEl.classList.toggle('dimmed', activeTab !== 0);

    renderTopBar();
    syncDockState();
    if (activeTab === 0) DeckView.render();
    else ListView.render();
  }

  function syncDockState() {
    if (!LiquidDock) return;
    const state = Store.getState();
    const counts = Logic.computeFilterCounts(state.tasks, state.settings);
    const unread = (state.notices || []).filter((n) => n && n.unread).length || (state.notices ? state.notices.length : 0);
    LiquidDock.syncState({
      activeTab,
      quickFilter: Store.getQuickFilter(),
      filterCounts: counts,
      unreadNotices: unread,
    });
  }

  // ==================== Minimalist Symmetric Top Bar ====================
  function renderTopBar() {
    const state = Store.getState();
    const connected = cx ? cx.isConnected() : false;
    const cooling = cx && cx.isBusyCoolingDown ? cx.isBusyCoolingDown() : false;
    const blocked = cx ? cx.hasSecurityBlock() : false;
    const detailOpen = DeckView.isDetailOpen();
    const qf = Store.getQuickFilter();

    const leftBtn = document.getElementById('btn-top-left');
    if (leftBtn) {
      leftBtn.classList.toggle('as-back', detailOpen);
      leftBtn.setAttribute('aria-label', detailOpen ? '返回' : '设置');
    }

    const syncBtn = document.getElementById('btn-top-sync');
    if (syncBtn) {
      syncBtn.classList.toggle('spinning', syncing);
      syncBtn.classList.toggle('detail-hidden', detailOpen);
      const ringFill = document.getElementById('sync-ring-fill');
      if (ringFill) {
        const pct = Math.max(8, Math.min(100, syncProgressPct || 8));
        const circ = 116.87;
        ringFill.setAttribute('stroke-dashoffset', (circ * (1 - pct / 100)).toFixed(2));
      }
    }

    const statusDot = document.getElementById('cx-status-dot');
    if (statusDot) {
      statusDot.classList.toggle('hidden', !connected && !blocked && !cooling);
      statusDot.classList.toggle('warn', blocked || cooling);
    }

    const titleEl = document.getElementById('top-title');
    if (titleEl) {
      if (detailOpen) {
        titleEl.textContent = '卡片详情';
      } else if (activeTab === 1) {
        titleEl.textContent = '任务清单';
      } else {
        const entry = DeckView.getActiveEntry();
        if (!entry || entry.isHero) titleEl.textContent = '差点忘了';
        else titleEl.textContent = entry.task.course || Logic.kindLabel(entry.task);
      }
    }

    const filterBadge = document.getElementById('top-filter-badge');
    if (filterBadge) {
      if (!detailOpen && qf !== 'all') {
        const meta = LiquidDock.statusMeta(qf);
        filterBadge.textContent = meta.shortLabel;
        filterBadge.className = 'top-filter-badge';
        if (meta.tone === 'tone-warn') filterBadge.classList.add('warn');
        else if (meta.tone === 'tone-orange') filterBadge.classList.add('orange');
        else if (meta.tone === 'tone-purple') filterBadge.classList.add('purple');
        else if (meta.tone === 'tone-teal') filterBadge.classList.add('teal');
      } else {
        filterBadge.className = 'top-filter-badge hidden';
      }
    }

    const subEl = document.getElementById('top-subtitle');
    if (subEl) {
      subEl.classList.remove('ok', 'warn');
      if (detailOpen) {
        subEl.textContent = '向下轻拉卡片即可返回卡包';
      } else if (cooling) {
        const remMin = Math.max(1, Math.ceil((cx.getBusyUntil() - Date.now()) / 60000));
        subEl.textContent = `学习通限流冷静中 · 约 ${remMin} 分钟后再试`;
        subEl.classList.add('warn');
      } else if (blocked) {
        subEl.textContent = '学习通需安全验证 · 点此处理';
        subEl.classList.add('warn');
      } else if (!connected && /登录态已失效/.test(state.settings.lastSyncSummary || '')) {
        subEl.textContent = '学习通登录已失效 · 点此重新连接';
        subEl.classList.add('warn');
      } else if (connected && /^同步失败/.test(state.settings.lastSyncSummary || '')) {
        subEl.textContent = '课程同步失败 · 点此查看原因';
        subEl.classList.add('warn');
      } else if (connected) {
        const hhmm = formatLocalHHMM(state.settings.lastSyncAt);
        subEl.textContent = hhmm ? `已连学习通 · ${hhmm} 同步` : '已连学习通 · 点右上角同步';
        subEl.classList.add('ok');
      } else {
        subEl.textContent = '点此连接学习通';
      }
    }
  }

  // ==================== Calendar Export ====================
  function exportTaskToCalendar(t) {
    if (!t || !Bridge || !Bridge.addCalendarEvent) {
      Store.showToast('请在 Android 设备导出到系统日历', false);
      return;
    }
    const dueMs = Logic.parseDueMs(t.dueAt);
    const startMs = Logic.parseDueMs(t.startAt);
    const end = Number.isFinite(dueMs) ? dueMs : (Date.now() + 3600000);
    const start = Number.isFinite(startMs) && startMs < end ? startMs : Math.max(Date.now(), end - 3600000);
    const title = `[${Logic.kindLabel(t)}] ${t.title}`;
    const desc = [t.course ? `课程：${t.course}` : '', t.note || ''].filter(Boolean).join('\n');
    Bridge.addCalendarEvent(title, desc, start, end);

    const key = Logic.calendarKey(t);
    const keys = Store.getState().settings.calendarExportedKeys;
    if (!keys.includes(key)) {
      keys.push(key);
      Store.commit();
    }
  }

  function exportAllExamsToCalendar() {
    const state = Store.getState();
    const exported = new Set(state.settings.calendarExportedKeys || []);
    const exams = state.tasks.filter((t) => !Logic.isTaskDone(t) && Logic.taskKindKey(t) === 'exam' && Number.isFinite(Logic.parseDueMs(t.dueAt)));
    const next = exams.find((t) => !exported.has(Logic.calendarKey(t))) || exams[0];
    if (!next) {
      Store.showToast('当前没有带截止时间的未完成考试', false);
      return;
    }
    exportTaskToCalendar(next);
  }

  // ==================== Chaoxing Login, Verify & Sync ====================
  function openChaoxingWebLogin() {
    if (!Store.isPrivacyAccepted()) return;
    const url = 'https://passport2.chaoxing.com/mlogin?fid=-1&newversion=true&refer=https%3A%2F%2Fi.chaoxing.com%2F';
    if (Bridge && Bridge.openChaoxingOverlay) {
      Bridge.openChaoxingOverlay(url, '学习通官方登录', 'login');
    } else {
      Store.showToast('请在 Android 设备打开学习通官方登录页', false);
    }
  }

  function openSecurityVerify() {
    if (!Store.isPrivacyAccepted()) return;
    const hasSession = (cx && cx.isConnected()) || (Bridge && Bridge.hasChaoxingSession && Bridge.hasChaoxingSession());
    if (!cx || !hasSession) {
      openChaoxingWebLogin();
      return;
    }
    clearPostVerifyTimer();
    const url = (cx.getVerifyTargetUrl && cx.getVerifyTargetUrl())
      || cx.getLastBlockedUrl()
      || 'https://mooc1.chaoxing.com/visit/courses';
    if (Bridge && Bridge.openChaoxingOverlay) {
      Bridge.openChaoxingOverlay(url, '学习通安全验证', 'verify');
    } else {
      Store.showToast('请在 Android 设备完成学习通安全验证', false);
    }
  }

  function schedulePostVerifySync(attempt) {
    clearPostVerifyTimer();
    const delays = [6000, 20000, 45000];
    if (attempt >= delays.length) return;
    const waitSec = Math.round(delays[attempt] / 1000);
    syncStatusText = `安全验证已完成，${waitSec} 秒后自动继续同步…`;
    renderTopBar();
    postVerifyTimer = setTimeout(async () => {
      postVerifyTimer = null;
      if (!cx || !cx.isConnected()) {
        syncStatusText = '';
        renderTopBar();
        return;
      }
      if (syncing || cx.isBusy()) {
        schedulePostVerifySync(attempt);
        return;
      }
      // Align with HarmonyOS schedulePostVerifySync: run silent sync so 90s manual throttle doesn't block retry
      await runChaoxingSync(false, true);
      if (cx.hasSecurityBlock() && !cx.isBusyCoolingDown()) {
        schedulePostVerifySync(attempt + 1);
      }
    }, delays[attempt]);
  }

  async function runChaoxingSync(forceDeep, silent) {
    if (!Store.isPrivacyAccepted() || !cx) return;
    if (!cx.isConnected()) {
      if (!silent) openChaoxingWebLogin();
      return;
    }
    if (syncing || cx.isBusy()) {
      if (!silent) Store.showToast('学习通正在同步中，请稍候…', false);
      return;
    }
    // Align with HarmonyOS Index.ets:1798: 90s manual sync throttle (bypassed for silent / post-verify / deep)
    if (!silent && !forceDeep && lastManualSyncAt > 0 && Date.now() - lastManualSyncAt < 90000) {
      const leftSec = Math.max(1, Math.ceil((90000 - (Date.now() - lastManualSyncAt)) / 1000));
      Store.showToast(`检查得太频繁了，请约 ${leftSec} 秒后再重新检查`, false);
      return;
    }

    clearPostVerifyTimer();
    syncing = true;
    if (!silent) lastManualSyncAt = Date.now();
    syncStatusText = forceDeep ? '正在深度扫描全部课程…' : (silent ? '静默同步学习通中…' : '正在连接学习通…');
    syncProgressPct = 8;
    renderTopBar();

    try {
      const state = Store.getState();
      let res = await cx.syncTasks(state.chaoxingRest || {}, !!forceDeep, (msg) => {
        syncStatusText = msg;
        syncProgressPct = computeSyncProgressPct(msg);
        renderTopBar();
      });

      // Align with HarmonyOS Index.ets:1819-1828: if authExpired, attempt 1-time cookie recovery retry before giving up
      if (res.authExpired) {
        try {
          if (Bridge && Bridge.flushCookies) Bridge.flushCookies();
          const recovered = await cx.adoptWebViewSession();
          if (recovered) {
            res = await cx.syncTasks(state.chaoxingRest || {}, !!forceDeep, (msg) => {
              syncStatusText = msg;
              syncProgressPct = computeSyncProgressPct(msg);
              renderTopBar();
            });
          }
        } catch (_) {}
      }

      const inCooldown = Number(res.busyUntil || 0) > Date.now();

      if (res.authExpired) {
        cx.connected = false;
        state.settings.lastSyncAt = new Date().toISOString();
        state.settings.lastSyncSummary = '学习通登录态已失效，请重新连接学习通';
        Store.commit();
        if (!silent) Store.showToast('学习通登录态已失效，请重新连接', false);
        return;
      }

      const merged = window.ChaoxingParse.mergeChaoxingTasks(
        state.tasks,
        res.tasks || [],
        state.settings.ignoredTaskIds || [],
        res.complete,
        res.scannedCourseKeys
      );

      state.tasks = merged.tasks;
      if (Array.isArray(res.notices) && res.notices.length > 0) {
        state.notices = res.notices;
      }
      if (res.rest && typeof res.rest === 'object') {
        state.chaoxingRest = res.rest;
      }

      const errCount = Array.isArray(res.errors) ? res.errors.length : 0;
      const summary = inCooldown
        ? ((res.errors && res.errors[0]) || '学习通处于限流冷静期，已保留本地任务')
        : (`读取 ${res.courseCount} 门课程，获取 ${(res.tasks || []).length} 项任务`
          + (res.readCourses < res.courseCount ? `，完整读取 ${res.readCourses} 门` : '')
          + (res.blocked ? '，需完成安全验证' : '')
          + (res.skippedCourses > 0 ? `，跳过结课 ${res.skippedCourses} 门` : '')
          + ((res.notices || []).length > 0 ? `，收件箱 ${res.notices.length} 条` : '')
          + (errCount > 0 ? `，${errCount} 项局部异常` : ''));
      state.settings.lastSyncAt = new Date().toISOString();
      state.settings.lastSyncSummary = res.blocked && !inCooldown && res.courseCount === 0
        ? '课程列表尚未返回，请先完成学习通安全验证。已保留本机任务。'
        : summary;
      Store.commit();

      if (!silent) {
        const statusTitle = inCooldown ? '限流冷静中' : (res.blocked ? '需完成安全验证' : (res.complete ? '同步完成' : '部分同步'));
        Store.showToast(`${statusTitle}${merged.newlyAddedCount > 0 ? `，新增 ${merged.newlyAddedCount} 项` : ''}`, false);
      }
      if (merged.newlyAddedCount > 0 && state.settings.notifyNewTasksEnabled && Bridge && Bridge.showNotification) {
        Bridge.showNotification('学习通发现新任务', `本次新增 ${merged.newlyAddedCount} 项学习任务，点击查看。`);
      }
      // Align with HarmonyOS Index.ets:1864-1867: auto-open official security verify page when manual sync is blocked (not 202 cooldown)
      if (res.blocked && !inCooldown && !silent) {
        setTimeout(() => openSecurityVerify(), 380);
      }
    } catch (err) {
      const msg = (err && err.message) || '同步失败';
      Store.getState().settings.lastSyncAt = new Date().toISOString();
      Store.getState().settings.lastSyncSummary = `同步失败：${msg.slice(0, 140)}`;
      Store.commit();
      if (!silent) Store.showToast(msg, false);
    } finally {
      syncing = false;
      syncStatusText = '';
      syncProgressPct = 0;
      renderTopBar();
    }
  }

  function openFocusFlow() {
    const entry = DeckView.getActiveEntry();
    const task = entry && !entry.isHero
      ? entry.task
      : (Logic.getDeckTasks(Store.getState().tasks, Store.getState().settings, Store.getQuickFilter())[0] || null);
    Modals.openFocusTimer(task);
  }

  function openStatsFlow() {
    StatsSheet.open({
      onStartFocus: openFocusFlow,
      onOpenList: () => setTab(1),
    });
  }

  function navigateHomeAfterLogin() {
    if (Modals && Modals.closeModal) Modals.closeModal();
    if (DeckView && DeckView.isDetailOpen && DeckView.isDetailOpen() && DeckView.closeDetail) {
      DeckView.closeDetail();
    }
    setTab(0);
    renderTopBar();
    setTimeout(() => runChaoxingSync(false, false), 150);
  }

  const sharedActions = {
    onSync: (deep) => runChaoxingSync(deep, false),
    onConnected: () => navigateHomeAfterLogin(),
    onOpenWebLogin: openChaoxingWebLogin,
    onOpenSecurityVerify: openSecurityVerify,
    onExportCalendar: exportTaskToCalendar,
    onExportAllExamsCalendar: exportAllExamsToCalendar,
  };

  // ==================== Native Callbacks ====================
  // Exact port of HarmonyOS Index.ets confirmSecurityVerify() & tryAdoptWebSession():
  // Overlay stays open while JS verifies the adopted ChaoxingCookieJar session!
  window.__onChaoxingOverlayConfirm = async function (mode) {
    if (!cx || !Bridge || !Bridge.finishChaoxingOverlayConfirm) return;
    try {
      const ok = await cx.adoptWebViewSession();
      if (ok) {
        Bridge.finishChaoxingOverlayConfirm(true, '');
      } else {
        Bridge.finishChaoxingOverlayConfirm(
          false,
          mode === 'verify'
            ? '尚未确认验证通过。请先在官方页面完成验证，再点「验证完成」。'
            : '尚未确认登录成功。若页面显示验证码或验证步骤，请先在官方页面完成；完成后会自动重试确认。'
        );
      }
    } catch (err) {
      const msg = (err && err.message) ? err.message : '确认验证结果失败';
      Bridge.finishChaoxingOverlayConfirm(
        false,
        mode === 'verify'
          ? `确认验证结果时出错：${msg}。请完成验证后重试，或返回改用官方登录页。`
          : `确认登录态时出错：${msg}。可点击右上角「我已登录」重试。`
      );
    }
  };

  window.__onChaoxingOverlayAdopted = function (mode) {
    if (!cx) return;
    if (mode === 'verify') {
      cx.clearBusyCooldown();
      const state = Store.getState();
      state.settings.lastSyncSummary = '安全验证已完成，即将自动继续同步…';
      Store.commit();
      Store.showToast('安全验证已完成，6 秒后自动继续同步…', false);
      renderTopBar();
      if (activeTab === 1) ListView.render();
      schedulePostVerifySync(0);
      return;
    }
    if (mode === 'login') {
      Store.commit();
      Store.showToast('学习通连接成功，开始同步课程…', false);
      navigateHomeAfterLogin();
    }
  };

  window.__onChaoxingOverlayClosed = function (authed, mode) {
    if (!cx) return;
    if (mode === 'verify' && !authed) {
      Store.showToast('已返回，可随时点击顶部红字继续完成验证', false);
      renderTopBar();
      if (activeTab === 1) ListView.render();
    }
  };

  window.__onBackupExported = function (ok) {
    Store.showToast(ok ? 'JSON 备份已保存' : '备份保存失败', false);
  };

  window.__onBackupImported = function (rawJson) {
    try {
      const parsed = JSON.parse(rawJson);
      if (!parsed || !Array.isArray(parsed.tasks)) throw new Error('无效备份格式');
      parsed.settings = Object.assign(Store.defaultSettings(), parsed.settings || {}, {
        privacyAcceptedVersion: window.CD.PrivacyDocs.VERSION
      });
      Store.replaceState(parsed);
      Modals.closeModal();
      Store.showToast(`已导入 ${parsed.tasks.length} 条任务票卡`, false);
    } catch (_) {
      Store.showToast('备份文件格式无效，导入失败', false);
    }
  };

  /** Layered Back Interception: Modals -> CardDetail -> LiquidDockMenu -> List -> Exit */
  function handleBack() {
    if (Modals.isOpen()) {
      if (Modals.isBlocking()) return true;
      Modals.closeModal();
      return true;
    }
    if (DeckView.isDetailOpen()) {
      DeckView.closeCardDetail(false);
      return true;
    }
    if (LiquidDock && LiquidDock.isMenuOpen()) {
      LiquidDock.closeMenus(true);
      return true;
    }
    if (activeTab === 1) {
      setTab(0);
      return true;
    }
    return false;
  }

  window.CD.handleBack = handleBack;
  window.__onAndroidBack = handleBack;

  // ==================== Foreground Auto-Sync & Bootstrap ====================
  function startForegroundAutoSync() {
    if (fgAutoSyncTimer) clearInterval(fgAutoSyncTimer);
    fgAutoSyncTimer = setInterval(() => {
      const s = Store.getState().settings;
      if (!Store.isPrivacyAccepted() || !s.autoSyncEnabled || !cx || !cx.isConnected() || syncing) return;
      const lastMs = s.lastSyncAt ? Date.parse(s.lastSyncAt) : 0;
      const gapMs = Math.max(30, Number(s.syncIntervalMinutes) || 60) * 60000;
      if (!Number.isFinite(lastMs) || Date.now() - lastMs >= gapMs) {
        runChaoxingSync(false, true);
      }
    }, 60 * 1000);
  }

  function bindUiControls() {
    document.getElementById('btn-top-left').onclick = () => {
      if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
      if (DeckView.isDetailOpen()) {
        DeckView.closeCardDetail(false);
      } else {
        if (LiquidDock.isMenuOpen()) LiquidDock.closeMenus(true);
        Modals.openSettings(sharedActions);
      }
    };

    document.getElementById('btn-top-center').onclick = () => {
      if (DeckView.isDetailOpen()) return;
      if (!cx) return;
      if (cx.isBusyCoolingDown && cx.isBusyCoolingDown()) {
        const remMin = Math.max(1, Math.ceil((cx.getBusyUntil() - Date.now()) / 60000));
        Store.showToast(`学习通限流冷静期中，请约 ${remMin} 分钟后再试`, false);
        return;
      }
      if (cx.hasSecurityBlock()) openSecurityVerify();
      else if (cx.isConnected()) runChaoxingSync(false, false);
      else Modals.openSettings(sharedActions);
    };

    document.getElementById('btn-top-sync').onclick = () => {
      if (DeckView.isDetailOpen()) return;
      if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
      if (!cx) return;
      if (syncing || cx.isBusy()) {
        const tip = syncStatusText || '正在同步学习通…';
        Store.showToast(syncProgressPct > 0 ? `${tip} (${syncProgressPct}%)` : tip, false);
        return;
      }
      if (cx.isBusyCoolingDown && cx.isBusyCoolingDown()) {
        const remMin = Math.max(1, Math.ceil((cx.getBusyUntil() - Date.now()) / 60000));
        Store.showToast(`学习通限流冷静期中，请约 ${remMin} 分钟后再试`, false);
        return;
      }
      if (cx.hasSecurityBlock()) openSecurityVerify();
      else if (cx.isConnected()) runChaoxingSync(false, false);
      else Modals.openSettings(sharedActions);
    };

    document.getElementById('btn-open-notices').onclick = () => Modals.openNoticesModal();
    document.getElementById('btn-undo').onclick = () => Store.performUndo();

    if (window.matchMedia) {
      try {
        window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => Store.applyTheme());
      } catch (_) {}
    }
  }

  let cachedTitleEl = null;
  function updateTopTitleOnly(entry) {
    if (DeckView.isDetailOpen() || activeTab !== 0) return;
    if (!cachedTitleEl) cachedTitleEl = document.getElementById('top-title');
    if (!cachedTitleEl) return;
    const next = (!entry || entry.isHero) ? '差点忘了' : (entry.task.course || Logic.kindLabel(entry.task));
    if (cachedTitleEl.textContent !== next) cachedTitleEl.textContent = next;
  }

  function bootstrap() {
    Store.applyTheme();

    LiquidDock.init({
      onSelectTab: (tabIdx) => setTab(tabIdx),
      onQuickFilterChange: (key) => {
        Store.setQuickFilter(key);
        if (activeTab === 0) DeckView.snapTo(0, 0);
      },
      onOpenFocus: openFocusFlow,
      onOpenStats: openStatsFlow,
      onQuickAdd: () => Modals.openQuickAdd(),
      onSync: () => {
        if (cx && cx.hasSecurityBlock()) openSecurityVerify();
        else if (cx && cx.isConnected()) runChaoxingSync(false, false);
        else Modals.openSettings(sharedActions);
      },
    });

    DeckView.init({
      onActiveChange: (entry) => updateTopTitleOnly(entry),
      onOpenStats: openStatsFlow,
      onOpenDetail: (id, rect) => DeckView.openCardDetail(id, sharedActions, rect),
      onDetailStateChange: (isOpen) => {
        LiquidDock.setHidden(isOpen || Modals.isOpen());
        const deckEl = document.getElementById('view-deck');
        const listEl = document.getElementById('view-list');
        if (deckEl) deckEl.classList.toggle('under-detail', !!isOpen);
        if (listEl) listEl.classList.toggle('under-detail', !!isOpen);
        renderTopBar();
      },
    });

    ListView.init({
      onOpenDetail: (id) => DeckView.openCardDetail(id, sharedActions, null),
      onOpenSecurityVerify: openSecurityVerify,
      onBatchExportCalendar: (ids) => {
        const state = Store.getState();
        const target = state.tasks.find((t) => ids.includes(t.id) && Number.isFinite(Logic.parseDueMs(t.dueAt)));
        if (target) exportTaskToCalendar(target);
        else Store.showToast('所选任务未设置截止时间', false);
      },
    });

    bindUiControls();

    Store.subscribe(() => {
      renderTopBar();
      syncDockState();
      if (activeTab === 0) DeckView.render();
      else ListView.render();
      if (DeckView.isDetailOpen()) DeckView.refreshOpenDetail();
    });

    Store.emit();

    if (!Store.isPrivacyAccepted()) {
      Modals.openPrivacyGate(() => {
        startForegroundAutoSync();
        Store.syncNativeSchedulers();
      });
    } else {
      startForegroundAutoSync();
      Store.syncNativeSchedulers();
    }
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', bootstrap);
  else bootstrap();
})();
