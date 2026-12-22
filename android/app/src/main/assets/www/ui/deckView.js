/**
 * 120Hz 3D Iridescent Card Carousel + Specular Sheen + Complete 90° Card Detail Suite (v5.0)
 * - C² continuous cosine-bell focus curve (scale 1.0 -> 0.875, opacity 1.0 -> 0.70, arc 0 -> 16px)
 * - 3D perspective tilt: perspective(960px) rotateY(±11deg) rotateZ(±2.8deg)
 * - Live drag & press Specular Sheen (.card-sheen) + zero-blur radial ambient aura
 * - 6 Iridescent Pastel Skins (晨曦金 / 冰川蓝 / 青柠绿 / 樱桃粉 / 星云紫 / 琥珀桃)
 * - Complete Card Detail Page:
 *   · 90° portrait -> landscape morph from exact card Rect + 1:1 pull-down-to-dismiss
 *   · Live 6-skin customizer + reset-to-auto
 *   · 4-tile quick hub (专注 25m / 卡片信息弹窗 / 写入日历 / 置顶)
 *   · Live progress slider + 0..100% quick stops
 *   · Quick deadline presets (今天/明天/+1天/+3天/自定义)
 *   · Inline note editor (tap to edit & save in-place)
 *   · Structured info + 1-tap copy summary + Chaoxing official deep-open
 *   · Sibling task switcher pills + sticky frosted bottom action bar (删除/编辑/标记完成)
 */
