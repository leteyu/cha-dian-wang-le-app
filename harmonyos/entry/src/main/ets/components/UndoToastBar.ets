import {
  Palette,
  Radius,
  Elevation,
  GlassMaterial,
  PressScale,
  pressAnim,
  iconAnim,
  rubberband,
  liquidSnapSpring,
} from '../common/AppTheme';
import { liquidToastTransition } from '../common/LiquidMotion';

/**
 * Apple Liquid Glass Floating Undo Toast
 * - Translucent refracting glass pill with specular rim + high-contrast ink Undo button
 * - EMA instantaneous velocity swipe-to-dismiss with Apple rubber-band upward resistance
 */
@Component
export struct UndoToastBar {
  @Prop message: string = '';
  @Prop showUndo: boolean = true;
  onUndo: () => void = () => {
  };
  onDismiss: () => void = () => {
  };

  @State private undoPressed: boolean = false;
  @State private dragY: number = 0;
  @State private isDragging: boolean = false;
  private prevY: number = 0;
  private prevMs: number = 0;
  private instantVy: number = 0;

  build() {
    Row({ space: 12 }) {
      Text(this.message)
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.showUndo) {
        Row({ space: 5 }) {
          Image($r('app.media.ic_undo'))
            .width(13.5)
            .height(13.5)
            .fillColor(Palette.inkBtnFg)
            .rotate({ angle: this.undoPressed ? -45 : 0 })
            .animation(iconAnim())
          Text('撤销')
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.inkBtnFg)
        }
        .padding({ left: 13, right: 13, top: 6.5, bottom: 6.5 })
        .backgroundColor(Palette.inkBtnBg)
        .borderRadius(Radius.pill)
        .scale({ x: this.undoPressed ? PressScale.button : 1.0, y: this.undoPressed ? PressScale.button : 1.0 })
        .animation(pressAnim())
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.undoPressed = true;
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.undoPressed = false;
          }
        })
        .onClick(() => {
          this.onUndo();
        })
      }
    }
    .width('90%')
    .constraintSize({ maxWidth: 460 })
    .padding({ left: 18, right: 10, top: 9, bottom: 9 })
    .borderRadius(Radius.pill)
    .clip(true)
    .backgroundEffect(GlassMaterial.toolbar())
    .border({ width: 0.9, color: Palette.glassBorderStrong })
    .shadow(Elevation.floating())
    .translate({ y: this.dragY })
    .opacity(this.isDragging && this.dragY > 0 ? Math.max(0.45, 1.0 - this.dragY / 96) : 1.0)
    .animation(this.isDragging ? { duration: 0 } : { curve: liquidSnapSpring() })
    .transition(liquidToastTransition())
    .gesture(
      PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 6 })
        .onActionStart(() => {
          this.isDragging = true;
          this.prevY = 0;
          this.prevMs = Date.now();
          this.instantVy = 0;
          this.dragY = 0;
        })
        .onActionUpdate((event: GestureEvent) => {
          const now: number = Date.now();
          const dt: number = Math.max(4, now - this.prevMs);
          const sampleVy: number = (event.offsetY - this.prevY) / dt;
          this.instantVy = this.instantVy * 0.4 + sampleVy * 0.6;
          this.prevY = event.offsetY;
          this.prevMs = now;
          if (event.offsetY < 0) {
            this.dragY = rubberband(event.offsetY, 64, 0.35);
          } else {
            this.dragY = event.offsetY;
          }
        })
        .onActionEnd(() => {
          const shouldDismiss: boolean = this.dragY >= 36 || (this.dragY > 14 && this.instantVy > 0.35);
          this.isDragging = false;
          if (shouldDismiss) {
            this.onDismiss();
          } else {
            this.dragY = 0;
          }
        })
        .onActionCancel(() => {
          this.isDragging = false;
          this.dragY = 0;
        })
    )
    .onClick(() => {
      this.onDismiss();
    })
  }
}
