/**
 * Apple iOS 26 Liquid Glass Floating 4-Slot Capsule Dock + Live Scrub-Peek Menus (v5.0)
 * - 4 Slots: 卡包 | 清单 | 全部(或当前状态变形图标) | 工具
 * - 1:1 Horizontal Sliding Droplet Lens with EMA velocity stretch (scaleX 1.10 -> 1.24, scaleY 1.15)
 *   + Apple rubberband() boundary damping + native hapticTick() on every slot crossing
 * - Live Scrub-Peek (实时滑入弹出 / 滑过即收回):
 *   - Dragging into Slot 2 immediately unfolds Status menu upward; continuing into Slot 3 retracts Status
 *     and seamlessly unfolds Tools; scrubbing back to Slot 0 or 1 immediately retracts any menu into the capsule!
 *   - Independent statusRevealed / toolsRevealed state & retract timers prevent any flicker during fast scrubbing
 *   - 100% autonomous during drag (zero parent re-render, zero scrim flash)
 *   - Releasing on Slot 2 or 3 keeps that menu seamlessly open and mounts outside-click scrim;
 *     slow scrub lands accurately on previewed slot, fast flick retains momentum projection
 * - Bottom-to-top shrinking stagger delays: Status (0/26/48/66/80/92ms), Tools (0/26/48/66ms)
 * - Simultaneous brisk exit (155ms, zero reverse stagger) + dual-layer Slot 2 icon morph
 */