(function () {
  'use strict';

  const Bridge = window.AndroidBridge || null;
  const COMPLETE_THRESHOLD = -108;
  const SWIPE_SOFT_CEILING = -148;

  const AURA_MAP = {
    gold: 'var(--skin-gold-aura)',
    sky: 'var(--skin-sky-aura)',
    mint: 'var(--skin-mint-aura)',
    rose: 'var(--skin-rose-aura)',
    violet: 'var(--skin-violet-aura)',
    amber: 'var(--skin-amber-aura)',
  };

  let deckPos = 0;
  let lastDetentIdx = 0;
  let lastIndicatorIdx = -1;
  let lastMetricKey = '';
  let items = [];
  let cardSlots = []; // [{ el, sheenEl, hintEl, visible, zIndex, hintVisible }]
  let liftY = 0;
  let pressTilt = 0;
  let pressActive = false;
  let hiddenCardId = '';
  let stageW = 360;
  let stageH = 380;
  let cardW = 224;
  let cardH = 324;
  let baseLeft = 68;
  let baseTop = 28;
  let callbacks = {};

  // Cached DOM nodes
  let stageEl = null;
  let auraEl = null;
  let cueEl = null;
  let metricSubEl = null;
  let metricBigEl = null;
  let indicatorEl = null;
  let railThumbEl = null;
  let railCountEl = null;
  let rafScheduled = false;

  // 90° Card Detail Morph state
  let detailOpen = false;
  let detailInteractive = false;
  let detailOpenedAt = 0;
  let detailReadyTimer = null;
  let detailTaskId = '';
  let detailOriginRect = null;
  let detailTargetRect = null;
  let detailFromDeck = true;
  let detailMorphVal = 0; // 0 = portrait at originRect, 1 = settled landscape
  let detailPullY = 0;
  let detailSkinOpen = false;
  let detailNoteEditing = false;
  let detailConfirmDel = false;
  let detailHeroEl = null;
  let detailBackdropEl = null;
  let detailScrollEl = null;
  let detailBottomBarEl = null;
  let detailLandscapeEl = null;
  let detailControlsEl = null;
  let detailPullCueEl = null;
  let cachedReadoutEl = null;
  let detailOverlayEl = null;
  let detailActions = null;
  let detailPartFrac = 0;
  let isDeckDragging = false;
  let auraTimer = null;

  const spring = new window.CD.Motion.SpringDriver(
    (v) => {
      deckPos = v;
      checkDetent(v);
      layoutTransforms();
    },
    (settled) => {
      deckPos = Math.round(settled);
      layoutTransforms();
      syncReadout(0);
      syncAmbientAura();
      syncTopBarTitle();
    }
  );

  const liftSpring = new window.CD.Motion.SpringDriver(
    (v) => {
      liftY = v;
      updateSwipeCue();
      layoutTransforms();
    },
    () => {
      liftY = 0;
      updateSwipeCue();
      layoutTransforms();
    }
  );

  const detailSpring = new window.CD.Motion.SpringDriver(
    (v) => {
      detailMorphVal = Math.max(0, Math.min(1.04, v));
      applyDetailMorphFrame(detailMorphVal);
    },
    (settled) => {
      if (detailOpen && settled >= 0.94) {
        detailMorphVal = 1;
        applyDetailMorphFrame(1);
        if (detailHeroEl) detailHeroEl.style.display = 'none';
        if (detailLandscapeEl) {
          detailLandscapeEl.style.opacity = '1';
          detailLandscapeEl.style.transform = '';
        }
        if (detailControlsEl) {
          detailControlsEl.style.opacity = '1';
          detailControlsEl.style.transform = '';
        }
        if (detailBottomBarEl) {
          detailBottomBarEl.style.opacity = '1';
          detailBottomBarEl.style.transform = '';
        }
        unlockDetailWhenReady();
      } else if (!detailOpen && settled <= 0.06) {
        finishCloseDetail();
      }
    }
  );

  function clearDetailReadyTimer() {
    if (detailReadyTimer) {
      clearTimeout(detailReadyTimer);
      detailReadyTimer = null;
    }
  }

  function lockDetailInteraction() {
    clearDetailReadyTimer();
    detailInteractive = false;
    if (detailOverlayEl) detailOverlayEl.classList.remove('detail-ready');
  }

  function unlockDetailWhenReady() {
    clearDetailReadyTimer();
    if (!detailOpen) return;
    const waitMs = Math.max(0, Math.ceil(260 - (performance.now() - detailOpenedAt)));
    if (waitMs <= 0) {
      detailInteractive = true;
      if (detailOverlayEl) detailOverlayEl.classList.add('detail-ready');
    } else {
      detailReadyTimer = setTimeout(() => {
        detailReadyTimer = null;
        if (!detailOpen) return;
        detailInteractive = true;
        if (detailOverlayEl) detailOverlayEl.classList.add('detail-ready');
      }, waitMs);
    }
  }

  function isDetailInteractive(taskId) {
    return detailOpen && detailInteractive && (!taskId || detailTaskId === taskId);
  }

  function clampIndex(idx) {
    return Math.max(0, Math.min(Math.max(0, items.length - 1), idx));
  }

  function sparkSvg() {
    return '<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9L12 3z"/></svg>';
  }

  function copyTextSafe(text) {
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text);
        return true;
      }
    } catch (_) {}
    try {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      document.execCommand('copy');
      document.body.removeChild(ta);
      return true;
    } catch (_) {
      return false;
    }
  }

  function checkDetent(pos) {
    const idx = clampIndex(Math.round(pos));
    if (idx !== lastDetentIdx) {
      const dir = idx > lastDetentIdx ? 1 : -1;
      lastDetentIdx = idx;
      if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
      syncReadout(isDeckDragging ? 0 : dir);
      scheduleAmbientAura();
      syncTopBarTitle();
    }
  }

  function scheduleAmbientAura() {
    if (auraTimer) clearTimeout(auraTimer);
    auraTimer = setTimeout(() => {
      auraTimer = null;
      syncAmbientAura();
    }, 110);
  }

  function scheduleFrame() {
    if (rafScheduled) return;
    rafScheduled = true;
    requestAnimationFrame(() => {
      rafScheduled = false;
      layoutTransforms();
    });
  }

  function measureStage() {
    if (!stageEl) stageEl = document.getElementById('deck-stage');
    if (!stageEl) return;
    const rect = stageEl.getBoundingClientRect();
    if (rect.width > 0) stageW = rect.width;
    if (rect.height > 0) stageH = rect.height;
    // Exact 1:1 HarmonyOS commanding pass card dimensions (236x352), proportionally scaled only on tiny screens
    const maxH = Math.max(264, stageH - 16);
    const fit = Math.min(1, maxH / 352, Math.max(0.76, (stageW - 56) / 236));
    cardW = Math.round(236 * fit);
    cardH = Math.round(352 * fit);
    baseLeft = Math.round((stageW - cardW) * 0.5);
    baseTop = Math.round((stageH - cardH) * 0.5);
  }

  function buildDeckModel() {
    const Logic = window.CD.Logic;
    const Store = window.CD.Store;
    const state = Store.getState();
    const qf = Store.getQuickFilter ? Store.getQuickFilter() : 'all';
    const scoped = state.tasks.filter((t) => Logic.passesSettingsVisibility(t, state.settings));
    const stats = Logic.computeStats(scoped);
    const activeTasks = Logic.getDeckTasks(state.tasks, state.settings, qf);

    const heroSkin = Logic.heroThemeKey(stats);
    const out = [{ isHero: true, stats, skin: heroSkin, quickFilter: qf }];
    let prevSkin = heroSkin;
    activeTasks.forEach((t, idx) => {
      const sk = Logic.taskThemeKey(t, idx, prevSkin);
      prevSkin = sk;
      out.push({ isHero: false, task: t, skin: sk });
    });
    return out;
  }

  function renderCardHtml(entry) {
    const Logic = window.CD.Logic;
    const esc = Logic.escapeHtml;
    const state = window.CD.Store.getState();

    if (entry.isHero) {
      const s = entry.stats;
      const bars = Logic.buildWeekBars(state.dailyLogs);
      const streak = Logic.computeStreakDays(state.dailyLogs);
      const barsHtml = bars.map((b) => {
        const h = Math.max(12, b.progress);
        return `<div class="hero-mini-col"><div class="hero-mini-bar ${b.isToday ? 'today' : ''}" style="height:${h}%"></div></div>`;
      }).join('');
      const headline = s.overdue > 0
        ? `${s.overdue} 项已逾期 · 优先清理`
        : (s.todo === 0 ? '全部清空 · 状态极佳' : `今日到期 ${s.today} · 48h 临近 ${s.soon}`);
      const badgeTxt = streak > 0 ? `连续 ${streak} 天` : '学习总览';

      return `
        <div class="card-mesh-orbs"></div>
        <div class="card-sheen"></div>
        <div class="card-glass-rim"></div>
        <div class="card-top-row">
          <span class="card-pill">${esc(badgeTxt)}</span>
          <span class="card-spark-seal">${sparkSvg()}</span>
        </div>
        <div class="card-body">
          <div><span class="hero-stat-big">${s.todo}</span><span class="hero-stat-unit">项待办</span></div>
          <div class="hero-subline">${esc(headline)}</div>
        </div>
        <div class="card-bottom">
          <div class="hero-mini-bars">${barsHtml}</div>
          <div class="card-footer-row">
            <span>已完成 ${s.done}/${s.total}</span>
            <span class="card-hint">轻点看 7 日趋势 ›</span>
          </div>
        </div>
      `;
    }

    const t = entry.task;
    const kind = Logic.kindLabel(t);
    const dueMs = Logic.parseDueMs(t.dueAt);
    const dueStr = Number.isFinite(dueMs) ? Logic.formatDateTime(dueMs) : '无截止时间';
    const score = Logic.taskScoreText(t);
    const fact = (window.ChaoxingParse ? window.ChaoxingParse.taskFactText(t) : '') || (t.note || '');
    const prog = Math.min(100, Math.max(0, Number(t.progress) || 0));
    const tone = Logic.dueTone(t);
    const rightPill = score || (t.source === 'chaoxing' ? (t.sourceStatus || '学习通') : `${prog}%`);

    return `
      <div class="card-mesh-orbs"></div>
      <div class="card-sheen"></div>
      <div class="card-glass-rim"></div>
      <div class="card-top-row">
        <span class="card-pill${tone === 2 ? ' is-urgent' : ''}">${esc(kind)} · ${esc(rightPill)}</span>
        <span class="card-spark-seal">${sparkSvg()}</span>
      </div>
      <div class="card-body">
        <div class="card-course-line">${t.pinned ? window.CD.Icons.svg('pin', 12) : ''}${esc(t.course || '本机任务')}</div>
        <div class="card-title">${esc(t.title)}</div>
        ${fact ? `<div class="card-note">${esc(fact)}</div>` : ''}
      </div>
      <div class="card-bottom">
        <div class="card-progress-track"><div class="card-progress-fill" style="width:${prog}%"></div></div>
        <div class="card-footer-row">
          <span>${esc(dueStr)}</span>
          <span class="card-hint">轻点详情 · ↑上滑完成</span>
        </div>
      </div>
    `;
  }

  function buildIndicatorDom() {
    if (!indicatorEl) indicatorEl = document.getElementById('deck-indicator');
    if (!indicatorEl) return;
    const len = items.length;
    railThumbEl = null;
    railCountEl = null;
    lastIndicatorIdx = -1;

    if (len <= 9) {
      indicatorEl.innerHTML = items.map((_, i) => `<span class="ind-dot" data-i="${i}"></span>`).join('');
    } else {
      const thumbW = Math.max(18, Math.round(112 / len));
      indicatorEl.innerHTML = `<div class="ind-rail"><div class="ind-rail-thumb" style="width:${thumbW}px"></div></div><span class="ind-rail-count">1 / ${len}</span>`;
      railThumbEl = indicatorEl.querySelector('.ind-rail-thumb');
      railCountEl = indicatorEl.querySelector('.ind-rail-count');
    }
    updateIndicator(deckPos);
  }

  function updateIndicator(pos) {
    if (!indicatorEl) return;
    const len = items.length;
    const idx = clampIndex(Math.round(pos));
    if (len <= 9) {
      if (idx !== lastIndicatorIdx) {
        lastIndicatorIdx = idx;
        const dots = indicatorEl.children;
        for (let i = 0; i < dots.length; i++) {
          dots[i].classList.toggle('active', i === idx);
        }
      }
    } else if (railThumbEl) {
      const frac = len > 1 ? Math.max(0, Math.min(1, pos / (len - 1))) : 0;
      const thumbW = Math.max(18, Math.round(112 / len));
      railThumbEl.style.transform = `translate3d(${(frac * (112 - thumbW)).toFixed(1)}px, 0, 0)`;
      if (railCountEl && idx !== lastIndicatorIdx) {
        lastIndicatorIdx = idx;
        railCountEl.textContent = `${idx + 1} / ${len}`;
      }
    }
  }

  function syncAmbientAura() {
    if (!auraEl) auraEl = document.getElementById('deck-ambient-aura');
    if (!auraEl) return;
    const entry = items[clampIndex(Math.round(deckPos))];
    const aura = (entry && AURA_MAP[entry.skin]) || AURA_MAP.sky;
    auraEl.style.setProperty('--active-aura', aura);
  }

  function syncReadout(direction) {
    if (!metricSubEl) metricSubEl = document.getElementById('deck-metric-sub');
    if (!metricBigEl) metricBigEl = document.getElementById('deck-metric-big');
    if (!metricSubEl || !metricBigEl) return;

    const Logic = window.CD.Logic;
    const entry = items[clampIndex(Math.round(deckPos))];
    if (!entry) return;

    let sub = '', big = '', cls = '';
    if (entry.isHero) {
      const s = entry.stats;
      sub = entry.quickFilter !== 'all' ? `筛选中 · 共 ${items.length - 1} 张匹配卡片` : `总完成率 ${s.rate}% · 综合进度 ${s.progress}%`;
      big = s.todo > 0 ? `${s.todo} 项待办` : '全部清零';
      cls = s.overdue > 0 ? 'overdue' : '';
    } else {
      const t = entry.task;
      const cd = Logic.countdownText(t);
      const dueMs = Logic.parseDueMs(t.dueAt);
      const tone = Logic.dueTone(t);
      sub = `${t.course || Logic.kindLabel(t)} · 轻点卡片展开详情`;
      big = cd || (Number.isFinite(dueMs) ? Logic.formatDateTime(dueMs) : `进度 ${Math.round(t.progress || 0)}%`);
      cls = tone === 2 ? 'overdue' : (tone === 1 ? 'urgent' : '');
    }

    const key = `${sub}|${big}|${cls}`;
    if (key === lastMetricKey) return;
    lastMetricKey = key;

    metricSubEl.textContent = sub;
    metricBigEl.className = `deck-metric-big ${cls}`;
    metricBigEl.textContent = big;

    if (direction && !window.CD.Motion.reducedMotion() && typeof metricBigEl.animate === 'function') {
      metricBigEl.animate(
        [
          { opacity: 0.08, transform: `translate3d(${direction * 22}px, 4px, 0) scale(0.96)` },
          { opacity: 1, transform: 'translate3d(0, 0, 0) scale(1)' }
        ],
        { duration: 220, easing: 'cubic-bezier(0.22, 1, 0.36, 1)' }
      );
    }
  }

  function render() {
    stageEl = document.getElementById('deck-stage');
    auraEl = document.getElementById('deck-ambient-aura');
    metricSubEl = document.getElementById('deck-metric-sub');
    metricBigEl = document.getElementById('deck-metric-big');
    indicatorEl = document.getElementById('deck-indicator');
    if (!stageEl) return;

    measureStage();
    items = buildDeckModel();
    const maxIdx = Math.max(0, items.length - 1);
    if (deckPos > maxIdx) deckPos = maxIdx;
    lastDetentIdx = clampIndex(Math.round(deckPos));
    lastMetricKey = '';

    cueEl = document.getElementById('swipe-cue');
    const frag = document.createDocumentFragment();
    if (!cueEl) {
      cueEl = document.createElement('div');
      cueEl.id = 'swipe-cue';
      cueEl.className = 'swipe-cue hidden';
      cueEl.textContent = '继续上滑完成';
    }
    frag.appendChild(cueEl);

    cardSlots = items.map((entry, idx) => {
      const el = document.createElement('div');
      el.className = `deck-card skin-${entry.skin}`;
      el.style.width = `${cardW}px`;
      el.style.height = `${cardH}px`;
      el.dataset.idx = String(idx);
      if (!entry.isHero && entry.task && entry.task.id === hiddenCardId) {
        el.style.visibility = 'hidden';
      }
      el.innerHTML = renderCardHtml(entry);
      frag.appendChild(el);
      return {
        el,
        sheenEl: el.querySelector('.card-sheen'),
        hintEl: el.querySelector('.card-hint'),
        visible: true,
        zIndex: -1,
        hintVisible: false,
      };
    });

    stageEl.innerHTML = '';
    stageEl.appendChild(frag);
    buildIndicatorDom();
    layoutTransforms();
    syncAmbientAura();
    syncReadout(0);
    syncTopBarTitle();
  }

  /**
   * 120Hz Pure Composite-Only Hot Path
   */
  function layoutTransforms() {
    const stepSpacingX = cardW * 1.04;
    const centerIdx = clampIndex(Math.round(deckPos));
    const len = cardSlots.length;
    const liftProg = Math.min(1, Math.max(0, -liftY / Math.abs(COMPLETE_THRESHOLD)));
    const liftReady = liftY <= COMPLETE_THRESHOLD;

    for (let i = 0; i < len; i++) {
      const slot = cardSlots[i];
      const entry = items[i];
      const isHiddenDetail = !entry.isHero && entry.task && entry.task.id === hiddenCardId;
      const rel = i - deckPos;
      const absRel = Math.abs(rel);

      if (absRel > 2.25 || isHiddenDetail) {
        if (slot.visible || isHiddenDetail) {
          slot.visible = false;
          slot.el.style.visibility = 'hidden';
          slot.el.style.pointerEvents = 'none';
        }
        continue;
      }

      if (!slot.visible) {
        slot.visible = true;
        slot.el.style.visibility = 'visible';
        slot.el.style.pointerEvents = 'auto';
      }

      const norm = Math.min(1, absRel / 1.65);
      const c = Math.cos(norm * Math.PI * 0.5);
      const focus = c * c;

      const isCenterTask = i === centerIdx && !entry.isHero;
      const partSign = rel < 0 ? -1 : (rel > 0 ? 1 : 0);
      const partX = detailPartFrac > 0.001 ? partSign * 46 * detailPartFrac : 0;
      const tx = baseLeft + rel * stepSpacingX + partX;
      const yArc = (1 - focus) * 16;
      const lift = isCenterTask ? liftY : 0;
      const ty = baseTop + yArc + lift;

      const clampedRel = Math.max(-1.4, Math.min(1.4, rel));
      const rotY = -clampedRel * 11 + (i === centerIdx ? pressTilt * 4.5 : 0);
      const rotZ = clampedRel * 2.8;
      const baseScale = 0.875 + focus * 0.125;
      let scale = (i === centerIdx && pressActive) ? baseScale * 0.985 : baseScale;
      if (isCenterTask && liftProg > 0) {
        scale = liftReady ? baseScale * 1.012 : baseScale * (1 - liftProg * 0.032);
      }
      let opacity = absRel > 1.85 ? Math.max(0, (2.25 - absRel) / 0.40 * 0.70) : (0.70 + focus * 0.30);
      if (detailPartFrac > 0.001) {
        opacity *= Math.max(0, 1 - detailPartFrac * 1.25);
      }
      if (!isCenterTask && liftProg > 0) {
        opacity *= (1 - liftProg * 0.38);
      }
      const z = 50 - Math.round(absRel * 12);

      if (slot.zIndex !== z) {
        slot.zIndex = z;
        slot.el.style.zIndex = String(z);
      }

      slot.el.style.opacity = opacity.toFixed(3);
      slot.el.style.transform = `translate3d(${tx.toFixed(1)}px, ${ty.toFixed(1)}px, 0) rotateY(${rotY.toFixed(2)}deg) rotateZ(${rotZ.toFixed(2)}deg) scale(${scale.toFixed(3)})`;

      if (slot.sheenEl) {
        if (absRel < 1.15) {
          const sheenX = (rel * 58 + (i === centerIdx ? pressTilt * 28 : 0)).toFixed(1);
          const sheenOp = Math.min(0.68, 0.12 + focus * 0.18 + Math.min(0.28, absRel * 0.22)
            + (i === centerIdx && pressActive ? 0.14 : 0) + (isCenterTask ? liftProg * 0.18 : 0));
          slot.sheenEl.style.transform = `translate3d(${sheenX}%, 0, 0)`;
          slot.sheenEl.style.opacity = sheenOp.toFixed(2);
          slot.sheenDim = false;
        } else if (!slot.sheenDim) {
          slot.sheenEl.style.opacity = '0';
          slot.sheenDim = true;
        }
      }

      if (slot.hintEl) {
        const showHint = absRel < 0.28;
        if (slot.hintVisible !== showHint) {
          slot.hintVisible = showHint;
          slot.hintEl.style.opacity = showHint ? '0.84' : '0';
        }
      }
    }

    updateIndicator(deckPos);
  }

  function syncTopBarTitle() {
    if (callbacks.onActiveChange) {
      const idx = clampIndex(Math.round(deckPos));
      callbacks.onActiveChange(items[idx] || null, idx, items.length);
    }
  }

  function snapTo(targetIdx, velocityCardsPerSec) {
    const clamped = clampIndex(targetIdx);
    spring.animateTo(clamped, velocityCardsPerSec || 0, { response: 0.29, dampingRatio: 0.89, precision: 0.004 });
  }

  function jumpToTaskId(taskId) {
    for (let i = 0; i < items.length; i++) {
      if (!items[i].isHero && items[i].task && items[i].task.id === taskId) {
        deckPos = i;
        lastDetentIdx = i;
        layoutTransforms();
        syncAmbientAura();
        syncReadout(0);
        return;
      }
    }
  }

  function updateSwipeCue() {
    if (!cueEl) return;
    if (liftY < -14) {
      cueEl.classList.remove('hidden');
      const ready = liftY <= COMPLETE_THRESHOLD;
      cueEl.classList.toggle('ready', ready);
      cueEl.innerHTML = ready
        ? `${window.CD.Icons.svg('check', 13)} 松手完成任务`
        : `${window.CD.Icons.svg('arrowUp', 13)} 继续上滑完成`;
    } else {
      cueEl.classList.add('hidden');
      cueEl.classList.remove('ready');
    }
  }

  // ==================== Complete 90° Card Detail Page + 1:1 Pull-Down ====================
  function getCardRectById(taskId) {
    for (let i = 0; i < items.length; i++) {
      if (!items[i].isHero && items[i].task && items[i].task.id === taskId && cardSlots[i]) {
        const r = cardSlots[i].el.getBoundingClientRect();
        if (r.width > 80 && r.height > 80) return r;
      }
    }
    const vw = window.innerWidth || 360;
    const vh = window.innerHeight || 740;
    return {
      left: (vw - cardW) * 0.5,
      top: (vh - cardH) * 0.44,
      width: cardW,
      height: cardH,
    };
  }

  function applyDetailMorphFrame(t) {
    const clamped = Math.max(0, Math.min(1, t));
    // 1:1 HarmonyOS side-card outward parting (±46px) & readout recede synced to morph progress
    const nextPart = Math.min(1, clamped / 0.55);
    if (Math.abs(nextPart - detailPartFrac) > 0.005) {
      detailPartFrac = nextPart;
      layoutTransforms();
      if (!cachedReadoutEl) cachedReadoutEl = document.querySelector('.deck-readout');
      if (cachedReadoutEl) {
        cachedReadoutEl.style.opacity = Math.max(0, 1 - nextPart * 1.25).toFixed(3);
        cachedReadoutEl.style.transform = `translate3d(0, ${(nextPart * 18).toFixed(1)}px, 0)`;
      }
    }
    if (detailBackdropEl) {
      detailBackdropEl.style.opacity = Math.min(1, clamped / 0.42).toFixed(3);
    }
    if (detailControlsEl) {
      const cOp = Math.max(0, Math.min(1, (clamped - 0.18) / 0.50));
      detailControlsEl.style.opacity = cOp.toFixed(3);
      detailControlsEl.style.transform = `translate3d(0, ${((1 - cOp) * 18).toFixed(1)}px, 0)`;
    }
    if (detailBottomBarEl) {
      const bOp = Math.max(0, Math.min(1, (clamped - 0.24) / 0.46));
      detailBottomBarEl.style.opacity = bOp.toFixed(3);
      detailBottomBarEl.style.transform = `translate3d(0, ${((1 - bOp) * 16).toFixed(1)}px, 0)`;
    }
    if (detailHeroEl && detailOriginRect && detailLandscapeEl) {
      // ZERO getBoundingClientRect() per frame! Use cached detailTargetRect measured once at mount.
      const tr = detailTargetRect;
      const sCx = detailOriginRect.left + detailOriginRect.width * 0.5;
      const sCy = detailOriginRect.top + detailOriginRect.height * 0.5;
      const eCx = (tr && tr.width > 0) ? (tr.left + tr.width * 0.5) : ((window.innerWidth || 360) * 0.5);
      const eCy = (tr && tr.height > 0) ? (tr.top + tr.height * 0.5) : 186;

      if (detailFromDeck) {
        const cx = sCx + (eCx - sCx) * t;
        const cy = sCy + (eCy - sCy) * t;
        const scaleX = (tr && tr.width > 0) ? (1 + ((tr.width / detailOriginRect.height) - 1) * clamped) : 1;
        const scaleY = (tr && tr.height > 0) ? (1 + ((tr.height / detailOriginRect.width) - 1) * clamped) : 1;
        const rot = -90 * t;

        // Strictly complementary cross-dissolve (heroOp + landOp === 1) so translucent glass NEVER double-flashes!
        const cross = Math.max(0, Math.min(1, (clamped - 0.36) / 0.36));
        const heroOp = 1 - cross;
        const landOp = cross;
        const landScale = 0.97 + 0.03 * landOp;

        detailHeroEl.style.opacity = heroOp.toFixed(3);
        detailHeroEl.style.transform = `translate3d(${(cx - detailOriginRect.width * 0.5).toFixed(1)}px, ${(cy - detailOriginRect.height * 0.5).toFixed(1)}px, 0) rotate(${rot.toFixed(2)}deg) scale(${scaleY.toFixed(3)}, ${scaleX.toFixed(3)})`;
        detailLandscapeEl.style.opacity = landOp.toFixed(3);
        detailLandscapeEl.style.transform = `scale(${landScale.toFixed(3)})`;
      } else {
        const s = 0.95 + 0.05 * clamped;
        detailHeroEl.style.display = 'none';
        detailLandscapeEl.style.opacity = clamped.toFixed(3);
        detailLandscapeEl.style.transform = `translate3d(0, ${((1 - clamped) * 14).toFixed(1)}px, 0) scale(${s.toFixed(3)})`;
      }
    }
  }

  function resolveSkinForTask(t) {
    const Logic = window.CD.Logic;
    if (t && t.customSkin && Logic.SKIN_KEYS.includes(t.customSkin)) return t.customSkin;
    const deckEntry = items.find((e) => !e.isHero && e.task && e.task.id === t.id);
    if (deckEntry) return deckEntry.skin;
    return Logic.taskThemeKey(t, 0);
  }

  function openCardInfoModal(t, skin) {
    const Logic = window.CD.Logic;
    const esc = Logic.escapeHtml;
    const Icons = window.CD.Icons;
    const dueMs = Logic.parseDueMs(t.dueAt);
    const startMs = Logic.parseDueMs(t.startAt);
    const createdMs = Logic.parseDueMs(t.createdAt);
    const updatedMs = Logic.parseDueMs(t.updatedAt);
    const cd = Logic.countdownText(t);
    const summaryText = [
      `[${Logic.kindLabel(t)}] ${t.title}`,
      t.course ? `课程：${t.course}` : '',
      Number.isFinite(dueMs) ? `截止：${Logic.formatFullDateTime(dueMs)}${cd ? ' (' + cd + ')' : ''}` : '截止：未设置',
      `进度：${Math.round(t.progress || 0)}%`,
      t.note ? `备注：${t.note}` : '',
    ].filter(Boolean).join('\n');

    window.CD.Modals.presentModal(`
      <div class="dialog-card" id="card-info-dialog">
        <div class="setting-row">
          <div class="sheet-title">卡片档案信息</div>
          <button class="sheet-close" id="btn-ci-close" aria-label="关闭">${Icons.svg('close', 16)}</button>
        </div>
        <div class="info-mini-card skin-${skin}">
          <div style="display:flex;justify-content:space-between;align-items:center">
            <span class="card-pill">${esc(Logic.kindLabel(t))}</span>
            <span style="font-size:11px;font-weight:800;opacity:0.75">${Math.round(t.progress || 0)}%</span>
          </div>
          <div style="font-size:15.5px;font-weight:800;line-height:1.3;margin-top:4px">${esc(t.title)}</div>
          <div style="font-size:11.5px;opacity:0.72">${esc(t.course || '本机任务')} · ${Number.isFinite(dueMs) ? esc(Logic.formatFullDateTime(dueMs)) : '无截止时间'}</div>
        </div>
        <div class="group-card">
          <div class="setting-row"><span class="setting-desc">课程</span><span class="setting-name" style="font-size:13px">${esc(t.course || '未指定')}</span></div>
          ${t.semester ? `<div class="setting-row"><span class="setting-desc">学期</span><span class="setting-name" style="font-size:13px">${esc(t.semester)}</span></div>` : ''}
          <div class="setting-row"><span class="setting-desc">来源</span><span class="setting-name" style="font-size:13px">${t.source === 'chaoxing' ? '学习通只读同步' : '本机创建'}</span></div>
          ${t.sourceStatus ? `<div class="setting-row"><span class="setting-desc">平台状态</span><span class="setting-name" style="font-size:13px">${esc(t.sourceStatus)}</span></div>` : ''}
          ${Number.isFinite(startMs) ? `<div class="setting-row"><span class="setting-desc">开始时间</span><span class="setting-name" style="font-size:13px">${esc(Logic.formatFullDateTime(startMs))}</span></div>` : ''}
          <div class="setting-row"><span class="setting-desc">截止时间</span><span class="setting-name" style="font-size:13px">${Number.isFinite(dueMs) ? esc(Logic.formatFullDateTime(dueMs)) : '未设置'}</span></div>
          ${Number.isFinite(createdMs) ? `<div class="setting-row"><span class="setting-desc">创建时间</span><span class="setting-name" style="font-size:13px">${esc(Logic.formatFullDateTime(createdMs))}</span></div>` : ''}
          ${Number.isFinite(updatedMs) ? `<div class="setting-row"><span class="setting-desc">最近更新</span><span class="setting-name" style="font-size:13px">${esc(Logic.formatFullDateTime(updatedMs))}</span></div>` : ''}
        </div>
        <div class="row-wrap">
          <button class="btn tonal flex1" id="btn-ci-copy">${Icons.svg('copy', 14)} 复制任务摘要</button>
          <button class="btn ink" id="btn-ci-ok">完成</button>
        </div>
      </div>
    `, { centered: true, closeOnBackdrop: true, key: 'card-info' });

    document.getElementById('btn-ci-close').onclick = () => window.CD.Modals.closeModal();
    document.getElementById('btn-ci-ok').onclick = () => window.CD.Modals.closeModal();
    document.getElementById('btn-ci-copy').onclick = () => {
      if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
      copyTextSafe(summaryText);
      window.CD.Store.showToast('已复制任务摘要到剪贴板', false);
    };
  }

  function renderDetailDom(t, isLiveRefresh) {
    const Logic = window.CD.Logic;
    const Store = window.CD.Store;
    const Icons = window.CD.Icons;
    const esc = Logic.escapeHtml;
    const state = Store.getState();

    const skin = resolveSkinForTask(t);
    const done = Logic.isTaskDone(t);
    const dueMs = Logic.parseDueMs(t.dueAt);
    const startMs = Logic.parseDueMs(t.startAt);
    const score = Logic.taskScoreText(t);
    const cd = Logic.countdownText(t);
    const prog = Math.min(100, Math.max(0, Number(t.progress) || 0));
    const calExported = (state.settings.calendarExportedKeys || []).includes(Logic.calendarKey(t));
    const prevScrollTop = (isLiveRefresh && detailScrollEl) ? detailScrollEl.scrollTop : 0;

    // Sibling active cards in current deck
    const siblings = items.filter((e) => !e.isHero && e.task);
    const siblingsHtml = siblings.length > 1
      ? `<div class="group-card">
          <div class="setting-row">
            <span class="group-title">同卡包快速切换</span>
            <span class="setting-desc">${siblings.length} 张待办</span>
          </div>
          <div class="sibling-strip" id="cd-sibling-strip">
            ${siblings.map((e) => `
              <button class="sibling-pill ${e.task.id === t.id ? 'current' : ''}" data-sib-id="${esc(e.task.id)}">
                <span class="sibling-pill-title">${esc(e.task.title)}</span>
                <span class="sibling-pill-sub">${esc(e.task.course || Logic.kindLabel(e.task))}</span>
              </button>
            `).join('')}
          </div>
        </div>`
      : '';

    const swatchesHtml = Logic.SKINS.map((sk) => `
      <div class="skin-swatch-item ${sk.key === skin ? 'active' : ''}">
        <button class="skin-swatch ${sk.key === skin ? 'active' : ''}" data-skin="${sk.key}" style="background:${sk.swatch};width:100%" aria-label="${sk.name}"></button>
        <span class="skin-swatch-lbl">${sk.name}</span>
      </div>
    `).join('');

    const settledOpacity = isLiveRefresh ? '1' : '0';
    const heroDisplay = isLiveRefresh ? 'none' : 'block';
    const heroTone = Logic.dueTone(t);
    const heroFact = (window.ChaoxingParse ? window.ChaoxingParse.taskFactText(t) : '') || (t.note || '');
    const heroDueStr = Number.isFinite(dueMs) ? Logic.formatDateTime(dueMs) : '无截止时间';
    const heroRightPill = score || (t.source === 'chaoxing' ? (t.sourceStatus || '学习通') : `${prog}%`);

    detailOverlayEl.innerHTML = `
      <div id="cd-backdrop" class="card-detail-backdrop" style="opacity:${isLiveRefresh ? '1' : '0'}"></div>
      <div id="cd-pull-cue" class="detail-pull-cue hidden">继续下滑返回</div>
      <div id="cd-hero" class="hero-morph-card skin-${skin}" style="width:${detailOriginRect.width}px;height:${detailOriginRect.height}px;display:${heroDisplay};padding:18px 18px 16px;transform:translate3d(${detailOriginRect.left.toFixed(1)}px,${detailOriginRect.top.toFixed(1)}px,0)">
        <div class="card-mesh-orbs"></div>
        <div class="card-glass-rim"></div>
        <div class="card-top-row">
          <span class="card-pill${heroTone === 2 ? ' is-urgent' : ''}">${esc(Logic.kindLabel(t))} · ${esc(heroRightPill)}</span>
          <span class="card-spark-seal">${sparkSvg()}</span>
        </div>
        <div class="card-body">
          <div class="card-course-line">${t.pinned ? Icons.svg('pin', 12) : ''}${esc(t.course || '本机任务')}</div>
          <div class="card-title">${esc(t.title)}</div>
          ${heroFact ? `<div class="card-note">${esc(heroFact)}</div>` : ''}
        </div>
        <div class="card-bottom">
          <div class="card-progress-track"><div class="card-progress-fill" style="width:${prog}%"></div></div>
          <div class="card-footer-row">
            <span>${esc(heroDueStr)}</span>
            <span class="card-hint" style="opacity:0.84">轻点详情 · ↑上滑完成</span>
          </div>
        </div>
      </div>
      <div id="cd-scroll" class="card-detail-scroll">
        <div class="detail-pull-hint"></div>
        <div id="cd-landscape" class="detail-landscape-card skin-${skin}" style="opacity:${settledOpacity}">
          <div class="card-mesh-orbs"></div>
          <div class="card-glass-rim"></div>
          <div class="card-top-row">
            <div class="row-wrap">
              <span class="card-pill">${esc(Logic.kindLabel(t))}</span>
              ${t.course ? `<span class="card-pill">${esc(t.course)}</span>` : ''}
              ${score ? `<span class="card-pill">${esc(score)}</span>` : ''}
              ${t.pinned ? `<span class="card-pill">${Icons.svg('pin', 11)} 已置顶</span>` : ''}
            </div>
            <button id="cd-spark-skin" class="card-spark-seal" aria-label="切换卡片皮肤">${sparkSvg()}</button>
          </div>
          <div class="card-body" style="padding:12px 0 8px">
            <div class="card-title" style="font-size:20px;-webkit-line-clamp:unset">${esc(t.title)}</div>
            <div class="card-note" style="font-size:13px;-webkit-line-clamp:unset">
              ${Number.isFinite(dueMs) ? esc(Logic.formatFullDateTime(dueMs) + (cd ? ' · ' + cd : '')) : '未设置截止时间'}
            </div>
          </div>
          <div class="card-bottom">
            <div class="card-progress-track"><div id="cd-card-prog-fill" class="card-progress-fill" style="width:${prog}%"></div></div>
            <div class="card-footer-row">
              <span>${t.source === 'chaoxing' ? esc(t.sourceStatus || '学习通同步') : '本地任务卡片'}</span>
              <span id="cd-card-prog-txt">${done ? '已完成 100%' : prog + '%'}</span>
            </div>
          </div>
        </div>

        <div id="cd-controls" style="display:flex;flex-direction:column;gap:12px;opacity:${isLiveRefresh ? '1' : '0'};transform:${isLiveRefresh ? 'none' : 'translate3d(0,18px,0)'}">
          <!-- 4-Tile Liquid Glass Quick Action Hub -->
          <div class="detail-quick-grid">
            <button class="detail-quick-tile" id="cd-btn-focus">
              <span class="detail-quick-orb">${Icons.svg('timer', 17)}</span>
              <span>专注 25m</span>
            </button>
            <button class="detail-quick-tile" id="cd-btn-info">
              <span class="detail-quick-orb">${Icons.svg('info', 17)}</span>
              <span>卡片信息</span>
            </button>
            <button class="detail-quick-tile ${calExported ? 'done-cal' : ''}" id="cd-btn-cal">
              <span class="detail-quick-orb">${Icons.svg('calendar', 17)}</span>
              <span>${calExported ? '已入日历' : '写入日历'}</span>
            </button>
            <button class="detail-quick-tile ${t.pinned ? 'active' : ''}" id="cd-btn-pin">
              <span class="detail-quick-orb">${Icons.svg('pin', 17)}</span>
              <span>${t.pinned ? '已置顶' : '置顶'}</span>
            </button>
          </div>

          <!-- High-Priority Structured Metadata & Official Link (Elevated to #1 content card) -->
          <div class="group-card">
            <div class="setting-row">
              <span class="group-title">任务详情与来源</span>
              <button class="mini-pill" id="cd-copy-summary">${Icons.svg('copy', 12)} 复制摘要</button>
            </div>
            ${t.source === 'chaoxing' ? `<button class="btn sm ink" id="cd-btn-cx" style="width:100%;margin:2px 0 4px">在学习通官方页面打开 ${Icons.svg('external', 13)}</button>` : ''}
            <div class="setting-row"><span class="setting-desc">课程</span><span class="setting-name" style="font-size:13px">${esc(t.course || '本机任务')}</span></div>
            <div class="setting-row"><span class="setting-desc">来源</span><span class="setting-name" style="font-size:13px">${t.source === 'chaoxing' ? '学习通只读同步' : '本机创建'}</span></div>
            ${Number.isFinite(dueMs) ? `<div class="setting-row"><span class="setting-desc">截止时间</span><span class="setting-name" style="font-size:13px">${esc(Logic.formatFullDateTime(dueMs))}</span></div>` : ''}
            ${Number.isFinite(startMs) ? `<div class="setting-row"><span class="setting-desc">开始时间</span><span class="setting-name" style="font-size:13px">${esc(Logic.formatFullDateTime(startMs))}</span></div>` : ''}
            ${t.sourceStatus ? `<div class="setting-row"><span class="setting-desc">平台状态</span><span class="setting-name" style="font-size:13px">${esc(t.sourceStatus)}</span></div>` : ''}
            ${score ? `<div class="setting-row"><span class="setting-desc">成绩</span><span class="setting-name" style="font-size:13px">${esc(score)}</span></div>` : ''}
            ${t.semester ? `<div class="setting-row"><span class="setting-desc">学期</span><span class="setting-name" style="font-size:13px">${esc(t.semester)}</span></div>` : ''}
            ${heroFact && heroFact !== t.note ? `<div class="setting-row"><span class="setting-desc">详细信息</span><span class="setting-name" style="font-size:13px">${esc(heroFact)}</span></div>` : ''}
          </div>

          <!-- Progress Control -->
          <div class="group-card">
            <div class="setting-row">
              <span class="group-title">学习推进进度</span>
              <span id="cd-prog-label" style="font-weight:800;font-size:15px">${prog}%</span>
            </div>
            <input type="range" id="cd-prog-slider" class="range-slider" min="0" max="100" step="5" value="${prog}" />
            <div class="prog-stops-grid" id="cd-prog-stops">
              ${[0, 25, 50, 75, 100].map((v) => `<button class="filter-chip ${prog === v ? 'active' : ''}" data-stop="${v}">${v}%</button>`).join('')}
            </div>
          </div>

          <!-- Quick Deadline Rescheduler -->
          <div class="group-card">
            <div class="setting-row">
              <span class="group-title">截止时间速调</span>
              <span class="setting-desc">${Number.isFinite(dueMs) ? esc(Logic.formatDateTime(dueMs)) : '未设置'}</span>
            </div>
            <div class="row-wrap" id="cd-due-presets">
              <button class="filter-chip" data-due-act="today">今天 23:59</button>
              <button class="filter-chip" data-due-act="tomorrow">明天 23:59</button>
              <button class="filter-chip" data-due-act="plus1">+1 天</button>
              <button class="filter-chip" data-due-act="plus3">+3 天</button>
              <button class="filter-chip" data-due-act="custom">自定义</button>
            </div>
          </div>

          <!-- Inline Note Editor -->
          <div class="group-card">
            <div class="setting-row">
              <span class="group-title">任务备注</span>
              <button class="mini-pill" id="cd-note-edit-toggle">${detailNoteEditing ? '收起' : '编辑备注'}</button>
            </div>
            ${detailNoteEditing ? `
              <textarea id="cd-note-input" class="textarea" placeholder="补充考场地点、提交要求或复习重点…">${esc(t.note || '')}</textarea>
              <div class="row-wrap" style="justify-content:flex-end">
                <button class="btn sm tonal" id="cd-note-cancel">取消</button>
                <button class="btn sm ink" id="cd-note-save">保存备注</button>
              </div>
            ` : `
              <div id="cd-note-display" class="detail-note-display ${t.note ? '' : 'empty'}">${t.note ? esc(t.note) : '点击添加考场地点、提交要求或复习备注…'}</div>
            `}
          </div>

          <!-- Live 6-Skin Iridescent Customizer (Cosmetic — placed below functional details) -->
          <div class="group-card">
            <div class="setting-row">
              <span class="group-title">${Icons.svg('palette', 14)} 虹彩皮肤自定义</span>
              <button class="mini-pill" id="cd-skin-reset">${t.customSkin ? '恢复自动' : '当前自动'}</button>
            </div>
            <div class="skin-picker-row" id="cd-skin-picker">${swatchesHtml}</div>
          </div>

          ${siblingsHtml}
        </div>
      </div>

      <!-- Sticky Frosted Glass Bottom Action Bar -->
      <div id="cd-bottom-bar" class="detail-bottom-bar" style="opacity:${isLiveRefresh ? '1' : '0'};transform:${isLiveRefresh ? 'none' : 'translate3d(0,16px,0)'}">
        <button class="btn ${detailConfirmDel ? 'danger-solid' : 'danger'}" id="cd-btn-del">${Icons.svg('trash', 15)} ${detailConfirmDel ? '确认删除' : '删除'}</button>
        <button class="btn tonal" id="cd-btn-edit">${Icons.svg('edit', 14)} 编辑</button>
        <button class="btn ${done ? 'tonal' : 'teal'} flex1" id="cd-btn-toggle">${done ? '恢复待办' : `${Icons.svg('check', 15)} 标记完成`}</button>
      </div>
    `;

    detailBackdropEl = document.getElementById('cd-backdrop');
    detailHeroEl = document.getElementById('cd-hero');
    detailScrollEl = document.getElementById('cd-scroll');
    detailBottomBarEl = document.getElementById('cd-bottom-bar');
    detailLandscapeEl = document.getElementById('cd-landscape');
    detailControlsEl = document.getElementById('cd-controls');
    detailPullCueEl = document.getElementById('cd-pull-cue');

    if (isLiveRefresh && detailScrollEl) {
      detailScrollEl.scrollTop = prevScrollTop;
    }

    bindDetailInteractions(t, skin);
    bindDetailPullDownDismiss();
  }

  function openCardDetail(taskId, actions, sourceRect) {
    const Store = window.CD.Store;
    const t = Store.getState().tasks.find((x) => x.id === taskId);
    if (!t) return;

    const alreadySettled = detailOpen && detailMorphVal >= 0.96;
    detailActions = actions || detailActions || {};
    detailTaskId = taskId;
    detailOpen = true;
    detailOpenedAt = performance.now();
    detailPullY = 0;
    detailNoteEditing = false;
    detailConfirmDel = false;
    detailFromDeck = !!sourceRect;
    detailOriginRect = sourceRect || getCardRectById(taskId);
    hiddenCardId = taskId;
    layoutTransforms();

    if (!detailOverlayEl) detailOverlayEl = document.getElementById('card-detail-overlay');
    if (!detailOverlayEl) return;

    lockDetailInteraction();
    detailOverlayEl.classList.remove('hidden');
    renderDetailDom(t, alreadySettled);

    // Measure landing target rect ONCE right after mount (never inside the 120Hz spring loop!)
    if (detailLandscapeEl) {
      const r = detailLandscapeEl.getBoundingClientRect();
      detailTargetRect = { left: r.left, top: r.top, width: r.width, height: r.height };
    }

    if (callbacks.onDetailStateChange) callbacks.onDetailStateChange(true);
    if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();

    if (alreadySettled) {
      detailMorphVal = 1;
      if (detailLandscapeEl && typeof detailLandscapeEl.animate === 'function' && !window.CD.Motion.reducedMotion()) {
        detailLandscapeEl.animate([{ transform: 'scale(0.965)', opacity: 0.7 }, { transform: 'scale(1)', opacity: 1 }],
          { duration: 200, easing: 'cubic-bezier(0.23, 1, 0.32, 1)' });
      }
      unlockDetailWhenReady();
    } else {
      const startVal = detailMorphVal > 0.02 ? detailMorphVal : 0;
      detailSpring.setImmediate(startVal);
      // Paint Frame 0 synchronously at exact card coordinates (ZERO top-left flash, ZERO controls blink!)
      applyDetailMorphFrame(startVal);
      requestAnimationFrame(() => {
        if (!detailOpen) return;
        detailSpring.animateTo(1, 0.6, { response: 0.25, dampingRatio: 0.92, precision: 0.008 });
      });
    }
  }

  /** Seamlessly refresh currently open detail page when Store updates (e.g. from TaskEditor or FocusTimer) */
  function refreshOpenDetail() {
    if (!detailOpen || !detailTaskId) return;
    const t = window.CD.Store.getState().tasks.find((x) => x.id === detailTaskId);
    if (!t) {
      closeCardDetail(true);
      return;
    }
    if (detailMorphVal >= 0.95) {
      renderDetailDom(t, true);
    }
  }

  function bindDetailInteractions(t, skin) {
    const Store = window.CD.Store;
    const Logic = window.CD.Logic;
    const guard = () => isDetailInteractive(t.id);

    const skinPicker = document.getElementById('cd-skin-picker');
    if (skinPicker) {
      skinPicker.onclick = (e) => {
        if (!guard()) return;
        const b = e.target.closest('[data-skin]');
        if (!b) return;
        const sk = b.dataset.skin;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        Store.setTaskSkin(t.id, sk);
        if (detailLandscapeEl && typeof detailLandscapeEl.animate === 'function' && !window.CD.Motion.reducedMotion()) {
          detailLandscapeEl.animate([{ transform: 'scale(0.97)' }, { transform: 'scale(1)' }],
            { duration: 190, easing: 'cubic-bezier(0.23, 1, 0.32, 1)' });
        }
      };
    }

    const skinReset = document.getElementById('cd-skin-reset');
    if (skinReset) {
      skinReset.onclick = () => {
        if (!guard() || !t.customSkin) return;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        Store.setTaskSkin(t.id, '');
        Store.showToast('已恢复卡片智能自动配色', false);
      };
    }

    const sparkBtn = document.getElementById('cd-spark-skin');
    if (sparkBtn) {
      sparkBtn.onclick = () => {
        if (!guard()) return;
        // Cycle next skin on spark seal tap!
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        const idx = Logic.SKIN_KEYS.indexOf(skin);
        const nextSkin = Logic.SKIN_KEYS[(idx + 1) % Logic.SKIN_KEYS.length];
        Store.setTaskSkin(t.id, nextSkin);
      };
    }

    // Progress slider & stops
    const slider = document.getElementById('cd-prog-slider');
    const progLbl = document.getElementById('cd-prog-label');
    const cardFill = document.getElementById('cd-card-prog-fill');
    const cardTxt = document.getElementById('cd-card-prog-txt');
    const stopsWrap = document.getElementById('cd-prog-stops');

    function applyProgVisual(val) {
      if (progLbl) progLbl.textContent = `${val}%`;
      if (cardFill) cardFill.style.width = `${val}%`;
      if (cardTxt) cardTxt.textContent = val >= 100 ? '已完成 100%' : `${val}%`;
      if (stopsWrap) {
        stopsWrap.querySelectorAll('[data-stop]').forEach((x) => x.classList.toggle('active', Number(x.dataset.stop) === val));
      }
    }

    if (slider) {
      slider.oninput = () => { if (!guard()) return; applyProgVisual(Number(slider.value)); };
      slider.onchange = () => {
        if (!guard()) return;
        Store.updateTaskProgress(t.id, Number(slider.value));
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
      };
    }
    if (stopsWrap) {
      stopsWrap.onclick = (e) => {
        if (!guard()) return;
        const b = e.target.closest('[data-stop]');
        if (!b) return;
        const val = Number(b.dataset.stop);
        if (slider) slider.value = String(val);
        applyProgVisual(val);
        Store.updateTaskProgress(t.id, val);
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
      };
    }

    // Quick deadline presets
    const duePresets = document.getElementById('cd-due-presets');
    if (duePresets) {
      duePresets.onclick = (e) => {
        if (!guard()) return;
        const b = e.target.closest('[data-due-act]');
        if (!b) return;
        const act = b.dataset.dueAct;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        if (act === 'today') {
          const d = new Date(); d.setHours(23, 59, 0, 0);
          Store.setTaskDueAt(t.id, d.toISOString(), '今天 23:59');
        } else if (act === 'tomorrow') {
          const d = new Date(); d.setDate(d.getDate() + 1); d.setHours(23, 59, 0, 0);
          Store.setTaskDueAt(t.id, d.toISOString(), '明天 23:59');
        } else if (act === 'plus1') {
          Store.deferTaskDays(t.id, 1);
        } else if (act === 'plus3') {
          Store.deferTaskDays(t.id, 3);
        } else if (act === 'custom') {
          window.CD.Modals.openTaskEditor(t);
        }
      };
    }

    // Inline Note Editor
    const noteToggle = document.getElementById('cd-note-edit-toggle');
    if (noteToggle) {
      noteToggle.onclick = () => {
        if (!guard()) return;
        detailNoteEditing = !detailNoteEditing;
        renderDetailDom(t, true);
        if (detailNoteEditing) {
          const inp = document.getElementById('cd-note-input');
          if (inp) inp.focus();
        }
      };
    }
    const noteDisplay = document.getElementById('cd-note-display');
    if (noteDisplay) {
      noteDisplay.onclick = () => {
        if (!guard()) return;
        detailNoteEditing = true;
        renderDetailDom(t, true);
        const inp = document.getElementById('cd-note-input');
        if (inp) inp.focus();
      };
    }
    const noteCancel = document.getElementById('cd-note-cancel');
    if (noteCancel) {
      noteCancel.onclick = () => {
        if (!guard()) return;
        detailNoteEditing = false;
        renderDetailDom(t, true);
      };
    }
    const noteSave = document.getElementById('cd-note-save');
    if (noteSave) {
      noteSave.onclick = () => {
        if (!guard()) return;
        const inp = document.getElementById('cd-note-input');
        detailNoteEditing = false;
        Store.updateTaskNote(t.id, inp ? inp.value : '');
        if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
        Store.showToast('备注已保存', false);
      };
    }

    // 4-Tile Hub actions (Notice: Focus & Info & Editor open ABOVE detail without closing detail!)
    const focusBtn = document.getElementById('cd-btn-focus');
    if (focusBtn) {
      focusBtn.onclick = () => {
        if (!guard()) return;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        window.CD.Modals.openFocusTimer(t);
      };
    }
    const infoBtn = document.getElementById('cd-btn-info');
    if (infoBtn) {
      infoBtn.onclick = () => {
        if (!guard()) return;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        openCardInfoModal(t, skin);
      };
    }
    const calBtn = document.getElementById('cd-btn-cal');
    if (calBtn) {
      calBtn.onclick = () => {
        if (!guard()) return;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        if (detailActions && detailActions.onExportCalendar) detailActions.onExportCalendar(t);
      };
    }
    const pinBtn = document.getElementById('cd-btn-pin');
    if (pinBtn) {
      pinBtn.onclick = () => {
        if (!guard()) return;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        Store.toggleTaskPin(t.id);
      };
    }

    // Copy summary
    const copyBtn = document.getElementById('cd-copy-summary');
    if (copyBtn) {
      copyBtn.onclick = () => {
        if (!guard()) return;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        const dueMs = Logic.parseDueMs(t.dueAt);
        const text = `[${Logic.kindLabel(t)}] ${t.title}${t.course ? ' · ' + t.course : ''}${Number.isFinite(dueMs) ? ' · 截止 ' + Logic.formatFullDateTime(dueMs) : ''}`;
        copyTextSafe(text);
        Store.showToast('已复制任务摘要', false);
      };
    }

    // Chaoxing official deep-link
    const cxBtn = document.getElementById('cd-btn-cx');
    if (cxBtn) {
      cxBtn.onclick = () => {
        if (!guard()) return;
        const url = window.ChaoxingParse ? window.ChaoxingParse.fallbackChaoxingUrl(t) : 'https://i.chaoxing.com/base';
        if (Bridge && Bridge.openChaoxingOverlay) Bridge.openChaoxingOverlay(url, t.title || '学习通任务', 'task');
      };
    }

    // Sibling card switcher
    const sibStrip = document.getElementById('cd-sibling-strip');
    if (sibStrip) {
      sibStrip.onclick = (e) => {
        if (!guard()) return;
        const b = e.target.closest('[data-sib-id]');
        if (!b || b.dataset.sibId === t.id) return;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        jumpToTaskId(b.dataset.sibId);
        openCardDetail(b.dataset.sibId, detailActions, detailFromDeck ? getCardRectById(b.dataset.sibId) : null);
      };
    }

    // Sticky Bottom Bar: Edit (stays above detail!), Toggle Done, 2-step Delete
    const editBtn = document.getElementById('cd-btn-edit');
    if (editBtn) {
      editBtn.onclick = () => {
        if (!guard()) return;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        window.CD.Modals.openTaskEditor(t);
      };
    }

    const toggleBtn = document.getElementById('cd-btn-toggle');
    if (toggleBtn) {
      toggleBtn.onclick = () => {
        if (!guard()) return;
        if (Bridge && Bridge.hapticSuccess) Bridge.hapticSuccess();
        else if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
        closeCardDetail(false);
        Store.toggleTaskDone(t.id);
      };
    }

    const delBtn = document.getElementById('cd-btn-del');
    if (delBtn) {
      delBtn.onclick = () => {
        if (!guard()) return;
        if (!detailConfirmDel) {
          detailConfirmDel = true;
          if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
          delBtn.className = 'btn danger-solid';
          delBtn.innerHTML = `${window.CD.Icons.svg('trash', 15)} 确认删除`;
          return;
        }
        if (Bridge && Bridge.hapticHeavy) Bridge.hapticHeavy();
        else if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
        closeCardDetail(true);
        Store.deleteTask(t.id);
      };
    }
  }

  /**
   * 1:1 Pull-Down-to-Dismiss on Detail Scroll Container (scrollTop <= 2, scale 1 -> 0.94, EMA vy)
   */
  function bindDetailPullDownDismiss() {
    if (!detailScrollEl) return;
    const Motion = window.CD.Motion;
    let tracking = false;
    let pulling = false;
    let startY = 0;
    let startX = 0;
    const velY = new Motion.EmaVelocity(0.62);

    let pullCueWasReady = false;
    detailScrollEl.addEventListener('touchstart', (e) => {
      if (!detailOpen || !detailInteractive || e.touches.length !== 1) return;
      if (e.target && e.target.closest && e.target.closest('input, textarea, .sibling-strip')) return;
      if (detailScrollEl.scrollTop <= 2) {
        tracking = true;
        pulling = false;
        pullCueWasReady = false;
        startY = e.touches[0].clientY;
        startX = e.touches[0].clientX;
        detailPullY = 0;
        velY.reset(0, performance.now());
      }
    }, { passive: true });

    detailScrollEl.addEventListener('touchmove', (e) => {
      if (!tracking || e.touches.length !== 1) return;
      const dy = e.touches[0].clientY - startY;
      const dx = e.touches[0].clientX - startX;

      if (!pulling) {
        if (dy > 8 && dy > Math.abs(dx) * 1.15 && detailScrollEl.scrollTop <= 2) {
          pulling = true;
          if (detailSpring.isRunning()) {
            detailSpring.stop();
            if (detailHeroEl) detailHeroEl.style.display = 'none';
            if (detailLandscapeEl) detailLandscapeEl.style.opacity = '1';
            if (detailControlsEl) { detailControlsEl.style.opacity = '1'; detailControlsEl.style.transform = ''; }
            if (detailBottomBarEl) { detailBottomBarEl.style.opacity = '1'; detailBottomBarEl.style.transform = ''; }
          }
          detailScrollEl.style.transition = 'none';
          if (detailBackdropEl) detailBackdropEl.style.transition = 'none';
          if (detailBottomBarEl) detailBottomBarEl.style.transition = 'none';
        } else if (dy < -6 || Math.abs(dx) > 14) {
          tracking = false;
          return;
        }
      }

      if (pulling) {
        if (e.cancelable) e.preventDefault();
        detailPullY = dy < 0 ? Motion.rubberband(dy, 60, 0.22) : dy;
        velY.sample(detailPullY, performance.now());
        const frac = Math.min(1, Math.max(0, detailPullY) / 300);
        const sc = 1 - frac * 0.06; // 1.0 -> 0.94
        detailScrollEl.style.transform = `translate3d(0, ${detailPullY.toFixed(1)}px, 0) scale(${sc.toFixed(3)})`;
        if (detailBackdropEl) detailBackdropEl.style.opacity = Math.max(0.15, 1 - frac * 0.85).toFixed(3);
        if (detailBottomBarEl) {
          detailBottomBarEl.style.opacity = Math.max(0, 1 - frac * 1.5).toFixed(3);
          detailBottomBarEl.style.transform = `translate3d(0, ${(detailPullY * 0.35).toFixed(1)}px, 0)`;
        }
        if (detailPullCueEl) {
          if (detailPullY > 14) {
            const ready = detailPullY >= 76;
            if (ready !== pullCueWasReady) {
              pullCueWasReady = ready;
              if (Bridge && Bridge.hapticSoft) Bridge.hapticSoft();
              else if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
            }
            detailPullCueEl.classList.remove('hidden');
            detailPullCueEl.classList.toggle('ready', ready);
            detailPullCueEl.textContent = ready ? '松手返回卡包' : '继续下滑返回';
            detailPullCueEl.style.opacity = Math.min(1, detailPullY / 56).toFixed(3);
          } else {
            detailPullCueEl.classList.add('hidden');
            detailPullCueEl.classList.remove('ready');
          }
        }
      }
    }, { passive: false });

    function endPull() {
      if (!tracking) return;
      tracking = false;
      if (!pulling) return;
      pulling = false;
      if (detailPullCueEl) {
        detailPullCueEl.classList.add('hidden');
        detailPullCueEl.classList.remove('ready');
      }

      if (detailPullY >= 76 || velY.value > 0.45) {
        if (Bridge && Bridge.hapticSoft) Bridge.hapticSoft();
        closeCardDetail(false);
      } else {
        detailScrollEl.style.transition = 'transform 260ms cubic-bezier(0.23, 1, 0.32, 1)';
        detailScrollEl.style.transform = 'translate3d(0, 0, 0) scale(1)';
        if (detailBackdropEl) {
          detailBackdropEl.style.transition = 'opacity 220ms ease-out';
          detailBackdropEl.style.opacity = '1';
        }
        if (detailBottomBarEl) {
          detailBottomBarEl.style.transition = 'transform 240ms cubic-bezier(0.23, 1, 0.32, 1), opacity 200ms ease-out';
          detailBottomBarEl.style.opacity = '1';
          detailBottomBarEl.style.transform = 'translate3d(0, 0, 0)';
        }
        detailPullY = 0;
      }
    }

    detailScrollEl.addEventListener('touchend', endPull, { passive: true });
    detailScrollEl.addEventListener('touchcancel', endPull, { passive: true });
  }

  function closeCardDetail(immediate) {
    if (!detailOpen) return;
    detailOpen = false;
    lockDetailInteraction();
    detailNoteEditing = false;
    detailConfirmDel = false;
    if (callbacks.onDetailStateChange) callbacks.onDetailStateChange(false);

    if (immediate || window.CD.Motion.reducedMotion()) {
      detailSpring.stop();
      finishCloseDetail();
      return;
    }

    detailOriginRect = getCardRectById(detailTaskId);
    if (detailScrollEl) {
      detailScrollEl.style.transition = 'none';
      detailScrollEl.style.transform = 'translate3d(0, 0, 0) scale(1)';
      detailScrollEl.scrollTop = 0;
    }
    if (detailLandscapeEl) {
      const r = detailLandscapeEl.getBoundingClientRect();
      if (r.width > 0 && r.height > 0) {
        detailTargetRect = { left: r.left, top: r.top, width: r.width, height: r.height };
      }
    }
    if (detailFromDeck && detailHeroEl) {
      detailHeroEl.style.display = 'block';
    }

    const startProgress = Math.max(0.20, Math.min(1, detailMorphVal - (detailPullY / 340)));
    detailPullY = 0;
    detailSpring.setImmediate(startProgress);
    detailSpring.animateTo(0, -1.6, { response: 0.22, dampingRatio: 0.94, precision: 0.01 });
  }

  function finishCloseDetail() {
    detailOpen = false;
    detailPartFrac = 0;
    const readoutEl = document.querySelector('.deck-readout');
    if (readoutEl) {
      readoutEl.style.opacity = '';
      readoutEl.style.transform = '';
    }
    lockDetailInteraction();
    detailMorphVal = 0;
    detailPullY = 0;
    hiddenCardId = '';
    if (detailOverlayEl) {
      detailOverlayEl.classList.add('hidden');
      detailOverlayEl.innerHTML = '';
    }
    detailHeroEl = null;
    detailBackdropEl = null;
    detailScrollEl = null;
    detailBottomBarEl = null;
    detailLandscapeEl = null;
    detailControlsEl = null;
    layoutTransforms();
  }

  // ==================== Stage Gestures (1:1 Drag, Press Sheen, Swipe-Up Complete) ====================
  function bindStageGestures() {
    const stage = document.getElementById('deck-stage');
    if (!stage) return;
    const Motion = window.CD.Motion;

    let active = false;
    let pointerId = null;
    let mode = '';
    let startX = 0, startY = 0;
    let lockX = 0, lockY = 0;
    let startDeckPos = 0;
    let moved = false;
    let wasReady = false;
    let downCardEl = null;
    let downCardIdx = -1;
    const velX = new Motion.EmaVelocity(0.65);
    const velY = new Motion.EmaVelocity(0.62);

    function openCardAtIdx(idx, cardEl) {
      const centerIdx = clampIndex(Math.round(deckPos));
      if (idx === centerIdx) {
        const entry = items[centerIdx];
        if (entry && entry.isHero) {
          if (callbacks.onOpenStats) callbacks.onOpenStats();
        } else if (entry && entry.task) {
          const rect = cardEl ? cardEl.getBoundingClientRect() : getCardRectById(entry.task.id);
          if (callbacks.onOpenDetail) callbacks.onOpenDetail(entry.task.id, rect);
        }
      } else if (idx >= 0 && idx < items.length) {
        snapTo(idx, 0);
      }
    }

    stage.addEventListener('pointerdown', (e) => {
      if (active || detailOpen) return;
      active = true;
      isDeckDragging = true;
      pressActive = true;
      pointerId = e.pointerId;
      mode = '';
      moved = false;
      wasReady = false;
      spring.stop();
      liftSpring.stop();
      startX = e.clientX;
      startY = e.clientY;
      lockX = startX;
      lockY = startY;
      startDeckPos = deckPos;
      // CRITICAL: Capture the actual tapped card BEFORE setPointerCapture retargets e.target to stage!
      downCardEl = (e.target && e.target.closest) ? e.target.closest('.deck-card') : null;
      downCardIdx = downCardEl ? Number(downCardEl.dataset.idx) : -1;
      pressTilt = Math.max(-1, Math.min(1, (e.clientX - stageW * 0.5) / (cardW * 0.6)));
      velX.reset(deckPos, performance.now());
      velY.reset(liftY, performance.now());
      try { stage.setPointerCapture(pointerId); } catch (_) {}
      layoutTransforms();
    });

    stage.addEventListener('pointermove', (e) => {
      if (!active || e.pointerId !== pointerId) return;
      const rawDx = e.clientX - startX;
      const rawDy = e.clientY - startY;
      if (!mode) {
        const absDx = Math.abs(rawDx);
        const absDy = Math.abs(rawDy);
        const centerIdx = clampIndex(Math.round(deckPos));
        const centerEntry = items[centerIdx];
        const canSwipeUp = centerEntry && !centerEntry.isHero && Math.abs(deckPos - centerIdx) < 0.18;
        if (canSwipeUp && rawDy < -14 && absDy > absDx * 1.65) {
          // Strict upward cone (~59°) + 14px intent travel: never accidentally triggers during horizontal swiping
          moved = true;
          mode = 'v';
          lockX = e.clientX;
          lockY = e.clientY - liftY;
          velY.reset(liftY, performance.now());
        } else if (absDx > 8 && absDx >= absDy * 0.72) {
          moved = true;
          mode = 'h';
          lockX = e.clientX;
          lockY = e.clientY;
        }
      }

      if (mode === 'h') {
        const dx = e.clientX - lockX;
        const stepPx = Math.max(170, cardW * 1.04);
        const raw = startDeckPos - dx / stepPx;
        const maxIdx = Math.max(0, items.length - 1);
        let bounded = raw;
        if (raw < 0) bounded = Motion.rubberband(raw, 0.85, 0.36);
        else if (raw > maxIdx) bounded = maxIdx + Motion.rubberband(raw - maxIdx, 0.85, 0.36);
        deckPos = bounded;
        pressTilt = Math.max(-1, Math.min(1, dx / (cardW * 0.75)));
        velX.sample(deckPos, performance.now());
        checkDetent(deckPos);
        // Synchronous 1:1 write inside VSync-aligned pointermove (0-frame lag!)
        layoutTransforms();
      } else if (mode === 'v') {
        const dy = e.clientY - lockY;
        if (dy > 0) liftY = Motion.rubberband(dy, 48, 0.22);
        else if (dy < SWIPE_SOFT_CEILING) liftY = SWIPE_SOFT_CEILING + Motion.rubberband(dy - SWIPE_SOFT_CEILING, 78, 0.26);
        else liftY = dy;
        velY.sample(liftY, performance.now());
        const nowReady = liftY <= COMPLETE_THRESHOLD;
        if (nowReady !== wasReady) {
          wasReady = nowReady;
          if (nowReady && Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
          else if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        }
        updateSwipeCue();
        layoutTransforms();
      }
    });

    function finishGesture(e) {
      if (!active || (e && e.pointerId !== pointerId)) return;
      active = false;
      isDeckDragging = false;
      pressActive = false;
      pressTilt = 0;
      try { stage.releasePointerCapture(pointerId); } catch (_) {}

      if (!moved) {
        layoutTransforms();
        if (e && e.type === 'pointercancel') return;
        if (e && e.cancelable) e.preventDefault();
        const tappedEl = downCardEl || ((e && e.target && e.target.closest) ? e.target.closest('.deck-card') : null);
        const tappedIdx = Number.isFinite(downCardIdx) && downCardIdx >= 0
          ? downCardIdx
          : (tappedEl ? Number(tappedEl.dataset.idx) : -1);
        downCardEl = null;
        downCardIdx = -1;
        if (tappedIdx >= 0) {
          openCardAtIdx(tappedIdx, tappedEl);
        }
        return;
      }
      downCardEl = null;
      downCardIdx = -1;

      if (mode === 'v') {
        const centerIdx = clampIndex(Math.round(deckPos));
        const entry = items[centerIdx];
        const vyPxPerMs = velY.value; // negative = moving upward
        const shouldCommit = entry && !entry.isHero
          && ((liftY <= COMPLETE_THRESHOLD && vyPxPerMs < 0.35) || (liftY <= -72 && vyPxPerMs < -0.82));
        if (shouldCommit) {
          if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
          const slot = cardSlots[centerIdx];
          if (slot) {
            slot.el.style.transition = 'transform 210ms cubic-bezier(0.23, 1, 0.32, 1), opacity 195ms ease-out';
            slot.el.style.transform = `translate3d(${baseLeft}px, ${baseTop - 300}px, 0) scale(0.88)`;
            slot.el.style.opacity = '0';
          }
          if (cueEl) cueEl.classList.add('hidden');
          const completedId = entry.task.id;
          liftY = 0;
          setTimeout(() => { window.CD.Store.toggleTaskDone(completedId); }, 210);
        } else {
          // Interruptible spring return to 0 (if user cancels or pulls back down)
          liftSpring.setImmediate(liftY);
          liftSpring.animateTo(0, Math.max(-1800, Math.min(1800, vyPxPerMs * 600)), {
            response: 0.28,
            dampingRatio: 0.86,
            precision: 0.5,
          });
        }
        return;
      }

      const vCardsPerSec = velX.value * 1000;
      const projected = deckPos + vCardsPerSec * 0.22;
      let target = Math.round(projected);
      if (Math.abs(vCardsPerSec) > 0.65 && target === Math.round(startDeckPos) && Math.abs(deckPos - startDeckPos) > 0.08) {
        target = Math.round(startDeckPos) + (vCardsPerSec > 0 ? 1 : -1);
      }
      const curRounded = Math.round(deckPos);
      target = Math.max(curRounded - 3, Math.min(curRounded + 3, target));
      snapTo(target, Math.max(-9, Math.min(9, vCardsPerSec)));
    }

    stage.addEventListener('pointerup', finishGesture);
    stage.addEventListener('pointercancel', finishGesture);
  }

  function init(cbs) {
    callbacks = cbs || {};
    bindStageGestures();
    const handleResize = () => {
      measureStage();
      cardSlots.forEach((slot) => {
        slot.el.style.width = `${cardW}px`;
        slot.el.style.height = `${cardH}px`;
      });
      layoutTransforms();
    };
    window.addEventListener('resize', handleResize);
    window.addEventListener('orientationchange', () => setTimeout(handleResize, 120));
    const stage = document.getElementById('deck-stage');
    if (stage && typeof ResizeObserver !== 'undefined') {
      try {
        const ro = new ResizeObserver(() => handleResize());
        ro.observe(stage);
      } catch (_) {}
    }
  }

  window.CD = window.CD || {};
  window.CD.DeckView = {
    init,
    render,
    snapTo,
    openCardDetail,
    closeCardDetail,
    refreshOpenDetail,
    isDetailOpen: () => detailOpen,
    getActiveEntry: () => items[clampIndex(Math.round(deckPos))] || null,
  };
})();
