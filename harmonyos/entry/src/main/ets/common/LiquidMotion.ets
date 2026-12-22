import { curves } from '@kit.ArkUI';

/**
 * Design-Engineered Motion Architecture (v3.4.2)
 * Grounded in Emil Kowalski's animation craft & Apple Fluid Interfaces:
 * - Strong custom cubic-bezier curves (never weak built-in easings or ease-in on UI)
 * - Critically damped springs for non-momentum UI (zero jittery wobble)
 * - Asymmetric enter/exit transitions (faster, cleaner exits than entrances)
 * - Never scale(0): all entrances start from 0.94–0.97 + opacity
 * - Apple progressive rubber-band edge resistance for direct manipulation gestures
 * 100% HarmonyOS NEXT API 24 compatible (@kit.ArkUI curves + TransitionEffect).
 */

/** Strong ease-out curve for crisp UI feedback, entrances, and exits */
export function easeOutCurve(): ICurve {
  return curves.cubicBezierCurve(0.23, 1, 0.32, 1);
}

/** Strong ease-in-out curve for deliberate on-screen repositioning & morphing */
export function easeInOutCurve(): ICurve {
  return curves.cubicBezierCurve(0.77, 0, 0.175, 1);
}

/** iOS / Vaul-style steep ease-out sheet curve — fast initial response, gentle settle */
export function drawerCurve(): ICurve {
  return curves.cubicBezierCurve(0.32, 0.72, 0, 1);
}

/** Critically damped smooth spring for gliding nav lens, card settle & interruptible moves */
export function liquidSpring(): ICurve {
  return curves.springMotion(0.34, 0.92);
}

/** Immediate crisp press response — tactile compression with zero mushiness */
export function liquidPressSpring(): ICurve {
  return curves.cubicBezierCurve(0.23, 1, 0.32, 1);
}

/** Subtle physical settle spring — reserved ONLY for momentum release & completion moments */
export function liquidBounceSpring(): ICurve {
  return curves.springMotion(0.32, 0.84);
}

/** Fast critically-damped snap spring for chips, pills, dots & swipe cancel snap-back */
export function liquidSnapSpring(): ICurve {
  return curves.responsiveSpringMotion(0.24, 0.94);
}

/** Smooth buoyant sheet spring — critically damped, interruptible */
export function liquidSheetSpring(): ICurve {
  return curves.springMotion(0.36, 0.92);
}

/** Elastic upward unfold spring for bottom-capsule Liquid Glass pop-up menus (tactile, controlled settle) */
export function liquidMenuSpring(): ICurve {
  return curves.springMotion(0.32, 0.78);
}

/** Fast tactile spring for icon pops, pin snaps, checkmark bounces & dock tab reactions */
export function iconSpring(): ICurve {
  return curves.responsiveSpringMotion(0.28, 0.78);
}

/** Smooth sine-like curve for subtle ambient breathing (timer aura, empty-state float, live pulse) */
export function gentleFloatCurve(): ICurve {
  return curves.cubicBezierCurve(0.45, 0, 0.55, 1);
}

/** Standard 150ms crisp press feedback AnimateParam */
export function pressAnim(): AnimateParam {
  return { duration: 150, curve: easeOutCurve() };
}

/** Tactile spring AnimateParam for icon micro-reactions */
export function iconAnim(): AnimateParam {
  return { curve: iconSpring() };
}

/** Standard 210ms state transition AnimateParam (chips, pills, chevrons, highlights) */
export function stateAnim(): AnimateParam {
  return { duration: 210, curve: easeOutCurve() };
}

/**
 * Apple progressive rubber-banding at gesture boundaries.
 * The further past the boundary the user drags, the more resistance they feel.
 */
export function rubberband(overshoot: number, dimension: number, constant: number = 0.55): number {
  if (overshoot === 0 || dimension <= 0) {
    return 0;
  }
  const absOver: number = Math.abs(overshoot);
  const damped: number = (absOver * dimension * constant) / (dimension + constant * absOver);
  return overshoot > 0 ? damped : -damped;
}

