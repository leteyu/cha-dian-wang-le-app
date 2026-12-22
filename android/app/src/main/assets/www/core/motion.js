/**
 * Fluid Physics & Gesture Motion Engine (v5.0 Apple Liquid Glass Edition)
 * - Interruptible 1D SpringDriver (Apple response & dampingRatio)
 * - EMA instantaneous velocity estimator (zero total-distance/total-time bugs)
 * - Apple rubberband() progressive edge resistance & exponential project()
 * - 1:1 Swipe-Down-to-Dismiss for Bottom Sheets & Swipeable Glass Undo Toast
 */
(function () {
  'use strict';

  function rubberband(overshoot, dimension, constant) {
    const c = constant === undefined ? 0.35 : constant;
    if (overshoot === 0 || dimension <= 0) return 0;
    const absOver = Math.abs(overshoot);
    const damped = (absOver * dimension * c) / (dimension + c * absOver);
    return overshoot > 0 ? damped : -damped;
  }

  function project(velocityPxPerMs, decelerationRate) {
    const d = decelerationRate === undefined ? 0.996 : decelerationRate;
    return (velocityPxPerMs * d) / (1 - d);
  }

  function reducedMotion() {
    return !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  }

  class EmaVelocity {
    constructor(alpha) {
      this.alpha = alpha || 0.62;
      this.value = 0;
      this.prevPos = 0;
      this.prevTime = 0;
    }
    reset(pos, now) {
      this.value = 0;
      this.prevPos = pos;
      this.prevTime = now || performance.now();
    }
    sample(pos, now) {
      const t = now || performance.now();
      const dt = Math.max(4, t - this.prevTime);
      const v = (pos - this.prevPos) / dt;
      this.value = this.value * (1 - this.alpha) + v * this.alpha;
      this.prevPos = pos;
      this.prevTime = t;
      return this.value;
    }
  }

  /** Interruptible 1D Spring Driver with 2-substep semi-implicit Euler stability */
  class SpringDriver {
    constructor(onUpdate, onSettle) {
      this.onUpdate = onUpdate;
      this.onSettle = onSettle;
      this.value = 0;
      this.velocity = 0;
      this.target = 0;
      this.rafId = null;
      this.stiffness = 280;
      this.damping = 28;
    }

    stop() {
      if (this.rafId !== null) {
        cancelAnimationFrame(this.rafId);
        this.rafId = null;
      }
    }

    isRunning() {
      return this.rafId !== null;
    }

    setImmediate(val) {
      this.stop();
      this.value = val;
      this.target = val;
      this.velocity = 0;
      if (this.onUpdate) this.onUpdate(val);
    }

    animateTo(target, initialVelocity, opts) {
      this.stop();
      this.target = target;
      if (typeof initialVelocity === 'number' && Number.isFinite(initialVelocity)) {
        this.velocity = initialVelocity;
      }
      if (reducedMotion()) {
        this.value = target;
        this.velocity = 0;
        if (this.onUpdate) this.onUpdate(target);
        if (this.onSettle) this.onSettle(target);
        return;
      }
      const response = (opts && opts.response) || 0.34;
      const dampingRatio = (opts && opts.dampingRatio) || 0.88;
      const precision = (opts && opts.precision) || 0.002;
      const omega = (2 * Math.PI) / Math.max(0.08, response);
      this.stiffness = omega * omega;
      this.damping = 2 * dampingRatio * omega;

      let lastTime = 0;
      const tick = (now) => {
        if (lastTime === 0) {
          // First frame: step one nominal 120Hz/60Hz slice immediately so animation starts on frame 1 with 0 dead frame!
          lastTime = now - 8.33;
        }
        const dt = Math.min(0.032, Math.max(0.002, (now - lastTime) / 1000));
        lastTime = now;
        const subDt = dt * 0.5;
        for (let s = 0; s < 2; s++) {
          const accel = -this.stiffness * (this.value - this.target) - this.damping * this.velocity;
          this.velocity += accel * subDt;
          this.value += this.velocity * subDt;
        }
        if (this.onUpdate) this.onUpdate(this.value);

        if (Math.abs(this.value - this.target) < precision && Math.abs(this.velocity) < precision * 12) {
          this.value = this.target;
          this.velocity = 0;
          this.rafId = null;
          if (this.onUpdate) this.onUpdate(this.target);
          if (this.onSettle) this.onSettle(this.target);
          return;
        }
        this.rafId = requestAnimationFrame(tick);
      };
      this.rafId = requestAnimationFrame(tick);
    }
  }

  /**
   * 1:1 Swipe-Down-to-Dismiss for Liquid Glass Bottom Sheets (EMA velocity + rubberband)
   */
  function attachSheetDismissDrag(handleEl, sheetEl, onClose) {
    if (!handleEl || !sheetEl) return;
    let dragging = false, startY = 0, curY = 0, rafId = null;
    const vel = new EmaVelocity(0.62);

    function flushTransform() {
      rafId = null;
      sheetEl.style.transform = `translate3d(0, ${curY.toFixed(1)}px, 0)`;
    }

    handleEl.addEventListener('pointerdown', (e) => {
      dragging = true;
      startY = e.clientY;
      curY = 0;
      vel.reset(0, performance.now());
      sheetEl.style.transition = 'none';
      try { handleEl.setPointerCapture(e.pointerId); } catch (_) {}
    });

    handleEl.addEventListener('pointermove', (e) => {
      if (!dragging) return;
      const dy = e.clientY - startY;
      curY = dy < 0 ? rubberband(dy, 110, 0.25) : dy;
      vel.sample(curY, performance.now());
      // Direct 1:1 write inside VSync-aligned pointermove (zero +1 frame rAF latency!)
      sheetEl.style.transform = `translate3d(0, ${curY.toFixed(1)}px, 0)`;
    });

    function endDrag() {
      if (!dragging) return;
      dragging = false;
      if (rafId) { cancelAnimationFrame(rafId); rafId = null; }
      const shouldClose = curY >= 76 || vel.value > 0.45;
      if (shouldClose) {
        sheetEl.style.transition = 'transform 165ms cubic-bezier(0.23, 1, 0.32, 1), opacity 155ms ease-out';
        sheetEl.style.transform = 'translate3d(0, 130px, 0)';
        sheetEl.style.opacity = '0';
        setTimeout(() => onClose(), 160);
      } else {
        sheetEl.style.transition = 'transform 240ms cubic-bezier(0.23, 1, 0.32, 1)';
        sheetEl.style.transform = 'translate3d(0, 0, 0)';
      }
    }

    handleEl.addEventListener('pointerup', endDrag);
    handleEl.addEventListener('pointercancel', endDrag);
  }

  /**
   * 1:1 EMA Swipe-Down-to-Dismiss for Floating Undo Toast Capsule
   */
  function attachToastDismissDrag(toastEl, onDismiss) {
    if (!toastEl) return;
    let dragging = false, startY = 0, curY = 0;
    const vel = new EmaVelocity(0.65);

    toastEl.addEventListener('pointerdown', (e) => {
      if (e.target && e.target.closest && e.target.closest('button')) return;
      dragging = true;
      startY = e.clientY;
      curY = 0;
      vel.reset(0, performance.now());
      toastEl.style.transition = 'none';
      try { toastEl.setPointerCapture(e.pointerId); } catch (_) {}
    });

    toastEl.addEventListener('pointermove', (e) => {
      if (!dragging) return;
      const dy = e.clientY - startY;
      curY = dy < 0 ? rubberband(dy, 48, 0.24) : dy;
      vel.sample(curY, performance.now());
      const op = Math.max(0.2, 1 - Math.max(0, curY) / 96);
      toastEl.style.transform = `translate3d(-50%, ${curY.toFixed(1)}px, 0)`;
      toastEl.style.opacity = op.toFixed(2);
    });

    function endDrag() {
      if (!dragging) return;
      dragging = false;
      if (curY >= 36 || vel.value > 0.36) {
        toastEl.style.transition = 'transform 150ms cubic-bezier(0.23, 1, 0.32, 1), opacity 140ms ease-out';
        toastEl.style.transform = 'translate3d(-50%, 64px, 0)';
        toastEl.style.opacity = '0';
        setTimeout(() => {
          toastEl.style.transform = '';
          toastEl.style.opacity = '';
          toastEl.style.transition = '';
          if (onDismiss) onDismiss();
        }, 150);
      } else {
        toastEl.style.transition = 'transform 210ms cubic-bezier(0.23, 1, 0.32, 1), opacity 180ms ease-out';
        toastEl.style.transform = 'translate3d(-50%, 0, 0)';
        toastEl.style.opacity = '1';
      }
    }

    toastEl.addEventListener('pointerup', endDrag);
    toastEl.addEventListener('pointercancel', endDrag);
  }

  window.CD = window.CD || {};
  window.CD.Motion = {
    rubberband,
    project,
    reducedMotion,
    EmaVelocity,
    SpringDriver,
    attachSheetDismissDrag,
    attachToastDismissDrag,
  };
})();
