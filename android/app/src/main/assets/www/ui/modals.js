/**
 * Complete Bottom Sheet & Modal Suite (v5.0.1)
 * - First-launch Privacy Consent Gate + Full Legal Doc Reader
 * - Collectible Pass Detail Sheet (swipe-down dismiss, progress slider, calendar, Chaoxing deep-open)
 * - Quick Add & Full Task Editor
 * - Focus Timer (Pomodoro with native notification completion)
 * - Chaoxing Password/SMS Login, Inline QR Polling, Notices Inbox
 * - Full Settings Panel (Chaoxing 4-way auth, JobScheduler auto-sync, AlarmManager reminders, SAF backup)
 */
(function () {
  'use strict';

  const Bridge = window.AndroidBridge || null;
  let activeCleanup = null;
  let modalBlocking = false;
  let modalOpen = false;
  let currentModalKey = '';

  function cleanupActive() {
    if (typeof activeCleanup === 'function') {
      try { activeCleanup(); } catch (_) {}
      activeCleanup = null;
    }
  }

  function closeModal() {
    cleanupActive();
    const root = document.getElementById('modal-root');
    if (root) {
      root.classList.add('hidden');
      root.classList.remove('center-modal');
      root.innerHTML = '';
    }
    modalOpen = false;
    modalBlocking = false;
    currentModalKey = '';
    if (window.CD.LiquidDock && !(window.CD.DeckView && window.CD.DeckView.isDetailOpen())) {
      window.CD.LiquidDock.setHidden(false);
    }
  }

  function presentModal(html, opts) {
    cleanupActive();
    const options = opts || {};
    const root = document.getElementById('modal-root');
    if (!root) return null;
    if (window.CD.LiquidDock) window.CD.LiquidDock.setHidden(true);
    root.innerHTML = html;
    root.classList.remove('hidden');
    root.classList.toggle('center-modal', !!options.centered);
    modalOpen = true;
    modalBlocking = !!options.blocking;
    currentModalKey = options.key || '';
    activeCleanup = options.onCleanup || null;

    root.onclick = (e) => {
      if (e.target === root && options.closeOnBackdrop !== false && !modalBlocking) {
        closeModal();
      }
    };
    return root;
  }

  function toDateTimeLocal(iso) {
    const ms = window.CD.Logic.parseDueMs(iso);
    if (!Number.isFinite(ms)) return '';
    const d = new Date(ms);
    const p = window.CD.Logic.pad2;
    return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
  }

  function fromDateTimeLocal(val) {
    if (!val) return '';
    const ms = Date.parse(val);
    return Number.isFinite(ms) ? new Date(ms).toISOString() : '';
  }

  // ==================== 1. Privacy Gate & Legal Doc Viewer ====================
  function openLegalDoc(kind, onBack) {
    const Docs = window.CD.PrivacyDocs;
    const esc = window.CD.Logic.escapeHtml;
    const sectionsHtml = Docs.sections(kind).map((s) => `
      <div class="legal-section">
        <div class="legal-heading">${esc(s.heading)}</div>
        <div class="legal-text">${esc(s.body)}</div>
      </div>
    `).join('');

    presentModal(`
      <div class="sheet" id="legal-sheet">
        <div class="sheet-handle-zone" id="legal-handle"><div class="sheet-handle"></div></div>
        <div class="sheet-header">
          <div class="sheet-title">${esc(Docs.title(kind))}</div>
          <button class="sheet-close" id="btn-legal-close" aria-label="关闭">${window.CD.Icons.svg('close', 16)}</button>
        </div>
        <div class="sheet-body">
          <div class="status-box">${esc(Docs.intro(kind)).replace(/\n/g, '<br>')}</div>
          ${sectionsHtml}
        </div>
        <div class="sheet-footer">
          <button class="btn ink flex1" id="btn-legal-ok">我已知晓</button>
        </div>
      </div>
    `, { closeOnBackdrop: !onBack, blocking: !!onBack, key: 'legal' });

    const done = () => {
      if (typeof onBack === 'function') onBack();
      else closeModal();
    };
    const sh = document.getElementById('legal-sheet');
    const hd = document.getElementById('legal-handle');
    if (hd && sh && !onBack) window.CD.Motion.attachSheetDismissDrag(hd, sh, done);
    document.getElementById('btn-legal-close').onclick = done;
    document.getElementById('btn-legal-ok').onclick = done;
  }

  function openPrivacyGate(onAccepted) {
    presentModal(`
      <div class="privacy-card">
        <span class="privacy-badge">本地优先 · 隐私合规</span>
        <div class="privacy-title">欢迎使用「差点忘了」</div>
        <div class="privacy-body">
          开始使用前，请先阅读并同意
          <button class="link-inline" id="btn-read-privacy">《隐私政策》</button>
          与
          <button class="link-inline" id="btn-read-agreement">《用户协议》</button>。
        </div>
        <div class="privacy-bullets">
          <div>• <b>100% 本地存储</b>：任务、每日统计与备份仅留在你的设备，无自建云端服务器。</div>
          <div>• <b>只读直连学习通</b>：仅在你主动登录后访问官方 HTTPS 域名同步课程任务，绝不代签或提交。</div>
          <div>• <b>按需系统权限</b>：通知/闹钟用于截止提醒，震动用于底部 Dock 切换与上滑完成的触感反馈，日历与备份由系统调起。</div>
        </div>
        <button class="btn ink" id="btn-privacy-accept">同意并继续</button>
        <button class="btn ghost" id="btn-privacy-decline">不同意并退出</button>
      </div>
    `, { centered: true, blocking: true, closeOnBackdrop: false, key: 'privacy-gate' });

    document.getElementById('btn-read-privacy').onclick = () => openLegalDoc('privacy', () => openPrivacyGate(onAccepted));
    document.getElementById('btn-read-agreement').onclick = () => openLegalDoc('agreement', () => openPrivacyGate(onAccepted));
    document.getElementById('btn-privacy-accept').onclick = () => {
      window.CD.Store.acceptPrivacyPolicy();
      closeModal();
      if (typeof onAccepted === 'function') onAccepted();
    };
    document.getElementById('btn-privacy-decline').onclick = () => {
      if (Bridge && Bridge.exitApp) Bridge.exitApp();
      else window.CD.Store.showToast('未同意隐私政策，请关闭应用', false);
    };
  }

  // ==================== 2. Pass Detail Sheet ====================
  function openPassDetail(taskId, actions) {
    const Logic = window.CD.Logic;
    const esc = Logic.escapeHtml;
    const state = window.CD.Store.getState();
    const t = state.tasks.find((x) => x.id === taskId);
    if (!t) return;

    const done = Logic.isTaskDone(t);
    const theme = Logic.taskThemeKey(t, 0);
    const dueMs = Logic.parseDueMs(t.dueAt);
    const startMs = Logic.parseDueMs(t.startAt);
    const score = Logic.taskScoreText(t);
    const cd = Logic.countdownText(t);
    const prog = Math.min(100, Math.max(0, Number(t.progress) || 0));
    let confirmDel = false;

    presentModal(`
      <div class="sheet" id="detail-sheet">
        <div class="sheet-handle-zone" id="detail-handle"><div class="sheet-handle"></div></div>
        <div class="sheet-header">
          <div class="sheet-title">任务票卡详情</div>
          <button class="sheet-close" id="btn-detail-close" aria-label="关闭">${window.CD.Icons.svg('close', 16)}</button>
        </div>
        <div class="sheet-body">
          <div class="detail-banner theme-${theme}">
            <div class="row-wrap">
              <span class="card-pill">${esc(Logic.kindLabel(t))}</span>
              ${t.course ? `<span class="card-pill">${esc(t.course)}</span>` : ''}
              ${score ? `<span class="card-pill">${esc(score)}</span>` : ''}
              ${t.sourceStatus ? `<span class="card-pill">${esc(t.sourceStatus)}</span>` : ''}
            </div>
            <div class="detail-banner-title">${esc(t.title)}</div>
            <div class="detail-banner-sub">${Number.isFinite(dueMs) ? esc(Logic.formatFullDateTime(dueMs) + (cd ? ' · ' + cd : '')) : '未设置截止时间'}</div>
          </div>

          <div class="group-card">
            <div class="setting-row">
              <span class="setting-name">推进进度</span>
              <span id="detail-prog-label" style="font-weight:800;font-variant-numeric:tabular-nums">${prog}%</span>
            </div>
            <input type="range" id="detail-prog-slider" class="range-slider" min="0" max="100" step="5" value="${prog}" />
            <div class="row-wrap">
              <button class="btn sm ${t.pinned ? 'ink' : 'tonal'}" id="btn-detail-pin">${window.CD.Icons.svg('pin', 13)} ${t.pinned ? '已置顶' : '置顶'}</button>
              <button class="btn sm tonal" id="btn-detail-focus">${window.CD.Icons.svg('timer', 13)} 专注 25m</button>
              <button class="btn sm tonal" id="btn-detail-defer">+1 天</button>
              <button class="btn sm tonal" id="btn-detail-cal">${window.CD.Icons.svg('calendar', 13)} 写入日历</button>
            </div>
          </div>

          <div class="group-card">
            <span class="group-title">结构化信息</span>
            ${t.semester ? `<div class="setting-row"><span class="setting-desc">学期</span><span class="setting-name" style="font-size:13px">${esc(t.semester)}</span></div>` : ''}
            ${Number.isFinite(startMs) ? `<div class="setting-row"><span class="setting-desc">开始时间</span><span class="setting-name" style="font-size:13px">${esc(Logic.formatFullDateTime(startMs))}</span></div>` : ''}
            <div class="setting-row"><span class="setting-desc">来源</span><span class="setting-name" style="font-size:13px">${t.source === 'chaoxing' ? '学习通只读同步' : '本地创建'}</span></div>
            ${t.note ? `<div class="divider"></div><div class="legal-text">${esc(t.note)}</div>` : ''}
          </div>

          ${t.source === 'chaoxing' ? `<button class="btn tonal" id="btn-detail-cx">在学习通官方页面打开 ↗</button>` : ''}
        </div>
        <div class="sheet-footer">
          <button class="btn danger" id="btn-detail-del">删除</button>
          <button class="btn tonal" id="btn-detail-edit">编辑</button>
          <button class="btn ${done ? 'tonal' : 'teal'} flex1" id="btn-detail-toggle">${done ? '恢复待办' : `${window.CD.Icons.svg('check', 15)} 标记完成`}</button>
        </div>
      </div>
    `, { closeOnBackdrop: true, key: 'detail' });

    const sh = document.getElementById('detail-sheet');
    const hd = document.getElementById('detail-handle');
    if (hd && sh) window.CD.Motion.attachSheetDismissDrag(hd, sh, closeModal);
    document.getElementById('btn-detail-close').onclick = closeModal;

    const slider = document.getElementById('detail-prog-slider');
    const lbl = document.getElementById('detail-prog-label');
    slider.oninput = () => { lbl.textContent = `${slider.value}%`; };
    slider.onchange = () => {
      window.CD.Store.updateTaskProgress(t.id, Number(slider.value));
      if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
    };

    document.getElementById('btn-detail-pin').onclick = () => {
      window.CD.Store.toggleTaskPin(t.id);
      openPassDetail(t.id, actions);
    };
    document.getElementById('btn-detail-focus').onclick = () => openFocusTimer(t);
    document.getElementById('btn-detail-defer').onclick = () => {
      window.CD.Store.deferTaskOneDay(t.id);
      openPassDetail(t.id, actions);
    };
    document.getElementById('btn-detail-cal').onclick = () => {
      if (actions && actions.onExportCalendar) actions.onExportCalendar(t);
    };
    const cxBtn = document.getElementById('btn-detail-cx');
    if (cxBtn) {
      cxBtn.onclick = () => {
        const url = window.ChaoxingParse ? window.ChaoxingParse.fallbackChaoxingUrl(t) : 'https://i.chaoxing.com/base';
        if (Bridge && Bridge.openChaoxingOverlay) Bridge.openChaoxingOverlay(url, t.title || '学习通任务', 'task');
      };
    }
    document.getElementById('btn-detail-edit').onclick = () => openTaskEditor(t);
    document.getElementById('btn-detail-toggle').onclick = () => {
      if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
      window.CD.Store.toggleTaskDone(t.id);
      closeModal();
    };
    const delBtn = document.getElementById('btn-detail-del');
    delBtn.onclick = () => {
      if (!confirmDel) {
        confirmDel = true;
        delBtn.textContent = '确认删除';
        delBtn.className = 'btn danger-solid';
        return;
      }
      window.CD.Store.deleteTask(t.id);
      closeModal();
    };
  }

  // ==================== 3. Quick Add & Full Task Editor ====================
  function openQuickAdd() {
    const Logic = window.CD.Logic;
    let selectedType = '作业';
    let duePreset = 'tomorrow';

    function computePresetIso(preset) {
      if (preset === 'none') return '';
      const d = new Date();
      if (preset === 'today') d.setHours(23, 59, 0, 0);
      else if (preset === 'tomorrow') { d.setDate(d.getDate() + 1); d.setHours(23, 59, 0, 0); }
      else if (preset === '3days') { d.setDate(d.getDate() + 3); d.setHours(23, 59, 0, 0); }
      return d.toISOString();
    }

    presentModal(`
      <div class="sheet" id="qa-sheet">
        <div class="sheet-handle-zone" id="qa-handle"><div class="sheet-handle"></div></div>
        <div class="sheet-header">
          <div class="sheet-title">快速添加票卡</div>
          <button class="sheet-close" id="btn-qa-close" aria-label="关闭">${window.CD.Icons.svg('close', 16)}</button>
        </div>
        <div class="sheet-body">
          <div class="field">
            <label class="field-label">任务标题</label>
            <input id="qa-title" class="input" placeholder="例如：高等数学第三章课后习题" autofocus />
          </div>
          <div class="field">
            <label class="field-label">课程名称（选填）</label>
            <input id="qa-course" class="input" placeholder="例如：高等数学" />
          </div>
          <div class="field">
            <label class="field-label">类型</label>
            <div class="row-wrap" id="qa-types">
              ${Logic.TASK_TYPES.map((tp) => `<button class="filter-chip ${tp === selectedType ? 'active' : ''}" data-type="${tp}">${tp}</button>`).join('')}
            </div>
          </div>
          <div class="field">
            <label class="field-label">截止时间预设</label>
            <div class="row-wrap" id="qa-dues">
              <button class="filter-chip" data-due="today">今天 23:59</button>
              <button class="filter-chip active" data-due="tomorrow">明天 23:59</button>
              <button class="filter-chip" data-due="3days">3 天后</button>
              <button class="filter-chip" data-due="none">无截止</button>
            </div>
          </div>
        </div>
        <div class="sheet-footer">
          <button class="btn tonal" id="btn-qa-full">完整编辑</button>
          <button class="btn ink flex1" id="btn-qa-save">添加票卡</button>
        </div>
      </div>
    `, { closeOnBackdrop: true, key: 'quick-add' });

    const sh = document.getElementById('qa-sheet');
    const hd = document.getElementById('qa-handle');
    if (hd && sh) window.CD.Motion.attachSheetDismissDrag(hd, sh, closeModal);
    document.getElementById('btn-qa-close').onclick = closeModal;

    document.getElementById('qa-types').onclick = (e) => {
      const b = e.target.closest('[data-type]');
      if (!b) return;
      selectedType = b.dataset.type;
      document.querySelectorAll('#qa-types [data-type]').forEach((x) => x.classList.toggle('active', x.dataset.type === selectedType));
    };
    document.getElementById('qa-dues').onclick = (e) => {
      const b = e.target.closest('[data-due]');
      if (!b) return;
      duePreset = b.dataset.due;
      document.querySelectorAll('#qa-dues [data-due]').forEach((x) => x.classList.toggle('active', x.dataset.due === duePreset));
    };

    document.getElementById('btn-qa-full').onclick = () => {
      const title = document.getElementById('qa-title').value.trim();
      const course = document.getElementById('qa-course').value.trim();
      openTaskEditor({ title, course, type: selectedType, dueAt: computePresetIso(duePreset) }, true);
    };

    document.getElementById('btn-qa-save').onclick = () => {
      const title = document.getElementById('qa-title').value.trim();
      if (!title) { window.CD.Store.showToast('请输入任务标题', false); return; }
      const now = new Date().toISOString();
      window.CD.Store.upsertTask({
        id: Logic.newId(),
        title,
        course: document.getElementById('qa-course').value.trim(),
        type: selectedType,
        semester: '',
        courseKey: '',
        startAt: '',
        dueAt: computePresetIso(duePreset),
        publishedAt: now,
        progress: 0,
        done: false,
        note: '',
        source: 'local',
        sourceKind: '',
        sourceId: '',
        sourceStatus: '',
        sourceUrl: '',
        webUrl: '',
        manualOverride: false,
        pinned: false,
        createdAt: now,
        updatedAt: now,
      });
      if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
      closeModal();
      window.CD.Store.showToast(`已添加「${title}」`, false);
    };
  }

  function openTaskEditor(existing, isDraft) {
    const Logic = window.CD.Logic;
    const esc = Logic.escapeHtml;
    const isEdit = !!(existing && existing.id && !isDraft);
    let selectedType = (existing && existing.type) || '作业';
    let pinned = !!(existing && existing.pinned);
    const progInit = existing ? (Number(existing.progress) || 0) : 0;

    presentModal(`
      <div class="sheet" id="ed-sheet">
        <div class="sheet-handle-zone" id="ed-handle"><div class="sheet-handle"></div></div>
        <div class="sheet-header">
          <div class="sheet-title">${isEdit ? '编辑任务票卡' : '新建任务票卡'}</div>
          <button class="sheet-close" id="btn-ed-close" aria-label="关闭">${window.CD.Icons.svg('close', 16)}</button>
        </div>
        <div class="sheet-body">
          <div class="field">
            <label class="field-label">任务标题 *</label>
            <input id="ed-title" class="input" value="${esc(existing && existing.title || '')}" placeholder="输入任务名称" />
          </div>
          <div class="grid-2">
            <div class="field">
              <label class="field-label">课程名称</label>
              <input id="ed-course" class="input" value="${esc(existing && existing.course || '')}" placeholder="课程名" />
            </div>
            <div class="field">
              <label class="field-label">学期标签</label>
              <input id="ed-sem" class="input" value="${esc(existing && existing.semester || '')}" placeholder="如 2026秋" />
            </div>
          </div>
          <div class="field">
            <label class="field-label">类型</label>
            <div class="row-wrap" id="ed-types">
              ${Logic.TASK_TYPES.map((tp) => `<button class="filter-chip ${tp === selectedType ? 'active' : ''}" data-type="${tp}">${tp}</button>`).join('')}
            </div>
          </div>
          <div class="grid-2">
            <div class="field">
              <label class="field-label">开始时间</label>
              <input id="ed-start" type="datetime-local" class="input" value="${toDateTimeLocal(existing && existing.startAt)}" />
            </div>
            <div class="field">
              <label class="field-label">截止时间</label>
              <input id="ed-due" type="datetime-local" class="input" value="${toDateTimeLocal(existing && existing.dueAt)}" />
            </div>
          </div>
          <div class="group-card">
            <div class="setting-row">
              <span class="setting-name">当前进度</span>
              <span id="ed-prog-val" style="font-weight:800">${progInit}%</span>
            </div>
            <input id="ed-prog" type="range" class="range-slider" min="0" max="100" step="5" value="${progInit}" />
            <div class="divider"></div>
            <div class="setting-row">
              <span class="setting-name">置顶到卡堆最前</span>
              <button class="switch ${pinned ? 'on' : ''}" id="ed-pin"></button>
            </div>
          </div>
          <div class="field">
            <label class="field-label">备注</label>
            <textarea id="ed-note" class="textarea" placeholder="考场地点、提交要求或复习重点…">${esc(existing && existing.note || '')}</textarea>
          </div>
        </div>
        <div class="sheet-footer">
          <button class="btn tonal" id="btn-ed-cancel">取消</button>
          <button class="btn ink flex1" id="btn-ed-save">保存</button>
        </div>
      </div>
    `, { closeOnBackdrop: true, key: 'editor' });

    const sh = document.getElementById('ed-sheet');
    const hd = document.getElementById('ed-handle');
    if (hd && sh) window.CD.Motion.attachSheetDismissDrag(hd, sh, closeModal);
    document.getElementById('btn-ed-close').onclick = closeModal;
    document.getElementById('btn-ed-cancel').onclick = closeModal;

    document.getElementById('ed-types').onclick = (e) => {
      const b = e.target.closest('[data-type]');
      if (!b) return;
      selectedType = b.dataset.type;
      document.querySelectorAll('#ed-types [data-type]').forEach((x) => x.classList.toggle('active', x.dataset.type === selectedType));
    };
    const progSlider = document.getElementById('ed-prog');
    progSlider.oninput = () => { document.getElementById('ed-prog-val').textContent = `${progSlider.value}%`; };
    const pinBtn = document.getElementById('ed-pin');
    pinBtn.onclick = () => { pinned = !pinned; pinBtn.classList.toggle('on', pinned); };

    document.getElementById('btn-ed-save').onclick = () => {
      const title = document.getElementById('ed-title').value.trim();
      if (!title) { window.CD.Store.showToast('请输入任务标题', false); return; }
      const now = new Date().toISOString();
      const prog = Number(progSlider.value) || 0;
      const item = Object.assign({
        id: Logic.newId(),
        courseKey: '',
        publishedAt: now,
        source: 'local',
        sourceKind: '',
        sourceId: '',
        sourceStatus: '',
        sourceUrl: '',
        webUrl: '',
        createdAt: now,
      }, isEdit ? existing : {}, {
        title,
        course: document.getElementById('ed-course').value.trim(),
        semester: document.getElementById('ed-sem').value.trim(),
        type: selectedType,
        startAt: fromDateTimeLocal(document.getElementById('ed-start').value),
        dueAt: fromDateTimeLocal(document.getElementById('ed-due').value),
        progress: prog,
        done: prog >= 100,
        pinned,
        note: document.getElementById('ed-note').value.trim(),
        manualOverride: isEdit && existing.source === 'chaoxing' ? true : !!(existing && existing.manualOverride),
        updatedAt: now,
      });
      window.CD.Store.upsertTask(item);
      if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
      closeModal();
      window.CD.Store.showToast(isEdit ? '已保存修改' : `已新建「${title}」`, false);
    };
  }

  // ==================== 4. Focus Timer ====================
  function openFocusTimer(task) {
    const Logic = window.CD.Logic;
    const esc = Logic.escapeHtml;
    let totalSec = 25 * 60;
    let remSec = totalSec;
    let running = false;
    let timer = null;

    function fmt(s) {
      const m = Math.floor(s / 60), r = s % 60;
      return `${Logic.pad2(m)}:${Logic.pad2(r)}`;
    }

    const r = 78;
    const circum = 2 * Math.PI * r;

    presentModal(`
      <div class="dialog-card" id="focus-sheet">
        <div class="setting-row">
          <div class="sheet-title">专注计时</div>
          <button class="sheet-close" id="btn-focus-close" aria-label="关闭">${window.CD.Icons.svg('close', 16)}</button>
        </div>
        ${task ? `<div class="status-box">当前聚焦：<b>${esc(task.title)}</b>${task.course ? ' · ' + esc(task.course) : ''}</div>` : ''}
        <div class="row-wrap" style="justify-content:center" id="focus-presets">
          <button class="filter-chip" data-min="15">15 分钟</button>
          <button class="filter-chip active" data-min="25">25 分钟</button>
          <button class="filter-chip" data-min="45">45 分钟</button>
          <button class="filter-chip" data-min="60">60 分钟</button>
        </div>
        <div class="focus-display">
          <div class="focus-ring-wrap">
            <svg class="focus-ring-svg" width="176" height="176" viewBox="0 0 176 176">
              <circle class="focus-ring-bg" cx="88" cy="88" r="${r}"></circle>
              <circle class="focus-ring-fg" id="focus-ring-arc" cx="88" cy="88" r="${r}"
                stroke-dasharray="${circum.toFixed(1)}"
                stroke-dashoffset="${circum.toFixed(1)}"></circle>
            </svg>
            <div id="focus-clock" class="focus-clock">${fmt(remSec)}</div>
          </div>
          <div class="row-wrap">
            <button class="btn ink" id="btn-focus-start" style="min-width:130px">开始专注</button>
            <button class="btn tonal" id="btn-focus-reset">重置</button>
          </div>
        </div>
        ${task && !Logic.isTaskDone(task) ? `
          <div class="row-wrap">
            <button class="btn sm tonal flex1" id="btn-focus-boost">进度 +25%</button>
            <button class="btn sm teal flex1" id="btn-focus-done">${window.CD.Icons.svg('check', 15)} 标记完成</button>
          </div>
        ` : ''}
      </div>
    `, {
      centered: true,
      closeOnBackdrop: true,
      key: 'focus',
      onCleanup: () => { if (timer) { clearInterval(timer); timer = null; } }
    });

    const sh = document.getElementById('focus-sheet');
    const hd = document.getElementById('focus-handle');
    if (hd && sh) window.CD.Motion.attachSheetDismissDrag(hd, sh, closeModal);
    document.getElementById('btn-focus-close').onclick = closeModal;

    const clockEl = document.getElementById('focus-clock');
    const arcEl = document.getElementById('focus-ring-arc');
    const startBtn = document.getElementById('btn-focus-start');

    function syncFocusRing() {
      if (!arcEl) return;
      const frac = totalSec > 0 ? Math.max(0, Math.min(1, 1 - remSec / totalSec)) : 0;
      arcEl.style.strokeDashoffset = (circum * (1 - frac)).toFixed(1);
      arcEl.classList.toggle('done', remSec <= 0);
    }

    function stopTick() {
      running = false;
      if (timer) { clearInterval(timer); timer = null; }
      if (startBtn) startBtn.textContent = remSec < totalSec && remSec > 0 ? '继续专注' : '开始专注';
    }

    document.getElementById('focus-presets').onclick = (e) => {
      const b = e.target.closest('[data-min]');
      if (!b) return;
      stopTick();
      totalSec = Number(b.dataset.min) * 60;
      remSec = totalSec;
      clockEl.textContent = fmt(remSec);
      syncFocusRing();
      document.querySelectorAll('#focus-presets [data-min]').forEach((x) => x.classList.toggle('active', x === b));
    };

    startBtn.onclick = () => {
      if (running) { stopTick(); return; }
      if (remSec <= 0) { remSec = totalSec; syncFocusRing(); }
      running = true;
      startBtn.textContent = '暂停';
      timer = setInterval(() => {
        remSec--;
        if (clockEl) clockEl.textContent = fmt(Math.max(0, remSec));
        syncFocusRing();
        if (remSec <= 0) {
          stopTick();
          if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
          if (Bridge && Bridge.showNotification) {
            Bridge.showNotification('专注时间到！', task ? `已完成「${task.title}」一轮专注` : '恭喜完成一轮深度专注，休息一下吧');
          }
          window.CD.Store.showToast('本轮专注已完成！', false);
        }
      }, 1000);
    };

    document.getElementById('btn-focus-reset').onclick = () => {
      stopTick();
      remSec = totalSec;
      clockEl.textContent = fmt(remSec);
      syncFocusRing();
    };

    const boostBtn = document.getElementById('btn-focus-boost');
    if (boostBtn && task) {
      boostBtn.onclick = () => {
        const cur = window.CD.Store.getState().tasks.find((x) => x.id === task.id);
        if (!cur) return;
        const next = Math.min(100, Math.round(cur.progress || 0) + 25);
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        window.CD.Store.updateTaskProgress(task.id, next);
        window.CD.Store.showToast(`进度已推进至 ${next}%`, false);
        if (next >= 100) closeModal();
      };
    }

    const doneBtn = document.getElementById('btn-focus-done');
    if (doneBtn && task) {
      doneBtn.onclick = () => {
        if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
        window.CD.Store.toggleTaskDone(task.id);
        closeModal();
      };
    }
  }

  // ==================== 5. Notices Inbox Modal ====================
  function openNoticesModal() {
    const Logic = window.CD.Logic;
    const esc = Logic.escapeHtml;
    const notices = window.CD.Store.getState().notices || [];

    const bodyHtml = notices.length === 0
      ? '<div class="empty-state"><h4>暂无学习通收件箱消息</h4><p>连接学习通并执行同步后，课程公告、作业通知与考试提醒会汇总在这里。</p></div>'
      : notices.map((n, i) => `
          <div class="notice-card">
            <div class="notice-title">${esc(n.title || '学习通通知')}</div>
            ${n.content ? `<div class="notice-body">${esc(n.content)}</div>` : ''}
            <div class="notice-meta">
              <span>${esc(n.sender || '学习通')}</span>
              <span>${esc(n.timeText || (n.at ? Logic.formatFullDateTime(n.at * 1000) : ''))}</span>
            </div>
            ${n.url ? `<button class="btn sm tonal" data-notice-idx="${i}" style="align-self:flex-start;margin-top:4px">查看原文 ↗</button>` : ''}
          </div>
        `).join('');

    presentModal(`
      <div class="sheet" id="notices-sheet">
        <div class="sheet-handle-zone" id="notices-handle"><div class="sheet-handle"></div></div>
        <div class="sheet-header">
          <div class="sheet-title">学习通消息收件箱 (${notices.length})</div>
          <button class="sheet-close" id="btn-notices-close" aria-label="关闭">${window.CD.Icons.svg('close', 16)}</button>
        </div>
        <div class="sheet-body" id="notices-body">${bodyHtml}</div>
      </div>
    `, { closeOnBackdrop: true, key: 'notices' });

    const sh = document.getElementById('notices-sheet');
    const hd = document.getElementById('notices-handle');
    if (hd && sh) window.CD.Motion.attachSheetDismissDrag(hd, sh, closeModal);
    document.getElementById('btn-notices-close').onclick = closeModal;
    document.getElementById('notices-body').onclick = (e) => {
      const b = e.target.closest('[data-notice-idx]');
      if (!b) return;
      const n = notices[Number(b.dataset.noticeIdx)];
      if (n && n.url && Bridge && Bridge.openChaoxingOverlay) {
        Bridge.openChaoxingOverlay(n.url, n.title || '学习通消息', 'task');
      }
    };
  }

  // ==================== 6. Chaoxing Password & SMS Login Sheet ====================
  function openPasswordSmsLogin(initialTab, actions) {
    let tab = initialTab === 'sms' ? 'sms' : 'pwd';
    let smsCountdown = 0;
    let smsTimer = null;
    let agreed = true;

    function showAuthError(errEl, verifyCta, message) {
      if (!errEl) return;
      const msg = message || '登录失败';
      errEl.textContent = msg;
      errEl.classList.remove('hidden');
      if (verifyCta) {
        const needsVerify = /安全验证|9010|滑块|限制访问|二次验证|人机/.test(msg);
        verifyCta.classList.toggle('hidden', !needsVerify);
      }
    }

    function renderForm() {
      const body = document.getElementById('cx-auth-body');
      if (!body) return;
      if (tab === 'pwd') {
        body.innerHTML = `
          <div class="field">
            <label class="field-label">手机号 / 学习通账号</label>
            <input id="cx-pwd-user" class="input" placeholder="输入手机号或超星号" autocomplete="username" />
          </div>
          <div class="field">
            <label class="field-label">密码（仅内存 AES 加密直传官方接口）</label>
            <input id="cx-pwd-pass" type="password" class="input" placeholder="输入登录密码" autocomplete="current-password" />
          </div>
          <label style="display:flex;gap:8px;align-items:flex-start;font-size:12px;color:var(--text-sec);line-height:1.5;cursor:pointer">
            <input type="checkbox" id="cx-auth-agree" ${agreed ? 'checked' : ''} style="margin-top:3px;accent-color:var(--accent)" />
            <span>我已了解：本应用仅在本机直连学习通官方 HTTPS，不保存密码或验证码，同步仅只读课程任务。</span>
          </label>
          <div id="cx-auth-err" class="status-box warn hidden"></div>
          <button class="btn accent hidden" id="btn-cx-err-verify">去官方登录页完成验证 ›</button>
          <button class="btn ink" id="btn-cx-pwd-submit">登录并同步</button>
          <button class="btn ghost" id="btn-cx-fallback-web">遇到滑块或人机验证？改用官方登录页 ›</button>
        `;
        const agreeBox = document.getElementById('cx-auth-agree');
        if (agreeBox) agreeBox.onchange = () => { agreed = !!agreeBox.checked; };
        const verifyCta = document.getElementById('btn-cx-err-verify');
        if (verifyCta) {
          verifyCta.onclick = () => {
            closeModal();
            if (actions && actions.onOpenWebLogin) actions.onOpenWebLogin();
          };
        }
        document.getElementById('btn-cx-pwd-submit').onclick = async () => {
          const u = document.getElementById('cx-pwd-user').value.trim();
          const p = document.getElementById('cx-pwd-pass').value;
          const errEl = document.getElementById('cx-auth-err');
          const btn = document.getElementById('btn-cx-pwd-submit');
          errEl.classList.add('hidden');
          if (verifyCta) verifyCta.classList.add('hidden');
          if (!agreed) {
            showAuthError(errEl, verifyCta, '请先勾选了解学习通直连说明');
            return;
          }
          btn.disabled = true;
          btn.textContent = '正在直连学习通…';
          try {
            const msg = await window.ChaoxingEngine.loginByPassword(u, p);
            closeModal();
            window.CD.Store.showToast(msg, false);
            if (actions && actions.onConnected) actions.onConnected();
          } catch (err) {
            showAuthError(errEl, verifyCta, err.message || '登录失败');
          } finally {
            btn.disabled = false;
            btn.textContent = '登录并同步';
          }
        };
      } else {
        body.innerHTML = `
          <div class="field">
            <label class="field-label">11 位手机号</label>
            <div style="display:flex;gap:8px">
              <input id="cx-sms-phone" class="input" inputmode="numeric" maxlength="11" placeholder="输入手机号" style="flex:1" />
              <button class="btn tonal" id="btn-cx-send-sms" style="white-space:nowrap">${smsCountdown > 0 ? smsCountdown + 's' : '获取验证码'}</button>
            </div>
          </div>
          <div class="field">
            <label class="field-label">6 位短信验证码</label>
            <input id="cx-sms-code" class="input" inputmode="numeric" maxlength="6" placeholder="输入 6 位验证码" />
          </div>
          <label style="display:flex;gap:8px;align-items:flex-start;font-size:12px;color:var(--text-sec);line-height:1.5;cursor:pointer">
            <input type="checkbox" id="cx-auth-agree" ${agreed ? 'checked' : ''} style="margin-top:3px;accent-color:var(--accent)" />
            <span>我已了解：本应用仅在本机直连学习通官方 HTTPS，不保存密码或验证码，同步仅只读课程任务。</span>
          </label>
          <div id="cx-auth-err" class="status-box warn hidden"></div>
          <button class="btn accent hidden" id="btn-cx-err-verify">去官方登录页完成验证 ›</button>
          <button class="btn ink" id="btn-cx-sms-submit">短信登录并同步</button>
          <button class="btn ghost" id="btn-cx-fallback-web">遇到滑块或人机验证？改用官方登录页 ›</button>
        `;
        const agreeBox = document.getElementById('cx-auth-agree');
        if (agreeBox) agreeBox.onchange = () => { agreed = !!agreeBox.checked; };
        const verifyCta = document.getElementById('btn-cx-err-verify');
        if (verifyCta) {
          verifyCta.onclick = () => {
            closeModal();
            if (actions && actions.onOpenWebLogin) actions.onOpenWebLogin();
          };
        }
        const sendBtn = document.getElementById('btn-cx-send-sms');
        if (smsCountdown > 0) sendBtn.disabled = true;
        sendBtn.onclick = async () => {
          const phone = document.getElementById('cx-sms-phone').value.trim();
          const errEl = document.getElementById('cx-auth-err');
          errEl.classList.add('hidden');
          if (verifyCta) verifyCta.classList.add('hidden');
          sendBtn.disabled = true;
          try {
            const msg = await window.ChaoxingEngine.requestSmsCode(phone);
            window.CD.Store.showToast(msg, false);
            smsCountdown = 60;
            sendBtn.textContent = `${smsCountdown}s`;
            if (smsTimer) clearInterval(smsTimer);
            smsTimer = setInterval(() => {
              smsCountdown--;
              const b = document.getElementById('btn-cx-send-sms');
              if (smsCountdown <= 0) {
                clearInterval(smsTimer); smsTimer = null;
                if (b) { b.disabled = false; b.textContent = '获取验证码'; }
              } else if (b) {
                b.textContent = `${smsCountdown}s`;
              }
            }, 1000);
          } catch (err) {
            showAuthError(errEl, verifyCta, err.message || '验证码发送失败');
            sendBtn.disabled = false;
          }
        };
        document.getElementById('btn-cx-sms-submit').onclick = async () => {
          const phone = document.getElementById('cx-sms-phone').value.trim();
          const code = document.getElementById('cx-sms-code').value.trim();
          const errEl = document.getElementById('cx-auth-err');
          const btn = document.getElementById('btn-cx-sms-submit');
          errEl.classList.add('hidden');
          if (verifyCta) verifyCta.classList.add('hidden');
          if (!agreed) {
            showAuthError(errEl, verifyCta, '请先勾选了解学习通直连说明');
            return;
          }
          btn.disabled = true;
          btn.textContent = '正在验证…';
          try {
            const msg = await window.ChaoxingEngine.loginBySmsCode(phone, code);
            closeModal();
            window.CD.Store.showToast(msg, false);
            if (actions && actions.onConnected) actions.onConnected();
          } catch (err) {
            showAuthError(errEl, verifyCta, err.message || '短信登录失败');
          } finally {
            btn.disabled = false;
            btn.textContent = '短信登录并同步';
          }
        };
      }
      const fb = document.getElementById('btn-cx-fallback-web');
      if (fb) {
        fb.onclick = () => {
          closeModal();
          if (actions && actions.onOpenWebLogin) actions.onOpenWebLogin();
        };
      }
    }

    presentModal(`
      <div class="sheet" id="cx-auth-sheet">
        <div class="sheet-handle-zone" id="cx-auth-handle"><div class="sheet-handle"></div></div>
        <div class="sheet-header">
          <div class="sheet-title">学习通直连登录</div>
          <button class="sheet-close" id="btn-cx-auth-close" aria-label="关闭">${window.CD.Icons.svg('close', 16)}</button>
        </div>
        <div class="sheet-body">
          <div class="segmented" id="cx-auth-tabs">
            <button class="seg-item ${tab === 'pwd' ? 'active' : ''}" data-tab="pwd">账号密码</button>
            <button class="seg-item ${tab === 'sms' ? 'active' : ''}" data-tab="sms">短信验证码</button>
          </div>
          <div id="cx-auth-body" style="display:flex;flex-direction:column;gap:12px"></div>
        </div>
      </div>
    `, {
      closeOnBackdrop: true,
      key: 'cx-auth',
      onCleanup: () => { if (smsTimer) { clearInterval(smsTimer); smsTimer = null; } }
    });

    const sh = document.getElementById('cx-auth-sheet');
    const hd = document.getElementById('cx-auth-handle');
    if (hd && sh) window.CD.Motion.attachSheetDismissDrag(hd, sh, closeModal);
    document.getElementById('btn-cx-auth-close').onclick = closeModal;
    document.getElementById('cx-auth-tabs').onclick = (e) => {
      const b = e.target.closest('[data-tab]');
      if (!b) return;
      tab = b.dataset.tab;
      document.querySelectorAll('#cx-auth-tabs [data-tab]').forEach((x) => x.classList.toggle('active', x.dataset.tab === tab));
      renderForm();
    };
    renderForm();
  }

  // ==================== 7. Complete Settings Sheet ====================
  function openSettings(actions) {
    const Logic = window.CD.Logic;
    const esc = Logic.escapeHtml;
    const Store = window.CD.Store;
    const state = Store.getState();
    const s = state.settings;
    const cx = window.ChaoxingEngine;
    const connected = cx ? cx.isConnected() : false;
    const cooling = cx && cx.isBusyCoolingDown ? cx.isBusyCoolingDown() : false;
    const blocked = cx ? cx.hasSecurityBlock() : false;
    const bgLast = Bridge && Bridge.getLastBgSyncAt ? Bridge.getLastBgSyncAt() : '';
    const notifGranted = Bridge && Bridge.hasNotificationPermission ? Bridge.hasNotificationPermission() : true;

    let qrPollTimer = null;
    let confirmReset = false;

    function stopQrPoll() {
      if (qrPollTimer) { clearInterval(qrPollTimer); qrPollTimer = null; }
      if (cx) cx.abandonQrChallenge();
    }

    const cxKinds = [
      ['showChaoxingHomework', '作业'],
      ['showChaoxingExam', '考试'],
      ['showChaoxingChapter', '章节'],
      ['showChaoxingQuiz', '练习/测验'],
      ['showChaoxingTopic', '讨论'],
      ['showChaoxingSign', '签到'],
      ['showChaoxingNotice', '通知'],
    ];

    const ignoredCount = (s.ignoredTaskIds || []).length;
    const formatLocalStamp = (raw) => {
      const ms = Date.parse(raw || '');
      if (Number.isFinite(ms)) return Logic.formatDateTime(ms);
      return raw ? String(raw).slice(5, 16).replace('T', ' ') : '';
    };
    const lastSyncLabel = formatLocalStamp(s.lastSyncAt);
    const syncWarning = blocked || cooling || /同步失败|登录态已失效|尚未返回/.test(s.lastSyncSummary || '');
    const bgLastLabel = formatLocalStamp(bgLast);

    presentModal(`
      <div class="sheet" id="settings-sheet">
        <div class="sheet-handle-zone" id="settings-handle"><div class="sheet-handle"></div></div>
        <div class="sheet-body">
          <div class="sheet-header sticky-glass">
            <div class="sheet-title">设置与同步中心</div>
            <button class="sheet-close" id="btn-set-close" aria-label="关闭">${window.CD.Icons.svg('close', 16)}</button>
          </div>
          <!-- 1. Chaoxing Sync Center -->
          <div class="group-card">
            <div class="setting-row">
              <span class="group-title">学习通直连同步（只读）</span>
              <span class="tag ${cooling ? 'warn' : (blocked ? 'danger' : (connected ? 'teal' : ''))}">${cooling ? '限流冷静中' : (blocked ? '需安全验证' : (connected ? '已连接' : '未连接'))}</span>
            </div>
            ${s.lastSyncSummary ? `<div id="set-cx-status-box" class="status-box ${syncWarning ? (blocked && !cooling ? 'warn clickable' : 'warn') : 'ok'}">${esc(s.lastSyncSummary)}${lastSyncLabel ? ' · ' + esc(lastSyncLabel) : ''}</div>` : ''}
            ${bgLastLabel ? `<div class="setting-desc">后台最近巡检：${esc(bgLastLabel)}</div>` : ''}

            ${connected ? `
              ${(blocked && !cooling) ? `<button class="btn accent" id="btn-set-verify" style="width:100%">去完成学习通安全验证</button>` : ''}
              <div class="cx-action-grid">
                <button class="btn sm ink" id="btn-set-sync">智能同步</button>
                <button class="btn sm tonal" id="btn-set-deep-sync">深度全量</button>
                <button class="btn sm danger" id="btn-set-disconnect">断开会话</button>
              </div>
            ` : `
              <div class="grid-2">
                <button class="btn sm ink" id="btn-set-web-login">官方网页登录</button>
                <button class="btn sm tonal" id="btn-set-qr-login">扫码登录</button>
                <button class="btn sm tonal" id="btn-set-pwd-login">账号密码</button>
                <button class="btn sm tonal" id="btn-set-sms-login">短信验证码</button>
              </div>
            `}
            <div id="set-qr-box" class="qr-panel hidden">
              <img id="set-qr-img" class="qr-img" alt="学习通登录二维码" />
              <div id="set-qr-status" class="setting-desc" style="text-align:center">正在生成官方二维码…</div>
              <div class="row-wrap">
                <button class="btn sm tonal" id="btn-set-qr-refresh">刷新二维码</button>
                <button class="btn sm ghost" id="btn-set-qr-cancel">收起</button>
              </div>
            </div>

            <div class="divider"></div>
            <div class="setting-row">
              <div class="setting-info">
                <span class="setting-name">后台定时自动同步</span>
                <span class="setting-desc">Android JobScheduler 后台静默巡检新通知</span>
              </div>
              <button class="switch ${s.autoSyncEnabled ? 'on' : ''}" data-toggle="autoSyncEnabled"></button>
            </div>
            <div class="setting-row">
              <span class="setting-desc">后台同步间隔（分钟，30–1440）</span>
              <input id="set-sync-interval" type="number" min="30" max="1440" class="input" style="width:92px;padding:6px 10px;text-align:center" value="${Number(s.syncIntervalMinutes) || 60}" />
            </div>
            <div class="setting-row">
              <div class="setting-info">
                <span class="setting-name">同步到新任务时推送通知</span>
                <span class="setting-desc">发现新作业或考试时系统通知提醒</span>
              </div>
              <button class="switch ${s.notifyNewTasksEnabled ? 'on' : ''}" data-toggle="notifyNewTasksEnabled"></button>
            </div>

            <div class="divider"></div>
            <div class="setting-desc">学习通同步类型显示开关</div>
            <div class="row-wrap" id="set-cx-kinds">
              ${cxKinds.map(([k, lbl]) => `<button class="filter-chip ${s[k] ? 'active' : ''}" data-cx-kind="${k}">${lbl}</button>`).join('')}
            </div>

            <div class="divider"></div>
            <div class="setting-row">
              <div class="setting-info">
                <span class="setting-name">按日期范围筛选展示</span>
                <span class="setting-desc">仅显示指定起止日期内的任务</span>
              </div>
              <button class="switch ${s.dateRangeEnabled ? 'on' : ''}" data-toggle="dateRangeEnabled"></button>
            </div>
            ${s.dateRangeEnabled ? `
              <div class="grid-2">
                <input id="set-date-start" type="date" class="input" value="${esc(s.dateStart || '')}" />
                <input id="set-date-end" type="date" class="input" value="${esc(s.dateEnd || '')}" />
              </div>
            ` : ''}

            ${ignoredCount > 0 ? `
              <div class="divider"></div>
              <div class="setting-row">
                <span class="setting-desc">已忽略 ${ignoredCount} 条学习通删除项</span>
                <button class="btn sm tonal" id="btn-set-restore-ignored">恢复同步</button>
              </div>
            ` : ''}
          </div>

          <!-- 2. Local AlarmManager Reminders -->
          <div class="group-card">
            <div class="setting-row">
              <span class="group-title">本地定时提醒（AlarmManager）</span>
              <span class="tag ${notifGranted ? 'teal' : 'warn'}">${notifGranted ? '通知已授权' : '待授权'}</span>
            </div>
            <div class="setting-row">
              <div class="setting-info">
                <span class="setting-name">每日学习汇总提醒</span>
                <span class="setting-desc">每天定时播报待办与逾期条数，重启后自动恢复</span>
              </div>
              <button class="switch ${s.dailyReminderEnabled ? 'on' : ''}" data-toggle="dailyReminderEnabled"></button>
            </div>
            <div class="setting-row">
              <span class="setting-desc">每日提醒时刻</span>
              <input id="set-daily-time" type="time" class="input" style="width:116px;padding:6px 10px;text-align:center" value="${esc(s.dailyReminderTime || '20:00')}" />
            </div>
            <div class="divider"></div>
            <div class="setting-row">
              <div class="setting-info">
                <span class="setting-name">任务截止前闹钟提醒</span>
                <span class="setting-desc">为近期未完成任务自动预约系统截止提醒</span>
              </div>
              <button class="switch ${s.deadlineReminderEnabled ? 'on' : ''}" data-toggle="deadlineReminderEnabled"></button>
            </div>
            <div class="row-wrap" id="set-lead-opts">
              ${Logic.LEAD_OPTIONS.map((m) => `<button class="filter-chip ${Number(s.reminderLeadMinutes) === m ? 'active' : ''}" data-lead="${m}">提前 ${m >= 60 ? (m / 60) + '小时' : m + '分'}</button>`).join('')}
            </div>
            <button class="btn sm tonal" id="btn-set-test-notif">发送一条测试提醒通知</button>
          </div>

          <!-- 3. Appearance, Calendar & Backup -->
          <div class="group-card">
            <span class="group-title">外观、日历与备份</span>
            <div class="segmented" id="set-theme-seg">
              <button class="seg-item ${s.themeMode === 'system' ? 'active' : ''}" data-theme="system">跟随系统</button>
              <button class="seg-item ${s.themeMode === 'light' ? 'active' : ''}" data-theme="light">冷白玻璃</button>
              <button class="seg-item ${s.themeMode === 'dark' ? 'active' : ''}" data-theme="dark">深空午夜</button>
            </div>
            <div class="grid-2">
              <button class="btn sm tonal" id="btn-set-cal-exams">${window.CD.Icons.svg('calendar', 14)} 考试导出日历</button>
              <button class="btn sm tonal" id="btn-set-cal-reset">重置日历标记</button>
              <button class="btn sm tonal" id="btn-set-export">导出 JSON 备份</button>
              <button class="btn sm tonal" id="btn-set-import">导入 JSON 备份</button>
            </div>
            <button class="btn sm danger" id="btn-set-factory-reset">清空全部本地数据</button>
          </div>

          <!-- 4. Privacy & About -->
          <div class="group-card">
            <div class="setting-row">
              <span class="group-title">隐私合规与关于</span>
              <span class="setting-desc">v5.0.5 Liquid Glass</span>
            </div>
            <div class="grid-2">
              <button class="btn sm ghost" id="btn-set-privacy">《隐私政策》</button>
              <button class="btn sm ghost" id="btn-set-agreement">《用户协议》</button>
            </div>
          </div>
        </div>
      </div>
    `, { closeOnBackdrop: true, key: 'settings', onCleanup: stopQrPoll });

    const sh = document.getElementById('settings-sheet');
    const hd = document.getElementById('settings-handle');
    if (hd && sh) window.CD.Motion.attachSheetDismissDrag(hd, sh, closeModal);
    document.getElementById('btn-set-close').onclick = closeModal;

    // Toggle switches
    sh.querySelectorAll('[data-toggle]').forEach((btn) => {
      btn.onclick = () => {
        const key = btn.dataset.toggle;
        s[key] = !s[key];
        Store.commit();
        openSettings(actions);
      };
    });

    // Chaoxing visibility chips
    document.getElementById('set-cx-kinds').onclick = (e) => {
      const b = e.target.closest('[data-cx-kind]');
      if (!b) return;
      const k = b.dataset.cxKind;
      s[k] = !s[k];
      b.classList.toggle('active', s[k]);
      Store.commit();
    };

    // Sync interval
    const intInp = document.getElementById('set-sync-interval');
    intInp.onchange = () => {
      const v = Math.max(30, Math.min(1440, parseInt(intInp.value, 10) || 60));
      intInp.value = String(v);
      s.syncIntervalMinutes = v;
      Store.commit();
      Store.showToast(`后台同步间隔已设为 ${v} 分钟`, false);
    };

    // Date range
    const ds = document.getElementById('set-date-start');
    const de = document.getElementById('set-date-end');
    if (ds) ds.onchange = () => { s.dateStart = ds.value; Store.commit(); };
    if (de) de.onchange = () => { s.dateEnd = de.value; Store.commit(); };

    // Daily reminder time & lead options
    const dt = document.getElementById('set-daily-time');
    dt.onchange = () => {
      if (dt.value) {
        s.dailyReminderTime = dt.value;
        Store.commit();
        Store.showToast(`每日提醒已更新为 ${dt.value}`, false);
      }
    };
    document.getElementById('set-lead-opts').onclick = (e) => {
      const b = e.target.closest('[data-lead]');
      if (!b) return;
      s.reminderLeadMinutes = Number(b.dataset.lead);
      document.querySelectorAll('#set-lead-opts [data-lead]').forEach((x) => x.classList.toggle('active', x === b));
      Store.commit();
    };
    document.getElementById('btn-set-test-notif').onclick = () => {
      if (Bridge && Bridge.showNotification) {
        Bridge.showNotification('差点忘了 · 提醒测试', '本地 AlarmManager 定时提醒通道运行正常！');
        Store.showToast('已触发测试通知', false);
      } else {
        Store.showToast('浏览器预览模式不支持系统通知', false);
      }
    };

    // Theme mode
    document.getElementById('set-theme-seg').onclick = (e) => {
      const b = e.target.closest('[data-theme]');
      if (!b) return;
      s.themeMode = b.dataset.theme;
      document.querySelectorAll('#set-theme-seg [data-theme]').forEach((x) => x.classList.toggle('active', x === b));
      Store.commit();
    };

    // Chaoxing action buttons
    const syncBtn = document.getElementById('btn-set-sync');
    if (syncBtn) syncBtn.onclick = () => { closeModal(); if (actions && actions.onSync) actions.onSync(false); };
    const deepBtn = document.getElementById('btn-set-deep-sync');
    if (deepBtn) deepBtn.onclick = () => { closeModal(); if (actions && actions.onSync) actions.onSync(true); };
    const verBtn = document.getElementById('btn-set-verify');
    if (verBtn) verBtn.onclick = () => { closeModal(); if (actions && actions.onOpenSecurityVerify) actions.onOpenSecurityVerify(); };
    const statusBox = document.getElementById('set-cx-status-box');
    if (statusBox && blocked && !cooling) {
      statusBox.onclick = () => { closeModal(); if (actions && actions.onOpenSecurityVerify) actions.onOpenSecurityVerify(); };
    }
    const disBtn = document.getElementById('btn-set-disconnect');
    if (disBtn) {
      disBtn.onclick = () => {
        if (cx) cx.disconnect();
        Store.commit();
        Store.showToast('已清除学习通会话', false);
        openSettings(actions);
      };
    }

    const webBtn = document.getElementById('btn-set-web-login');
    if (webBtn) webBtn.onclick = () => { closeModal(); if (actions && actions.onOpenWebLogin) actions.onOpenWebLogin(); };
    const pwdBtn = document.getElementById('btn-set-pwd-login');
    if (pwdBtn) pwdBtn.onclick = () => openPasswordSmsLogin('pwd', actions);
    const smsBtn = document.getElementById('btn-set-sms-login');
    if (smsBtn) smsBtn.onclick = () => openPasswordSmsLogin('sms', actions);

    async function startQrFlow() {
      stopQrPoll();
      const box = document.getElementById('set-qr-box');
      const img = document.getElementById('set-qr-img');
      const st = document.getElementById('set-qr-status');
      if (!box || !cx) return;
      box.classList.remove('hidden');
      img.removeAttribute('src');
      st.textContent = '正在向学习通申请官方二维码…';
      try {
        const dataUri = await cx.beginQrLogin();
        img.src = dataUri;
        st.textContent = '请使用学习通 App 扫一扫确认登录…';
        qrPollTimer = setInterval(async () => {
          try {
            const res = await cx.pollQrLogin();
            const curSt = document.getElementById('set-qr-status');
            if (curSt) curSt.textContent = res.message;
            if (res.state === 'confirmed') {
              stopQrPoll();
              closeModal();
              Store.showToast(res.message, false);
              if (actions && actions.onConnected) actions.onConnected();
            } else if (res.state === 'expired' || res.state === 'cancelled') {
              stopQrPoll();
            }
          } catch (err) {
            const curSt = document.getElementById('set-qr-status');
            if (curSt) curSt.textContent = err.message || '轮询出错';
            stopQrPoll();
          }
        }, 2800);
      } catch (err) {
        st.textContent = err.message || '二维码获取失败';
      }
    }

    const qrBtn = document.getElementById('btn-set-qr-login');
    if (qrBtn) qrBtn.onclick = startQrFlow;
    document.getElementById('btn-set-qr-refresh').onclick = startQrFlow;
    document.getElementById('btn-set-qr-cancel').onclick = () => {
      stopQrPoll();
      document.getElementById('set-qr-box').classList.add('hidden');
    };

    const restIgn = document.getElementById('btn-set-restore-ignored');
    if (restIgn) {
      restIgn.onclick = () => {
        s.ignoredTaskIds = [];
        Store.commit();
        Store.showToast('已恢复忽略列表，下次同步将重新拉取', false);
        openSettings(actions);
      };
    }

    // Calendar & Backup
    document.getElementById('btn-set-cal-exams').onclick = () => {
      if (actions && actions.onExportAllExamsCalendar) actions.onExportAllExamsCalendar();
    };
    document.getElementById('btn-set-cal-reset').onclick = () => {
      s.calendarExportedKeys = [];
      Store.commit();
      Store.showToast('已重置日历导出标记', false);
    };
    document.getElementById('btn-set-export').onclick = () => {
      const snap = JSON.stringify(Store.getState(), null, 2);
      if (Bridge && Bridge.exportBackup) Bridge.exportBackup(snap);
      else Store.showToast('请在 Android 设备使用系统文件选择器导出', false);
    };
    document.getElementById('btn-set-import').onclick = () => {
      if (Bridge && Bridge.importBackup) Bridge.importBackup();
      else Store.showToast('请在 Android 设备导入备份文件', false);
    };

    const resetBtn = document.getElementById('btn-set-factory-reset');
    resetBtn.onclick = () => {
      if (!confirmReset) {
        confirmReset = true;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        resetBtn.textContent = '再次点击确认清空全部本地数据';
        resetBtn.className = 'btn sm danger-solid';
        return;
      }
      if (Bridge && Bridge.hapticHeavy) Bridge.hapticHeavy();
      if (cx) cx.disconnect();
      const fresh = Store.defaultState();
      fresh.settings.privacyAcceptedVersion = window.CD.PrivacyDocs.VERSION;
      Store.replaceState(fresh);
      closeModal();
      Store.showToast('已清空全部本地数据', false);
    };

    document.getElementById('btn-set-privacy').onclick = () => openLegalDoc('privacy', () => openSettings(actions));
    document.getElementById('btn-set-agreement').onclick = () => openLegalDoc('agreement', () => openSettings(actions));
  }

  window.CD = window.CD || {};
  window.CD.Modals = {
    presentModal,
    closeModal,
    isOpen: () => modalOpen,
    isBlocking: () => modalBlocking,
    currentKey: () => currentModalKey,
    openPrivacyGate,
    openLegalDoc,
    openPassDetail,
    openQuickAdd,
    openTaskEditor,
    openFocusTimer,
    openNoticesModal,
    openPasswordSmsLogin,
    openSettings,
  };
})();