/** Unified bottom modal sheet asymmetric transition anchored to bottom edge (lush enter, brisk clean exit) */
export function liquidSheetTransition(): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: 48 }))
    .combine(TransitionEffect.scale({ x: 0.97, y: 0.97, centerX: '50%', centerY: '100%' }))
    .animation({ duration: 300, curve: drawerCurve() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: 36 }))
    .combine(TransitionEffect.scale({ x: 0.98, y: 0.98, centerX: '50%', centerY: '100%' }))
    .animation({ duration: 180, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}

/** Centered dialog asymmetric transition (origin-aware subtle lift from 0.94, never scale(0), no bounce) */
export function liquidDialogTransition(): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: 12 }))
    .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
    .animation({ duration: 230, curve: easeOutCurve() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: 8 }))
    .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
    .animation({ duration: 150, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}

/** Frosted modal backdrop asymmetric fade */
export function liquidBackdropTransition(): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .animation({ duration: 220, curve: easeOutCurve() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .animation({ duration: 150, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}

/** Secondary full-screen panel transition (Settings, WebView, LegalDoc) */
export function liquidPageTransition(): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ x: 18 }))
    .animation({ duration: 240, curve: easeOutCurve() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ x: 14 }))
    .animation({ duration: 170, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}

/** Smooth view cross-fade for tab switching (origin-grounded minimal depth shift for high-frequency nav) */
export function liquidViewTransition(): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.scale({ x: 0.99, y: 0.99 }))
    .animation({ duration: 170, curve: easeOutCurve() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .animation({ duration: 120, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}

/** Floating Undo toast asymmetric slide-up from bottom (Sonner-inspired, non-bouncy) */
export function liquidToastTransition(): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: 24 }))
    .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
    .animation({ duration: 250, curve: easeOutCurve() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: 18 }))
    .combine(TransitionEffect.scale({ x: 0.97, y: 0.97 }))
    .animation({ duration: 160, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}

/** Micro pop-in for clear buttons, badges, and pills (0.94 -> 1.0, crisp ease-out) */
export function liquidPopTransition(): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
    .animation({ duration: 170, curve: easeOutCurve() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.scale({ x: 0.95, y: 0.95 }))
    .animation({ duration: 120, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}

/** Accordion expand/collapse asymmetric transition */
export function liquidAccordionTransition(): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: -6 }))
    .animation({ duration: 210, curve: easeOutCurve() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: -4 }))
    .animation({ duration: 140, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}

/** Crisp icon/badge state swap transition (0.86 -> 1.0 spring pop, never scale(0)) */
export function liquidIconSwapTransition(): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.scale({ x: 0.86, y: 0.86 }))
    .animation({ curve: iconSpring() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.scale({ x: 0.90, y: 0.90 }))
    .animation({ duration: 120, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}

/**
 * Origin-aware upward elastic pop-up menu transition anchored directly to its trigger icon
 * on the bottom floating Liquid Glass capsule (centerY: '100%').
 * - Enter: elastic spring unfold upward from trigger icon
 * - Exit: brisk simultaneous retraction right back down into the capsule (155ms, zero wobble)
 */
export function liquidDockMenuTransition(anchorX: string = '50%'): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: 24 }))
    .combine(TransitionEffect.scale({ x: 0.88, y: 0.78, centerX: anchorX, centerY: '100%' }))
    .animation({ curve: liquidMenuSpring() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: 16 }))
    .combine(TransitionEffect.scale({ x: 0.92, y: 0.86, centerX: anchorX, centerY: '100%' }))
    .animation({ duration: 155, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}

/**
 * Smooth vertical directional morph when the bottom capsule's status icon transforms into a new status:
 * - Outgoing status icon lifts softly upward and fades (110ms)
 * - Incoming status icon rises into place with tactile iconSpring() pop
 */
export function liquidStatusMorphTransition(): TransitionEffect {
  const appear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: 6 }))
    .combine(TransitionEffect.scale({ x: 0.78, y: 0.78 }))
    .animation({ curve: iconSpring() });
  const disappear: TransitionEffect = TransitionEffect.OPACITY
    .combine(TransitionEffect.translate({ y: -5 }))
    .combine(TransitionEffect.scale({ x: 0.86, y: 0.86 }))
    .animation({ duration: 110, curve: easeOutCurve() });
  return TransitionEffect.asymmetric(appear, disappear);
}
