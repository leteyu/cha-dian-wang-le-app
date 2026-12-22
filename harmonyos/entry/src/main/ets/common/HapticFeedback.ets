import { vibrator } from '@kit.SensorServiceKit';

/**
 * Multi-tier Apple Taptic-grade Native Haptic Engine for HarmonyOS NEXT (API 24+)
 * - Uses linear motor preset effects (haptic.clock.timer / soft / sharp / hard)
 * - Built-in 26ms throttle prevents buzz-muddying during 120Hz card & dock scrubbing
 * - 100% fault-tolerant on emulators or devices without haptic motors
 */
export class Haptics {
  private static lastTickMs: number = 0;

  private static playPreset(effectId: string, intensity: number = 100): void {
    try {
      vibrator.startVibration(
        {
          type: 'preset',
          effectId: effectId,
          count: 1,
          intensity: intensity,
        },
        {
          id: 0,
          usage: 'touch',
        }
      );
    } catch (_err) {
      // Fallback to ultra-brief 8ms pulse if preset unsupported
      try {
        vibrator.startVibration(
          { type: 'time', duration: 8 },
          { id: 0, usage: 'touch' }
        );
      } catch (_ignored) {
        // Ignore on devices without vibrator
      }
    }
  }

  /** Ultra-crisp mechanical detent tick (card swipe, dock scrub, progress stops, swatches) */
  static tick(): void {
    const now: number = Date.now();
    if (now - Haptics.lastTickMs < 26) {
      return;
    }
    Haptics.lastTickMs = now;
    Haptics.playPreset('haptic.clock.timer', 72);
  }

  /** Gentle tactile tap (open/close 90° detail, dock menus, pin toggle) */
  static light(): void {
    Haptics.playPreset('haptic.effect.soft', 80);
  }

  /** Crisp confirmation click (crossing swipe-up threshold, selecting menu action) */
  static confirm(): void {
    Haptics.playPreset('haptic.effect.sharp', 92);
  }

  /** Celebratory double-pulse tactile feedback (task completed!) */
  static success(): void {
    Haptics.playPreset('haptic.effect.sharp', 85);
    setTimeout(() => {
      Haptics.playPreset('haptic.effect.soft', 100);
    }, 58);
  }

  /** Firm weighty feedback (destructive delete confirmation) */
  static heavy(): void {
    Haptics.playPreset('haptic.effect.hard', 100);
  }
}
