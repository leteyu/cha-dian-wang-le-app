import {
  easeOutCurve,
  easeInOutCurve,
  drawerCurve,
  iconSpring,
  gentleFloatCurve,
  pressAnim,
  iconAnim,
  stateAnim,
  rubberband,
  liquidSpring,
  liquidPressSpring,
  liquidBounceSpring,
  liquidSnapSpring,
  liquidSheetSpring,
  liquidIconSwapTransition,
} from './LiquidMotion';

/**
 * Tactile Editorial Deck & Rotary Dial Design Tokens (v4.0)
 * - Warm studio paper canvas (#ECEAE4 light / #141311 dark)
 * - Collectible colored-frame fanned cards (Cream / Coral / Mint / Sky / Apricot / Lavender)
 * - Skeuomorphic machined rotary dial & warm stone squircle controls
 * - Tabular numerals & GPU-safe diffused elevation
 * 100% HarmonyOS NEXT API 24 compatible.
 */
export class Palette {
  static readonly bg: Resource = $r('app.color.bg_page');
  static readonly background: Resource = $r('app.color.bg_page');
  static readonly surface: Resource = $r('app.color.bg_surface');
  static readonly surfaceLow: Resource = $r('app.color.bg_tonal');
  static readonly surfaceHigh: Resource = $r('app.color.bg_subtle');
  static readonly surfaceElevated: Resource = $r('app.color.bg_surface_elevated');
  static readonly tonalSurface: Resource = $r('app.color.bg_tonal');
  static readonly input: Resource = $r('app.color.bg_input');

  static readonly textPrimary: Resource = $r('app.color.text_primary');
  static readonly textSecondary: Resource = $r('app.color.text_secondary');
  static readonly textMuted: Resource = $r('app.color.text_muted');
  static readonly textOnAccent: Resource = $r('app.color.text_on_accent');

  static readonly accent: Resource = $r('app.color.accent');
  static readonly accentPressed: Resource = $r('app.color.accent_press');
  static readonly accentSoft: Resource = $r('app.color.accent_soft');
  static readonly accentContainer: Resource = $r('app.color.accent_container');
  static readonly accentOnContainer: Resource = $r('app.color.accent_on_container');

  static readonly divider: Resource = $r('app.color.border_hairline');
  static readonly border: Resource = $r('app.color.border_hairline');
  static readonly borderStrong: Resource = $r('app.color.border_strong');
  static readonly outline: Resource = $r('app.color.border_strong');
  static readonly cardShadow: Resource = $r('app.color.glass_shadow');
  static readonly cardShadowSoft: Resource = $r('app.color.card_shadow_soft');
  static readonly cardShadowHero: Resource = $r('app.color.card_shadow_hero');
  static readonly sheetShadow: Resource = $r('app.color.sheet_shadow');
  static readonly navBg: Resource = $r('app.color.bg_nav');
  static readonly scrim: Resource = $r('app.color.bg_overlay');
  static readonly overlay: Resource = $r('app.color.bg_overlay');

  static readonly danger: Resource = $r('app.color.danger');
  static readonly dangerSoft: Resource = $r('app.color.danger_soft');
  static readonly warn: Resource = $r('app.color.orange');
  static readonly warnSoft: Resource = $r('app.color.orange_soft');
  static readonly orange: Resource = $r('app.color.orange');
  static readonly orangeSoft: Resource = $r('app.color.orange_soft');
  static readonly teal: Resource = $r('app.color.teal');
  static readonly tealSoft: Resource = $r('app.color.teal_soft');
  static readonly purple: Resource = $r('app.color.pass_indigo');
  static readonly purpleSoft: Resource = $r('app.color.tag_exam_bg');

  static readonly heroStart: Resource = $r('app.color.pass_blue');
  static readonly heroEnd: Resource = $r('app.color.pass_indigo');

  // Pass & Tag Colors
  static readonly passBlue: Resource = $r('app.color.pass_blue');
  static readonly passIndigo: Resource = $r('app.color.pass_indigo');
  static readonly passGreen: Resource = $r('app.color.pass_green');
  static readonly passAmber: Resource = $r('app.color.pass_amber');
  static readonly passRed: Resource = $r('app.color.pass_red');

  static readonly tagExamBg: Resource = $r('app.color.tag_exam_bg');
  static readonly tagExamFg: Resource = $r('app.color.tag_exam_fg');
  static readonly tagHomeworkBg: Resource = $r('app.color.tag_homework_bg');
  static readonly tagHomeworkFg: Resource = $r('app.color.tag_homework_fg');
  static readonly tagChapterBg: Resource = $r('app.color.tag_chapter_bg');
  static readonly tagChapterFg: Resource = $r('app.color.tag_chapter_fg');
  static readonly tagOtherBg: Resource = $r('app.color.tag_other_bg');
  static readonly tagOtherFg: Resource = $r('app.color.tag_other_fg');

