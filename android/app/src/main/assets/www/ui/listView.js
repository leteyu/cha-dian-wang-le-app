/**
 * All-Tasks Pass Catalog View (v5.0 Apple Liquid Glass Edition)
 * - Synced directly with Store.getQuickFilter() (linked 1:1 with Bottom Dock Status Menu!)
 * - 120Hz zero-backdrop-filter list rows with 6 iridescent skin color spines
 * - Live search, dynamic kind filters, semester & sort selectors, multi-select batch actions
 * - Security verify alert banner, notices inbox dot, collapsible completed archive
 */
(function () {
  'use strict';

  const QUICK_FILTERS = [
    { key: 'all', label: '全部' },
    { key: 'today', label: '今日到期' },
    { key: 'soon', label: '48h 临近' },
    { key: 'exam', label: '考试' },
    { key: 'overdue', label: '已逾期' },
    { key: 'pinned', label: '已置顶' },
  ];

  const KIND_FILTERS = [
    { key: 'all', label: '全部分类' },
    { key: 'homework', label: '作业' },
    { key: 'exam', label: '考试' },
    { key: 'chapter', label: '章节' },
    { key: 'quiz', label: '练习' },
    { key: 'topic', label: '讨论' },
    { key: 'sign', label: '签到' },
    { key: 'notice', label: '通知' },
    { key: 'other', label: '其他' },
  ];

  let searchText = '';
  let kindFilter = 'all';
  let semester = 'all';
  let sortMode = 'due';
  let selectMode = false;
  let selectedIds = new Set();
  let archiveExpanded = false;
  let callbacks = {};

  function getQuickFilter() {
    return window.CD.Store.getQuickFilter ? window.CD.Store.getQuickFilter() : 'all';
  }

  function hasActiveFilters() {
    return !!(searchText.trim() || getQuickFilter() !== 'all' || kindFilter !== 'all' || semester !== 'all' || sortMode !== 'due');
  }

  function resetFilters() {
    searchText = '';
    kindFilter = 'all';
    semester = 'all';
    sortMode = 'due';
    const inp = document.getElementById('search-input');
    if (inp) inp.value = '';
    const clr = document.getElementById('btn-clear-search');
    if (clr) clr.classList.add('hidden');
    if (window.CD.Store.setQuickFilter) window.CD.Store.setQuickFilter('all');
    render();
  }

  function toggleSelectMode(forceVal) {
    selectMode = typeof forceVal === 'boolean' ? forceVal : !selectMode;
    selectedIds.clear();
    render();
  }

  function renderSemesterOptions(tasks) {
    const sel = document.getElementById('semester-select');
    if (!sel) return;
    const set = new Set();
    tasks.forEach((t) => { if (t.semester) set.add(t.semester); });
    const list = Array.from(set).sort().reverse();
    if (semester !== 'all' && !list.includes(semester)) semester = 'all';
    const curHtml = ['<option value="all">全部学期</option>']
      .concat(list.map((s) => `<option value="${window.CD.Logic.escapeHtml(s)}">${window.CD.Logic.escapeHtml(s)}</option>`))
      .join('');
    if (sel.innerHTML !== curHtml) sel.innerHTML = curHtml;
    sel.value = semester;
  }

  function renderChips(scopedTasks) {
    const Logic = window.CD.Logic;
    const qf = getQuickFilter();
    const quickEl = document.getElementById('quick-filter-chips');
    if (quickEl) {
      quickEl.innerHTML = QUICK_FILTERS.map((q) =>
        `<button class="filter-chip ${qf === q.key ? 'active' : ''}" data-quick="${q.key}">${q.label}</button>`
      ).join('');
    }

    const kindCounts = {};
    scopedTasks.forEach((t) => {
      const k = Logic.taskKindKey(t);
      kindCounts[k] = (kindCounts[k] || 0) + 1;
    });
    const kindEl = document.getElementById('kind-filter-chips');
    if (kindEl) {
      const visibleKinds = KIND_FILTERS.filter((k) => k.key === 'all' || (kindCounts[k.key] || 0) > 0);
      if (kindFilter !== 'all' && !kindCounts[kindFilter]) kindFilter = 'all';
      kindEl.innerHTML = visibleKinds.map((k) => {
        const cnt = k.key === 'all' ? scopedTasks.length : kindCounts[k.key];
        return `<button class="filter-chip kind ${kindFilter === k.key ? 'active' : ''}" data-kind="${k.key}">${k.label} ${cnt}</button>`;
      }).join('');
    }
  }

  function renderTaskRowHtml(t, idx, doneFlag, prevSkin) {
    const Logic = window.CD.Logic;
    const esc = Logic.escapeHtml;
    const skin = Logic.taskThemeKey(t, idx, prevSkin);
    const tone = Logic.dueTone(t);
    const cd = Logic.countdownText(t);
    const dueMs = Logic.parseDueMs(t.dueAt);
    const dueStr = Number.isFinite(dueMs) ? Logic.formatDateTime(dueMs) : '无截止时间';
    const score = Logic.taskScoreText(t);
    const fact = (window.ChaoxingParse ? window.ChaoxingParse.taskFactText(t) : '') || '';
    const isSel = selectedIds.has(t.id);
    const dueCls = tone === 2 ? 'overdue' : (tone === 1 ? 'urgent' : '');

    const kindIconMap = {
      homework: 'edit', exam: 'calendar', chapter: 'spark',
      quiz: 'timer', topic: 'info', sign: 'check', notice: 'info', other: 'spark'
    };
    const emblemIcon = kindIconMap[Logic.taskKindKey(t)] || 'spark';

    const delayMs = Math.min(idx, 7) * 24;
    return {
      skin,
      html: `
        <div class="task-row skin-spine-${skin} ${doneFlag ? 'done' : ''} ${isSel ? 'selected' : ''}" data-id="${esc(t.id)}" style="--row-delay:${delayMs}ms">
          <div class="task-row-inner">
            ${selectMode ? `
              <button class="task-check select-box ${isSel ? 'checked' : ''}" data-action="check" data-id="${esc(t.id)}" aria-label="选择">
                ${isSel ? window.CD.Icons.svg('check', 13) : ''}
              </button>
            ` : `
              <span class="task-check readonly ${doneFlag ? 'checked' : ''}" data-action="open" data-id="${esc(t.id)}" aria-hidden="true">
                ${doneFlag ? window.CD.Icons.svg('check', 13) : ''}
              </span>
            `}
            <div class="task-emblem skin-${skin}" data-action="open" data-id="${esc(t.id)}">
              ${window.CD.Icons.svg(emblemIcon, 16)}
            </div>
            <div class="task-content" data-action="open" data-id="${esc(t.id)}">
              <div class="task-title">${t.pinned ? `<span style="color:var(--teal);margin-right:4px">${window.CD.Icons.svg('pin', 13)}</span>` : ''}${esc(t.title)}</div>
              <div class="task-meta-tags">
                <span class="tag">${esc(Logic.kindLabel(t))}</span>
                ${t.course ? `<span class="tag">${esc(t.course)}</span>` : ''}
                ${score ? `<span class="tag teal">${esc(score)}</span>` : ''}
                ${t.source === 'chaoxing' && t.sourceStatus && !score ? `<span class="tag ${doneFlag ? 'teal' : 'accent'}">${esc(t.sourceStatus)}</span>` : ''}
                ${!doneFlag && Number(t.progress) > 0 && Number(t.progress) < 100 ? `<span class="tag warn">${Math.round(t.progress)}%</span>` : ''}
              </div>
              ${fact ? `<div class="task-fact-line">${esc(fact)}</div>` : ''}
              <div class="task-due-line ${dueCls}">
                <span>${esc(dueStr)}</span>
                <span>${esc(doneFlag ? '已完成' : cd)}</span>
              </div>
            </div>
          </div>
        </div>
      `
    };
  }

  function render() {
    const Logic = window.CD.Logic;
    const state = window.CD.Store.getState();
    const scoped = state.tasks.filter((t) => Logic.passesSettingsVisibility(t, state.settings));

    renderSemesterOptions(scoped);
    renderChips(scoped);

    const sortSel = document.getElementById('sort-select');
    if (sortSel) sortSel.value = sortMode;

    const resetBtn = document.getElementById('btn-reset-filters');
    if (resetBtn) resetBtn.classList.toggle('hidden', !hasActiveFilters());

    const selBtn = document.getElementById('btn-select-mode');
    if (selBtn) {
      selBtn.classList.toggle('active', selectMode);
      selBtn.textContent = selectMode ? '完成' : '多选';
    }

    const filtered = Logic.filterAndSortTasks(state.tasks, {
      settings: state.settings,
      searchText,
      quickFilter: getQuickFilter(),
      kindFilter,
      semester,
      sortMode,
    });

    const activeList = filtered.filter((t) => !Logic.isTaskDone(t));
    const doneList = filtered.filter((t) => Logic.isTaskDone(t));

    const countEl = document.getElementById('list-count-text');
    if (countEl) countEl.textContent = `${activeList.length} 条待办 · ${doneList.length} 条已归档`;

    const noticeDot = document.getElementById('notices-mini-dot');
    if (noticeDot) noticeDot.classList.toggle('hidden', !(state.notices && state.notices.length > 0));

    const batchBar = document.getElementById('batch-bar');
    if (batchBar) {
      batchBar.classList.toggle('hidden', !selectMode);
      const bc = document.getElementById('batch-count');
      if (bc) bc.textContent = `已选 ${selectedIds.size} 项`;
    }

    const scroll = document.getElementById('list-scroll');
    if (!scroll) return;

    const blocks = [];

    if (window.ChaoxingEngine && window.ChaoxingEngine.isBusyCoolingDown && window.ChaoxingEngine.isBusyCoolingDown()) {
      const remMin = Math.max(1, Math.ceil((window.ChaoxingEngine.getBusyUntil() - Date.now()) / 60000));
      blocks.push(`
        <div class="verify-banner">
          <div class="verify-banner-text">学习通触发了 HTTP 202 排队限流，已进入冷静期（约 ${remMin} 分钟后恢复），本地任务已完整保留。</div>
        </div>
      `);
    } else if (window.ChaoxingEngine && window.ChaoxingEngine.hasSecurityBlock()) {
      blocks.push(`
        <div class="verify-banner">
          <div class="verify-banner-text">学习通触发了安全验证（9010 / 滑块），在官方页面完成验证后将自动恢复同步。</div>
          <button class="btn sm danger-solid" data-action="verify-cx">去验证</button>
        </div>
      `);
    }

    if (activeList.length === 0 && doneList.length === 0) {
      blocks.push(`
        <div class="empty-state">
          <h4>${hasActiveFilters() ? '没有符合筛选条件的票卡' : '当前没有任务票卡'}</h4>
          <p>${hasActiveFilters() ? '试试清空筛选条件，或点击底栏状态切换筛选。' : '点底部胶囊「工具 → 新建卡片」添加学习任务，或在左上角设置直连学习通。'}</p>
          ${hasActiveFilters() ? '<button class="btn sm tonal" data-action="reset-filters">重置全部筛选</button>' : ''}
        </div>
      `);
    } else {
      let prevSkin = '';
      activeList.forEach((t, i) => {
        const res = renderTaskRowHtml(t, i, false, prevSkin);
        prevSkin = res.skin;
        blocks.push(res.html);
      });

      if (doneList.length > 0) {
        blocks.push(`
          <div class="archive-header">
            <button class="archive-toggle" data-action="toggle-archive">
              ${window.CD.Icons.svg(archiveExpanded ? 'chevDown' : 'chevRight', 14)}
              <span>已归档完成 (${doneList.length})</span>
            </button>
            <button class="mini-pill danger" data-action="clear-done">清空已完成</button>
          </div>
        `);
        if (archiveExpanded) {
          doneList.forEach((t, i) => {
            const res = renderTaskRowHtml(t, i, true, prevSkin);
            prevSkin = res.skin;
            blocks.push(res.html);
          });
        }
      }
    }

    scroll.innerHTML = blocks.join('');
  }

  function init(cbs) {
    callbacks = cbs || {};

    const searchInp = document.getElementById('search-input');
    const clearBtn = document.getElementById('btn-clear-search');
    if (searchInp) {
      searchInp.addEventListener('input', () => {
        searchText = searchInp.value;
        if (clearBtn) clearBtn.classList.toggle('hidden', !searchText);
        render();
      });
    }
    if (clearBtn) {
      clearBtn.addEventListener('click', () => {
        searchText = '';
        if (searchInp) searchInp.value = '';
        clearBtn.classList.add('hidden');
        render();
      });
    }

    const selBtn = document.getElementById('btn-select-mode');
    if (selBtn) selBtn.addEventListener('click', () => toggleSelectMode());

    const quickEl = document.getElementById('quick-filter-chips');
    if (quickEl) {
      quickEl.addEventListener('click', (e) => {
        const b = e.target.closest('[data-quick]');
        if (!b) return;
        if (window.AndroidBridge && window.AndroidBridge.hapticTick) window.AndroidBridge.hapticTick();
        if (window.CD.Store.setQuickFilter) window.CD.Store.setQuickFilter(b.dataset.quick);
      });
    }

    const kindEl = document.getElementById('kind-filter-chips');
    if (kindEl) {
      kindEl.addEventListener('click', (e) => {
        const b = e.target.closest('[data-kind]');
        if (!b) return;
        if (window.AndroidBridge && window.AndroidBridge.hapticTick) window.AndroidBridge.hapticTick();
        kindFilter = b.dataset.kind;
        render();
      });
    }

    const semSel = document.getElementById('semester-select');
    if (semSel) semSel.addEventListener('change', () => { semester = semSel.value; render(); });

    const sortSel = document.getElementById('sort-select');
    if (sortSel) sortSel.addEventListener('change', () => { sortMode = sortSel.value; render(); });

    const resetBtn = document.getElementById('btn-reset-filters');
    if (resetBtn) resetBtn.addEventListener('click', resetFilters);

    const batchAll = document.getElementById('btn-batch-all');
    if (batchAll) {
      batchAll.addEventListener('click', () => {
        const state = window.CD.Store.getState();
        const filtered = window.CD.Logic.filterAndSortTasks(state.tasks, {
          settings: state.settings, searchText, quickFilter: getQuickFilter(), kindFilter, semester, sortMode
        });
        if (selectedIds.size >= filtered.length) selectedIds.clear();
        else filtered.forEach((t) => selectedIds.add(t.id));
        render();
      });
    }

    const batchCal = document.getElementById('btn-batch-cal');
    if (batchCal) {
      batchCal.addEventListener('click', () => {
        if (selectedIds.size === 0) return;
        if (callbacks.onBatchExportCalendar) callbacks.onBatchExportCalendar(Array.from(selectedIds));
        toggleSelectMode(false);
      });
    }

    const batchDel = document.getElementById('btn-batch-del');
    if (batchDel) {
      batchDel.addEventListener('click', () => {
        if (selectedIds.size === 0) return;
        if (window.AndroidBridge && window.AndroidBridge.hapticHeavy) window.AndroidBridge.hapticHeavy();
        window.CD.Store.deleteTasksBatch(selectedIds);
        toggleSelectMode(false);
      });
    }

    const scroll = document.getElementById('list-scroll');
    if (scroll) {
      scroll.addEventListener('click', (e) => {
        const target = e.target.closest('[data-action]');
        if (!target) return;
        const action = target.dataset.action;
        const id = target.dataset.id;
        if (action === 'check' && id) {
          if (selectMode) {
            if (selectedIds.has(id)) selectedIds.delete(id);
            else selectedIds.add(id);
            render();
          } else if (callbacks.onOpenDetail) {
            callbacks.onOpenDetail(id);
          }
        } else if (action === 'open' && id) {
          if (selectMode) {
            if (selectedIds.has(id)) selectedIds.delete(id);
            else selectedIds.add(id);
            render();
          } else if (callbacks.onOpenDetail) {
            callbacks.onOpenDetail(id);
          }
        } else if (action === 'toggle-archive') {
          archiveExpanded = !archiveExpanded;
          render();
        } else if (action === 'clear-done') {
          if (window.AndroidBridge && window.AndroidBridge.hapticHeavy) window.AndroidBridge.hapticHeavy();
          window.CD.Store.clearCompleted();
        } else if (action === 'reset-filters') {
          resetFilters();
        } else if (action === 'verify-cx') {
          if (callbacks.onOpenSecurityVerify) callbacks.onOpenSecurityVerify();
        }
      });
    }
  }

  window.CD = window.CD || {};
  window.CD.ListView = { init, render, resetFilters, toggleSelectMode };
})();
