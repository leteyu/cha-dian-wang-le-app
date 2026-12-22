/**
 * Editorial Data Statistics & 7-Day Learning Trend Sheet (v5.0.1)
 * - Animated SVG circular completion ring
 * - Active learning streak badge (up to 90-day rolling dailyLogs)
 * - 4 KPI summary tiles (待办 / 已完成 / 今日到期 / 已逾期)
 * - 7-day progress bar chart with today coral highlight
 * - Task category breakdown bars
 * - Direct 1-tap launch to 25m Focus Timer & Catalog View
 */
(function () {
  'use strict';

  function openStatsSheet(opts) {
    const Logic = window.CD.Logic;
    const state = window.CD.Store.getState();
    const scoped = state.tasks.filter((t) => Logic.passesSettingsVisibility(t, state.settings));
    const stats = Logic.computeStats(scoped);
    const bars = Logic.buildWeekBars(state.dailyLogs);
    const streak = Logic.computeStreakDays(state.dailyLogs);
    const cats = Logic.buildCategoryBreakdown(scoped);

    const r = 34;
    const circum = 2 * Math.PI * r;
    const dashOffset = circum * (1 - stats.progress / 100);

    const heroHeadline = stats.total === 0
      ? '还没有任务记录'
      : (stats.overdue > 0 ? `有 ${stats.overdue} 项已逾期，建议立即专注清理` :
        (stats.todo === 0 ? '所有票卡已全部完成，状态极佳！' : `本周推进平稳，还有 ${stats.todo} 项待办`));

    const barsHtml = bars.map((b, i) => `
      <div class="week-col ${b.isToday ? 'today' : ''}" title="${b.shortDate}: ${b.progress}%">
        <span class="week-pct">${b.progress > 0 ? b.progress + '%' : '—'}</span>
        <div class="week-track">
          <div class="week-fill" style="height:${Math.max(6, b.progress)}%;--bar-delay:${i * 34}ms"></div>
        </div>
        <span class="week-day">${b.isToday ? '今' : b.label}</span>
      </div>
    `).join('');

    const catsHtml = cats.length > 0
      ? cats.map((c) => {
          const pct = c.total > 0 ? Math.round((c.done / c.total) * 100) : 0;
          return `
            <div class="cat-row">
              <div class="cat-head">
                <span>${Logic.escapeHtml(c.label)}</span>
                <span style="color:var(--text-muted);font-variant-numeric:tabular-nums">${c.done} / ${c.total} (${pct}%)</span>
              </div>
              <div class="cat-bar-track">
                <div class="cat-bar-fill" style="width:${Math.max(pct, c.done > 0 ? 6 : 0)}%;background:${c.color}"></div>
              </div>
            </div>
          `;
        }).join('')
      : '<div class="setting-desc">创建任务或同步学习通后，这里将按作业、考试、章节等类型自动统计。</div>';

    const html = `
      <div class="sheet" id="stats-sheet">
        <div class="sheet-handle-zone" id="stats-handle"><div class="sheet-handle"></div></div>
        <div class="sheet-header">
          <div class="sheet-title">学习数据与 7 日趋势</div>
          <button class="sheet-close" id="btn-stats-close" aria-label="关闭">${window.CD.Icons.svg('close', 16)}</button>
        </div>
        <div class="sheet-body">
          <div class="stats-hero">
            <div class="stats-ring-wrap">
              <svg class="stats-ring-svg" width="84" height="84" viewBox="0 0 84 84">
                <circle class="stats-ring-bg" cx="42" cy="42" r="${r}"></circle>
                <circle class="stats-ring-fg" id="stats-ring-arc" cx="42" cy="42" r="${r}"
                  stroke-dasharray="${circum.toFixed(1)}"
                  stroke-dashoffset="${circum.toFixed(1)}"></circle>
              </svg>
              <div class="stats-ring-val">
                <span class="stats-ring-pct">${stats.progress}%</span>
                <span class="stats-ring-sub">总进度</span>
              </div>
            </div>
            <div class="stats-hero-info">
              <span class="streak-pill">${window.CD.Icons.svg('flame', 12)} 连续推进 ${streak} 天</span>
              <div class="stats-hero-title">${Logic.escapeHtml(heroHeadline)}</div>
              <div class="stats-hero-sub">已完成 ${stats.done} / ${stats.total} 项 · 完成率 ${stats.rate}%</div>
            </div>
          </div>

          <div class="stats-kpi-grid">
            <div class="kpi-tile"><span class="kpi-num">${stats.todo}</span><span class="kpi-lbl">待办</span></div>
            <div class="kpi-tile"><span class="kpi-num teal">${stats.done}</span><span class="kpi-lbl">已完成</span></div>
            <div class="kpi-tile"><span class="kpi-num warn">${stats.today}</span><span class="kpi-lbl">今日到期</span></div>
            <div class="kpi-tile"><span class="kpi-num accent">${stats.overdue}</span><span class="kpi-lbl">已逾期</span></div>
          </div>

          <div class="group-card">
            <div class="setting-row">
              <span class="group-title">近 7 天平均完成进度</span>
              <span class="setting-desc">本地记录 90 天</span>
            </div>
            <div class="week-chart">${barsHtml}</div>
          </div>

          <div class="group-card">
            <span class="group-title">分类进度分布</span>
            <div class="cat-list">${catsHtml}</div>
          </div>
        </div>
        <div class="sheet-footer">
          <button class="btn tonal" id="btn-stats-list">任务清单</button>
          <button class="btn ink flex1" id="btn-stats-focus">${window.CD.Icons.svg('timer', 15)} 开始 25m 专注</button>
        </div>
      </div>
    `;

    const root = window.CD.Modals.presentModal(html, { closeOnBackdrop: true });
    const sheetEl = document.getElementById('stats-sheet');
    const handleEl = document.getElementById('stats-handle');
    if (handleEl && sheetEl) {
      window.CD.Motion.attachSheetDismissDrag(handleEl, sheetEl, () => window.CD.Modals.closeModal());
    }

    // Animate SVG progress ring smoothly after mount
    requestAnimationFrame(() => {
      const arc = document.getElementById('stats-ring-arc');
      if (arc) arc.style.strokeDashoffset = dashOffset.toFixed(1);
    });

    const closeBtn = document.getElementById('btn-stats-close');
    if (closeBtn) closeBtn.addEventListener('click', () => window.CD.Modals.closeModal());

    const focusBtn = document.getElementById('btn-stats-focus');
    if (focusBtn) {
      focusBtn.addEventListener('click', () => {
        window.CD.Modals.closeModal();
        if (opts && opts.onStartFocus) opts.onStartFocus();
      });
    }

    const listBtn = document.getElementById('btn-stats-list');
    if (listBtn) {
      listBtn.addEventListener('click', () => {
        window.CD.Modals.closeModal();
        if (opts && opts.onOpenList) opts.onOpenList();
      });
    }

    return root;
  }

  window.CD = window.CD || {};
  window.CD.StatsSheet = { open: openStatsSheet };
})();