  // Subtle Semantic Card Top-Wash Tints
  static readonly cardTintBlue: Resource = $r('app.color.card_tint_blue');
  static readonly cardTintIndigo: Resource = $r('app.color.card_tint_indigo');
  static readonly cardTintAmber: Resource = $r('app.color.card_tint_amber');
  static readonly cardTintRed: Resource = $r('app.color.card_tint_red');
  static readonly cardTintTeal: Resource = $r('app.color.card_tint_teal');
  static readonly cardTintClear: Resource = $r('app.color.card_tint_clear');

  // Tactile Translucent Surface Tokens
  static readonly glassUltraClear: Resource = $r('app.color.glass_ultra_clear');
  static readonly glassSurface: Resource = $r('app.color.glass_surface');
  static readonly glassStrong: Resource = $r('app.color.glass_strong');
  static readonly glassCardBody: Resource = $r('app.color.glass_card_body');
  static readonly glassSheet: Resource = $r('app.color.glass_sheet');
  static readonly glassLens: Resource = $r('app.color.glass_lens');
  static readonly glassBorder: Resource = $r('app.color.glass_border');
  static readonly glassBorderStrong: Resource = $r('app.color.glass_border_strong');
  static readonly glassSheenTop: Resource = $r('app.color.glass_sheen_top');
  static readonly glassSheenBottom: Resource = $r('app.color.glass_sheen_bottom');
  static readonly glassShadow: Resource = $r('app.color.glass_shadow');
  static readonly glassTintBlue: Resource = $r('app.color.glass_tint_blue');
  static readonly glassTintEmerald: Resource = $r('app.color.glass_tint_emerald');

  // High-Contrast Charcoal Ink CTA & Card Hairline
  static readonly inkBtnBg: Resource = $r('app.color.ink_btn_bg');
  static readonly inkBtnFg: Resource = $r('app.color.ink_btn_fg');
  static readonly cardHairline: Resource = $r('app.color.card_hairline');

  // Ambient Luminous Mesh Orbs
  static readonly ambientOrb1: Resource = $r('app.color.ambient_orb_1');
  static readonly ambientOrb2: Resource = $r('app.color.ambient_orb_2');
  static readonly ambientOrb3: Resource = $r('app.color.ambient_orb_3');

  // Physical Rotary Dial & Bottom Dock Controls
  static readonly dialBezelOuter: Resource = $r('app.color.dial_bezel_outer');
  static readonly dialBezelInner: Resource = $r('app.color.dial_bezel_inner');
  static readonly dialWellTop: Resource = $r('app.color.dial_well_top');
  static readonly dialWellBottom: Resource = $r('app.color.dial_well_bottom');
  static readonly dialRidgeLight: Resource = $r('app.color.dial_ridge_light');
  static readonly dialRidgeMid: Resource = $r('app.color.dial_ridge_mid');
  static readonly dialRidgeDark: Resource = $r('app.color.dial_ridge_dark');
  static readonly dockSquircleBg: Resource = $r('app.color.dock_squircle_bg');
  static readonly dockSquircleFg: Resource = $r('app.color.dock_squircle_fg');
  static readonly dockPillBg: Resource = $r('app.color.dock_pill_bg');
  static readonly dockPillActive: Resource = $r('app.color.dock_pill_active');
  static readonly dockPillFg: Resource = $r('app.color.dock_pill_fg');
  static readonly dockPillMuted: Resource = $r('app.color.dock_pill_muted');

  // Collectible Framed Card Palette (Thick Colored Borders + Painterly Inner Canvas)
  static readonly deckFrameCream: Resource = $r('app.color.deck_frame_cream');
  static readonly deckFrameCoral: Resource = $r('app.color.deck_frame_coral');
  static readonly deckFrameMint: Resource = $r('app.color.deck_frame_mint');
  static readonly deckFrameSky: Resource = $r('app.color.deck_frame_sky');
  static readonly deckFrameApricot: Resource = $r('app.color.deck_frame_apricot');
  static readonly deckFrameLavender: Resource = $r('app.color.deck_frame_lavender');

  static readonly deckInnerCreamTop: Resource = $r('app.color.deck_inner_cream_top');
  static readonly deckInnerCreamBot: Resource = $r('app.color.deck_inner_cream_bot');
  static readonly deckInnerCoralTop: Resource = $r('app.color.deck_inner_coral_top');
  static readonly deckInnerCoralBot: Resource = $r('app.color.deck_inner_coral_bot');
  static readonly deckInnerMintTop: Resource = $r('app.color.deck_inner_mint_top');
  static readonly deckInnerMintBot: Resource = $r('app.color.deck_inner_mint_bot');
  static readonly deckInnerSkyTop: Resource = $r('app.color.deck_inner_sky_top');
  static readonly deckInnerSkyBot: Resource = $r('app.color.deck_inner_sky_bot');
  static readonly deckInnerApricotTop: Resource = $r('app.color.deck_inner_apricot_top');
  static readonly deckInnerApricotBot: Resource = $r('app.color.deck_inner_apricot_bot');
  static readonly deckInnerLavenderTop: Resource = $r('app.color.deck_inner_lavender_top');
  static readonly deckInnerLavenderBot: Resource = $r('app.color.deck_inner_lavender_bot');