(function () {
  'use strict';

  const Bridge = window.AndroidBridge || null;
  const SLOT_W = 68.5; // (284 - 10) / 4

  const ICONS = {
    wallet: '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="5.5" width="18" height="13" rx="3"/><path d="M3 10h18"/><path d="M15.5 14h2.5"/></svg>',
    list: '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="3.5" width="16" height="17" rx="3"/><path d="M8.5 8.5h7M8.5 12h7M8.5 15.5h4.5"/></svg>',
    tools: '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="4" width="6.5" height="6.5" rx="2"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="2"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="2"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="2"/></svg>',
    spark: '<svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9L12 3z"/><path d="M18.5 15.5l.9 2.1 2.1.9-2.1.9-.9 2.1-.9-2.1-2.1-.9 2.1-.9.9-2.1z"/></svg>',
    clock: '<svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5v4.8l3.2 1.8"/></svg>',
    flame: '<svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12.3 3.2c2.4 2.1 5.7 5.2 5.7 9.4 0 3.7-2.6 6.9-6 6.9-3.4 0-6-2.7-6-6.3 0-2.4 1.1-4.5 2.8-6 .1 1.4.7 2.2 1.6 2.8-.2-2.6.5-5 1.9-6.8z"/></svg>',
    calendar: '<svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3.5" y="5" width="17" height="15.5" rx="3"/><path d="M8 3v4M16 3v4M3.5 9.8h17"/></svg>',
    bell: '<svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M18 14.5c0-1.5-.8-2.4-1.2-3.5V9.2a4.8 4.8 0 0 0-9.6 0V11c-.4 1.1-1.2 2-1.2 3.5v1.5h12v-1.5z"/><path d="M10 18.5a2 2 0 0 0 4 0"/></svg>',
    pin: '<svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M14.5 4.5l5 5-2.5 2.5-1.5-.5-3.2 3.2.5 2.3-2 2-3.3-3.3-3.5 3.5M8.5 11.5L5.2 8.2l2-2 2.3.5 3.2-3.2-.5-1.5 2.3-1.5"/></svg>',
    timer: '<svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="13.5" r="7.5"/><path d="M9.5 3h5M12 3v3M12 10v3.5l2.5 1.5"/></svg>',
    plus: '<svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>',
    sync: '<svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M20.5 12a8.5 8.5 0 0 1-14.6 6L3.5 15.8"/><path d="M3.5 12a8.5 8.5 0 0 1 14.6-6l2.4 2.2"/><path d="M3.5 19.5v-3.7h3.7"/><path d="M20.5 4.5v3.7h-3.7"/></svg>',
  };

  // Visually top-to-bottom; stagger ripples UPWARD from bottom capsule (0 -> 26 -> 48 -> 66 -> 80 -> 92ms)
  const STATUS_ITEMS = [
    { key: 'pinned',  shortLabel: '置顶', menuLabel: '已置顶',   subtitle: '优先关注的重要票卡', icon: 'pin',      tone: 'tone-teal',   delay: 92 },
    { key: 'overdue', shortLabel: '逾期', menuLabel: '已逾期',   subtitle: '急需立即处理的事项', icon: 'bell',     tone: 'tone-warn',   delay: 80 },
    { key: 'exam',    shortLabel: '考试', menuLabel: '考试日程', subtitle: '近期测验与考场安排', icon: 'calendar', tone: 'tone-purple', delay: 66 },
    { key: 'soon',    shortLabel: '临近', menuLabel: '即将截止', subtitle: '48 小时内到期的任务', icon: 'flame',    tone: 'tone-orange', delay: 48 },
    { key: 'today',   shortLabel: '今日', menuLabel: '今日到期', subtitle: '今天必须完成的清单', icon: 'clock',    tone: 'tone-accent', delay: 26 },
    { key: 'all',     shortLabel: '全部', menuLabel: '全部状态', subtitle: '显示全部进行中票卡', icon: 'spark',    tone: '',            delay: 0 },
  ];

  // Visually top-to-bottom; stagger ripples UPWARD (0 -> 26 -> 48 -> 66ms)
  const TOOL_ITEMS = [
    { key: 'sync',  label: '同步学习通', subtitle: '拉取最新课程任务与通知', icon: 'sync',  delay: 66 },
    { key: 'add',   label: '新建卡片',   subtitle: '添加作业、考试或自定义提醒', icon: 'plus',  delay: 48 },
    { key: 'stats', label: '7 日趋势',   subtitle: '查看完成率与分类统计', icon: 'flame', delay: 26 },
    { key: 'focus', label: '25m 专注',   subtitle: '开启沉浸番茄倒计时', icon: 'timer', delay: 0 },
  ];

  let callbacks = {};
  let activeTab = 0; // 0 = deck, 1 = list
  let currentFilter = 'all';
  let filterCounts = { all: 0, today: 0, soon: 0, exam: 0, overdue: 0, pinned: 0 };
  let unreadNotices = 0;

  // Independent reveal states & retract timers (anti-flicker during fast Live Scrub-Peek!)
  let statusRevealed = false;
  let toolsRevealed = false;
  let statusCloseTimer = null;
  let toolsCloseTimer = null;
  let scrimGuardUntil = 0;

  // Cached DOM nodes
  let anchorEl = null;
  let scrimEl = null;
  let capsuleEl = null;
  let lensEl = null;
  let statusMenuEl = null;
  let toolsMenuEl = null;
  let slotEls = [];
  let unreadDotEl = null;
  let morphStageEl = null;
  let statusLabelEl = null;

  // Lens physics (strict single droplet inside rounded clip track)
  let lensPos = 0;
  let lensScaleX = 1;
  let lensScaleY = 1;
  let lensOriginX = '50%';
  let capsuleShiftX = 0;
  let dragging = false;
  let rafId = null;

  const lensSpring = new window.CD.Motion.SpringDriver(
    (val) => {
      lensPos = Math.max(0, Math.min(3, val));
      applyLensVisual();
    },
    () => {
      lensScaleX = 1;
      lensScaleY = 1;
      lensOriginX = '50%';
      applyLensVisual();
    }
  );

  function statusMeta(key) {
    return STATUS_ITEMS.find((x) => x.key === key) || STATUS_ITEMS[STATUS_ITEMS.length - 1];
  }

  function applyLensVisual() {
    if (!lensEl) return;
    // Strictly clamp lensX inside inner track [0, 3 * SLOT_W] so droplet NEVER overflows capsule border
    const clampedPos = Math.max(0, Math.min(3, lensPos));
    const x = clampedPos * SLOT_W;
    lensEl.style.transformOrigin = `${lensOriginX} 50%`;
    lensEl.style.transform = `translate3d(${x.toFixed(1)}px, 0, 0) scale(${lensScaleX.toFixed(3)}, ${lensScaleY.toFixed(3)})`;
    if (capsuleEl) {
      capsuleEl.style.transform = capsuleShiftX !== 0 ? `translate3d(${capsuleShiftX.toFixed(1)}px, 0, 0)` : '';
    }
  }

  function scheduleLensFrame() {
    if (rafId) return;
    rafId = requestAnimationFrame(() => {
      rafId = null;
      applyLensVisual();
    });
  }

  function syncScrim() {
    if (!scrimEl) return;
    const anyOpen = (statusRevealed || toolsRevealed) && !dragging;
    scrimEl.classList.toggle('active', anyOpen);
  }

  function showStatusMenu(isPreview) {
    if (statusCloseTimer) { clearTimeout(statusCloseTimer); statusCloseTimer = null; }
    if (!statusRevealed && statusMenuEl) {
      statusRevealed = true;
      const wasClosing = statusMenuEl.classList.contains('closing');
      statusMenuEl.classList.remove('closing');
      if (wasClosing) {
        // Defer .open by 1 frame instead of forced synchronous reflow (zero hitch inside pointermove!)
        requestAnimationFrame(() => {
          if (statusRevealed && statusMenuEl) statusMenuEl.classList.add('open');
        });
      } else {
        statusMenuEl.classList.add('open');
      }
    }
    if (!isPreview) syncScrim();
  }

  function hideStatusMenu() {
    if (!statusRevealed || !statusMenuEl) return;
    statusRevealed = false;
    statusMenuEl.classList.remove('open');
    statusMenuEl.classList.add('closing');
    if (statusCloseTimer) clearTimeout(statusCloseTimer);
    statusCloseTimer = setTimeout(() => {
      statusCloseTimer = null;
      if (!statusRevealed && statusMenuEl) statusMenuEl.classList.remove('closing');
    }, 165);
    syncScrim();
  }

  function showToolsMenu(isPreview) {
    if (toolsCloseTimer) { clearTimeout(toolsCloseTimer); toolsCloseTimer = null; }
    if (!toolsRevealed && toolsMenuEl) {
      toolsRevealed = true;
      const wasClosing = toolsMenuEl.classList.contains('closing');
      toolsMenuEl.classList.remove('closing');
      if (wasClosing) {
        requestAnimationFrame(() => {
          if (toolsRevealed && toolsMenuEl) toolsMenuEl.classList.add('open');
        });
      } else {
        toolsMenuEl.classList.add('open');
      }
    }
    if (!isPreview) syncScrim();
  }

  function hideToolsMenu() {
    if (!toolsRevealed || !toolsMenuEl) return;
    toolsRevealed = false;
    toolsMenuEl.classList.remove('open');
    toolsMenuEl.classList.add('closing');
    if (toolsCloseTimer) clearTimeout(toolsCloseTimer);
    toolsCloseTimer = setTimeout(() => {
      toolsCloseTimer = null;
      if (!toolsRevealed && toolsMenuEl) toolsMenuEl.classList.remove('closing');
    }, 165);
    syncScrim();
  }

  function closeMenus(snapBackLens) {
    hideStatusMenu();
    hideToolsMenu();
    if (snapBackLens !== false) {
      lensScaleX = 1;
      lensScaleY = 1;
      capsuleShiftX = 0;
      lensSpring.animateTo(activeTab, 0, { response: 0.28, dampingRatio: 0.86 });
    }
  }

  function isMenuOpen() {
    return statusRevealed || toolsRevealed;
  }

  function setHidden(hidden) {
    if (!anchorEl) return;
    if (hidden) closeMenus(false);
    anchorEl.classList.toggle('dock-hidden', !!hidden);
  }

  /** Dual-layer smooth morph on Slot 2 trigger icon & label */
  function morphStatusSlot(nextKey, animate) {
    const meta = statusMeta(nextKey);
    const slot2 = slotEls[2];
    if (!slot2 || !morphStageEl || !statusLabelEl) return;

    slot2.classList.remove('tone-accent', 'tone-warn', 'tone-orange', 'tone-purple', 'tone-teal');
    if (meta.tone) slot2.classList.add(meta.tone);
    statusLabelEl.textContent = meta.shortLabel;

    if (!animate || window.CD.Motion.reducedMotion()) {
      morphStageEl.innerHTML = `<span class="morph-icon">${ICONS[meta.icon]}</span>`;
      return;
    }

    const prev = morphStageEl.querySelector('.morph-icon:not(.exit-up)');
    if (prev) {
      prev.classList.add('exit-up');
      setTimeout(() => { if (prev.parentNode) prev.parentNode.removeChild(prev); }, 130);
    }
    const nextNode = document.createElement('span');
    nextNode.className = 'morph-icon enter-up';
    nextNode.innerHTML = ICONS[meta.icon];
    morphStageEl.appendChild(nextNode);
  }

  function refreshMenuCountsAndSelection() {
    if (statusMenuEl) {
      statusMenuEl.querySelectorAll('[data-status-key]').forEach((btn) => {
        const k = btn.dataset.statusKey;
        btn.classList.toggle('active', k === currentFilter);
        const cntEl = btn.querySelector('.dmi-count');
        if (cntEl) cntEl.textContent = String(filterCounts[k] || 0);
      });
    }
    if (unreadDotEl) {
      unreadDotEl.classList.toggle('hidden', !(unreadNotices > 0));
    }
    slotEls.forEach((el, idx) => {
      if (!el) return;
      if (idx === 0 || idx === 1) {
        el.classList.toggle('active', idx === activeTab);
      } else if (idx === 2) {
        el.classList.toggle('active', currentFilter !== 'all' || statusRevealed);
      } else if (idx === 3) {
        el.classList.toggle('active', toolsRevealed);
      }
    });
  }

  function setScrubHighlight(slotIdx) {
    slotEls.forEach((el, idx) => {
      if (el) el.classList.toggle('scrub-focus', idx === slotIdx);
    });
  }

  function buildDom() {
    anchorEl = document.getElementById('liquid-dock-anchor');
    scrimEl = document.getElementById('dock-scrim');
    if (!anchorEl) return;

    const statusRowsHtml = STATUS_ITEMS.map((item) => `
      <button class="dock-menu-item ${item.tone} ${item.key === currentFilter ? 'active' : ''}" data-status-key="${item.key}" style="--stagger:${item.delay}ms">
        <span class="dmi-icon">${ICONS[item.icon]}</span>
        <span class="dmi-copy">
          <span class="dmi-title">${item.menuLabel}</span>
          <span class="dmi-sub">${item.subtitle}</span>
        </span>
        <span class="dmi-count">0</span>
      </button>
    `).join('');

    const toolRowsHtml = TOOL_ITEMS.map((item) => `
      <button class="dock-menu-item" data-tool-key="${item.key}" style="--stagger:${item.delay}ms">
        <span class="dmi-icon">${ICONS[item.icon]}</span>
        <span class="dmi-copy">
          <span class="dmi-title">${item.label}</span>
          <span class="dmi-sub">${item.subtitle}</span>
        </span>
      </button>
    `).join('');

    const initMeta = statusMeta(currentFilter);

    anchorEl.innerHTML = `
      <div class="dock-menu-layer">
        <div id="dock-status-menu" class="dock-popover status-menu" role="menu">${statusRowsHtml}</div>
        <div id="dock-tools-menu" class="dock-popover tools-menu" role="menu">${toolRowsHtml}</div>
      </div>
      <div id="liquid-capsule" class="liquid-capsule" role="tablist">
        <div class="liquid-lens-track">
          <div id="liquid-lens" class="liquid-lens"></div>
        </div>
        <div class="dock-slot active" data-slot="0">
          <span class="dock-slot-icon-box">${ICONS.wallet}</span>
          <span class="dock-slot-label">卡包</span>
        </div>
        <div class="dock-slot" data-slot="1">
          <span class="dock-slot-icon-box">${ICONS.list}<span id="dock-unread-dot" class="dock-unread-dot hidden"></span></span>
          <span class="dock-slot-label">清单</span>
        </div>
        <div class="dock-slot" data-slot="2">
          <span class="dock-slot-icon-box"><span id="dock-morph-stage" class="morph-stage"><span class="morph-icon">${ICONS[initMeta.icon]}</span></span></span>
          <span id="dock-status-label" class="dock-slot-label">${initMeta.shortLabel}</span>
        </div>
        <div class="dock-slot" data-slot="3">
          <span class="dock-slot-icon-box">${ICONS.tools}</span>
          <span class="dock-slot-label">工具</span>
        </div>
      </div>
    `;

    capsuleEl = document.getElementById('liquid-capsule');
    lensEl = document.getElementById('liquid-lens');
    statusMenuEl = document.getElementById('dock-status-menu');
    toolsMenuEl = document.getElementById('dock-tools-menu');
    unreadDotEl = document.getElementById('dock-unread-dot');
    morphStageEl = document.getElementById('dock-morph-stage');
    statusLabelEl = document.getElementById('dock-status-label');
    slotEls = Array.from(capsuleEl.querySelectorAll('.dock-slot'));

    bindEvents();
    lensSpring.setImmediate(activeTab);
    refreshMenuCountsAndSelection();
  }

  function bindEvents() {
    // Scrim click closes open menus (guarded right after Live Scrub-Peek release!)
    if (scrimEl) {
      scrimEl.addEventListener('pointerdown', (e) => {
        if (performance.now() < scrimGuardUntil) return;
        e.preventDefault();
        closeMenus(true);
      });
    }

    // Status Menu Item Click -> Brisk retract + Dual-layer Slot 2 Morph + Global Filter
    if (statusMenuEl) {
      statusMenuEl.addEventListener('click', (e) => {
        const btn = e.target.closest('[data-status-key]');
        if (!btn) return;
        const key = btn.dataset.statusKey;
        const changed = key !== currentFilter;
        currentFilter = key;
        if (Bridge && Bridge.hapticConfirm) Bridge.hapticConfirm();
        closeMenus(true);
        morphStatusSlot(key, changed);
        refreshMenuCountsAndSelection();
        if (callbacks.onQuickFilterChange) callbacks.onQuickFilterChange(key);
      });
    }

    // Tools Menu Item Click -> Brisk retract + Execute Tool
    if (toolsMenuEl) {
      toolsMenuEl.addEventListener('click', (e) => {
        const btn = e.target.closest('[data-tool-key]');
        if (!btn) return;
        const key = btn.dataset.toolKey;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        closeMenus(true);
        if (key === 'focus' && callbacks.onOpenFocus) callbacks.onOpenFocus();
        else if (key === 'stats' && callbacks.onOpenStats) callbacks.onOpenStats();
        else if (key === 'add' && callbacks.onQuickAdd) callbacks.onQuickAdd();
        else if (key === 'sync' && callbacks.onSync) callbacks.onSync();
      });
    }

    // Unified Capsule Gesture: Tap + 1:1 Horizontal Droplet Lens + Live Scrub-Peek
    if (!capsuleEl) return;
    const Motion = window.CD.Motion;
    let pointerId = null;
    let startX = 0;
    let startY = 0;
    let capsuleLeft = 0;
    let moved = false;
    let lastScrubSlot = -1;
    const velX = new Motion.EmaVelocity(0.62);

    function slotFromClientX(clientX) {
      const localX = clientX - capsuleLeft - 5 - SLOT_W * 0.5;
      return localX / SLOT_W;
    }

    capsuleEl.addEventListener('pointerdown', (e) => {
      if (dragging) return;
      dragging = true;
      pointerId = e.pointerId;
      moved = false;
      lensSpring.stop();
      const rect = capsuleEl.getBoundingClientRect();
      capsuleLeft = rect.left;
      startX = e.clientX;
      startY = e.clientY;
      lastScrubSlot = Math.max(0, Math.min(3, Math.round(slotFromClientX(e.clientX))));
      velX.reset(lensPos, performance.now());
      try { capsuleEl.setPointerCapture(pointerId); } catch (_) {}
    });

    capsuleEl.addEventListener('pointermove', (e) => {
      if (!dragging || e.pointerId !== pointerId) return;
      const dx = e.clientX - startX;
      const dy = e.clientY - startY;
      if (!moved && Math.hypot(dx, dy) > 6) {
        moved = true;
        // Disable scrim while actively scrubbing so drag never gets blocked
        if (scrimEl) scrimEl.classList.remove('active');
      }
      if (!moved) return;

      const rawSlot = slotFromClientX(e.clientX);
      const clampedPos = Math.max(0, Math.min(3, rawSlot));
      lensPos = clampedPos;

      const vSlotsPerMs = velX.sample(rawSlot, performance.now());
      const speed = Math.min(1, Math.abs(vSlotsPerMs) * 140);

      if (rawSlot < 0) {
        // Left boundary: whole capsule rubberbands, droplet pins to left wall & squishes (0.93 -> 1.0)
        const over = Math.min(1, Math.abs(rawSlot) / 0.85);
        capsuleShiftX = Motion.rubberband(rawSlot * SLOT_W, 20, 0.30);
        lensOriginX = '0%';
        lensScaleX = 1 - over * 0.07; // 1.0 -> 0.93
        lensScaleY = 1.02 + over * 0.03;
      } else if (rawSlot > 3) {
        // Right boundary: whole capsule rubberbands, droplet pins to right wall & squishes (0.93 -> 1.0)
        const over = Math.min(1, (rawSlot - 3) / 0.85);
        capsuleShiftX = Motion.rubberband((rawSlot - 3) * SLOT_W, 20, 0.30);
        lensOriginX = '100%';
        lensScaleX = 1 - over * 0.07; // 1.0 -> 0.93
        lensScaleY = 1.02 + over * 0.03;
      } else {
        // Inside track: attenuate horizontal stretch smoothly down to <= 1.02 near edges
        capsuleShiftX = 0;
        lensOriginX = '50%';
        const edgeDist = Math.min(clampedPos, 3 - clampedPos);
        const edgeFactor = Math.max(0, Math.min(1, edgeDist / 0.45));
        const maxStretch = 1.02 + edgeFactor * 0.22; // 1.02 at walls -> 1.24 in middle
        const baseStretch = 1.01 + edgeFactor * 0.09; // 1.01 at walls -> 1.10 in middle
        lensScaleX = baseStretch + speed * (maxStretch - baseStretch);
        lensScaleY = 1.04 + edgeFactor * 0.11 - speed * 0.04;
      }
      // Synchronous 1:1 droplet write inside VSync-aligned pointermove (zero +1 frame lag!)
      applyLensVisual();

      // Live Scrub-Peek: autonomous 120Hz menu unfold / retract (zero parent re-render!)
      const hoveredSlot = Math.max(0, Math.min(3, Math.round(clampedPos)));
      if (hoveredSlot !== lastScrubSlot) {
        lastScrubSlot = hoveredSlot;
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        setScrubHighlight(hoveredSlot);
        if (hoveredSlot === 2) {
          hideToolsMenu();
          showStatusMenu(true);
        } else if (hoveredSlot === 3) {
          hideStatusMenu();
          showToolsMenu(true);
        } else {
          hideStatusMenu();
          hideToolsMenu();
        }
      }
    });

    function finishCapsuleGesture(e) {
      if (!dragging || (e && e.pointerId !== pointerId)) return;
      dragging = false;
      setScrubHighlight(-1);
      capsuleShiftX = 0;
      lensOriginX = '50%';
      lensScaleX = 1;
      lensScaleY = 1;
      try { capsuleEl.releasePointerCapture(pointerId); } catch (_) {}

      if (!moved) {
        // Crisp single-slot tap
        const tapped = Math.max(0, Math.min(3, Math.round(slotFromClientX(e ? e.clientX : startX))));
        if (Bridge && Bridge.hapticTick) Bridge.hapticTick();
        if (tapped === 0 || tapped === 1) {
          closeMenus(false);
          activeTab = tapped;
          lensSpring.animateTo(tapped, 0, { response: 0.28, dampingRatio: 0.86 });
          refreshMenuCountsAndSelection();
          if (callbacks.onSelectTab) callbacks.onSelectTab(tapped);
        } else if (tapped === 2) {
          if (statusRevealed) {
            closeMenus(true);
          } else {
            hideToolsMenu();
            showStatusMenu(false);
            scrimGuardUntil = performance.now() + 240;
            lensSpring.animateTo(2, 0, { response: 0.28, dampingRatio: 0.82 });
          }
          refreshMenuCountsAndSelection();
        } else if (tapped === 3) {
          if (toolsRevealed) {
            closeMenus(true);
          } else {
            hideStatusMenu();
            showToolsMenu(false);
            scrimGuardUntil = performance.now() + 240;
            lensSpring.animateTo(3, 0, { response: 0.28, dampingRatio: 0.82 });
          }
          refreshMenuCountsAndSelection();
        }
        return;
      }

      // Horizontal Scrub Release: slow scrub lands accurately on previewed slot; fast flick projects momentum
      const vSlotsPerSec = velX.value * 1000;
      const isFastFlick = Math.abs(vSlotsPerSec) > 3.2;
      const targetSlot = isFastFlick
        ? Math.max(0, Math.min(3, Math.round(lensPos + vSlotsPerSec * 0.14)))
        : Math.max(0, Math.min(3, Math.round(lensPos)));

      lensSpring.animateTo(targetSlot, Math.max(-8, Math.min(8, vSlotsPerSec * 0.45)), { response: 0.24, dampingRatio: 0.86, precision: 0.006 });

      if (targetSlot === 2) {
        hideToolsMenu();
        showStatusMenu(false);
        scrimGuardUntil = performance.now() + 280;
        syncScrim();
      } else if (targetSlot === 3) {
        hideStatusMenu();
        showToolsMenu(false);
        scrimGuardUntil = performance.now() + 280;
        syncScrim();
      } else {
        hideStatusMenu();
        hideToolsMenu();
        activeTab = targetSlot;
        if (callbacks.onSelectTab) callbacks.onSelectTab(targetSlot);
      }
      refreshMenuCountsAndSelection();
    }

    capsuleEl.addEventListener('pointerup', finishCapsuleGesture);
    capsuleEl.addEventListener('pointercancel', finishCapsuleGesture);
  }

  function init(cbs) {
    callbacks = cbs || {};
    buildDom();
  }

  function syncState(opts) {
    if (!opts) return;
    if (typeof opts.activeTab === 'number' && opts.activeTab !== activeTab) {
      activeTab = opts.activeTab;
      if (!isMenuOpen() && !dragging) {
        lensSpring.animateTo(activeTab, 0, { response: 0.28, dampingRatio: 0.86 });
      }
    }
    if (opts.quickFilter && opts.quickFilter !== currentFilter) {
      currentFilter = opts.quickFilter;
      morphStatusSlot(currentFilter, true);
    }
    if (opts.filterCounts) filterCounts = opts.filterCounts;
    if (typeof opts.unreadNotices === 'number') unreadNotices = opts.unreadNotices;
    refreshMenuCountsAndSelection();
  }

  window.CD = window.CD || {};
  window.CD.LiquidDock = {
    init,
    syncState,
    isMenuOpen,
    closeMenus,
    setHidden,
    statusMeta,
  };
})();