  static readonly deckFrameInkDark: Resource = $r('app.color.deck_frame_ink_dark');
  static readonly deckFrameInkLight: Resource = $r('app.color.deck_frame_ink_light');
  static readonly deckCreamInk: Resource = $r('app.color.deck_cream_ink');
  static readonly deckCreamSubInk: Resource = $r('app.color.deck_cream_sub_ink');
  static readonly deckCreamPillBg: Resource = $r('app.color.deck_cream_pill_bg');
}

export class Radius {
  static readonly xs: number = 10;
  static readonly sm: number = 12;
  static readonly md: number = 16;
  static readonly lg: number = 20;
  static readonly card: number = 22;
  static readonly pass: number = 24;
  static readonly walletCard: number = 26;
  static readonly sheet: number = 30;
  static readonly pill: number = 999;
}

export class Motion {
  static readonly press: number = 140;
  static readonly fast: number = 160;
  static readonly quick: number = 180;
  static readonly exit: number = 170;
  static readonly normal: number = 240;
  static readonly standard: number = 240;
  static readonly sheet: number = 300;
  static readonly slow: number = 360;
}

/** Tactile press compression scale tokens (subtle, responsive, never mushy) */
export class PressScale {
  static readonly card: number = 0.985;
  static readonly row: number = 0.98;
  static readonly button: number = 0.965;
  static readonly icon: number = 0.93;
}

/** Tabular numerals OpenType feature for jitter-free timers, dates & counts */
export const TABULAR_NUMS: string = '"tnum" 1';

/** Diffused Elevation ShadowOptions factories (ArkTS strict-mode typed) */
export class Elevation {
  static pill(): ShadowOptions {
    return { radius: 10, color: Palette.cardShadowSoft, offsetX: 0, offsetY: 3 };
  }

  static card(): ShadowOptions {
    return { radius: 14, color: Palette.cardShadowSoft, offsetX: 0, offsetY: 4 };
  }

  static cardHero(): ShadowOptions {
    return { radius: 28, color: Palette.cardShadowHero, offsetX: 0, offsetY: 14 };
  }

  static dial(): ShadowOptions {
    return { radius: 22, color: Palette.cardShadowHero, offsetX: 0, offsetY: 8 };
  }

  static floating(): ShadowOptions {
    return { radius: 24, color: Palette.glassShadow, offsetX: 0, offsetY: 10 };
  }

  static sheet(): ShadowOptions {
    return { radius: 32, color: Palette.sheetShadow, offsetX: 0, offsetY: -6 };
  }

  static dialog(): ShadowOptions {
    return { radius: 34, color: Palette.sheetShadow, offsetX: 0, offsetY: 14 };
  }
}

/**
 * Apple iOS 26 Liquid Glass Optical Material Tiers (HarmonyOS NEXT native GPU backgroundEffect)
 * Calibrated by surface hierarchy (apple-design §12):
 * - Small floating chrome (pills/orbs/toast) = crisper lighter blur
 * - Navigation dock = high-saturation optical refraction
 * - Large sheets & dialogs = thicker luminous frosted glass preserving AAA text contrast
 */
export class GlassMaterial {
  static pill(): BackgroundEffectOptions {
    return {
      radius: 22,
      saturation: 1.72,
      brightness: 1.03,
      color: Palette.glassUltraClear
    };
  }

  static toolbar(): BackgroundEffectOptions {
    return {
      radius: 28,
      saturation: 1.75,
      brightness: 1.02,
      color: Palette.glassSurface
    };
  }

  static dock(): BackgroundEffectOptions {
    return {
      radius: 32,
      saturation: 1.65,
      brightness: 1.0,
      color: Palette.glassUltraClear
    };
  }

  static sheet(): BackgroundEffectOptions {
    return {
      radius: 44,
      saturation: 1.65,
      brightness: 1.02,
      color: Palette.glassSheet
    };
  }

  static dialog(): BackgroundEffectOptions {
    return {
      radius: 40,
      saturation: 1.75,
      brightness: 1.03,
      color: Palette.glassStrong
    };
  }
}

export {
  easeOutCurve,
  easeInOutCurve,
  drawerCurve,
  iconSpring,
  gentleFloatCurve,
  pressAnim,
  iconAnim,
  stateAnim,
  rubberband,
  liquidSpring,
  liquidPressSpring,
  liquidBounceSpring,
  liquidSnapSpring,
  liquidSheetSpring,
  liquidIconSwapTransition,
};
