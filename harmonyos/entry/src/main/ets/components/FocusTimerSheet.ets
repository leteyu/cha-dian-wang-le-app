import {
  Palette,
  Radius,
  Elevation,
  GlassMaterial,
  PressScale,
  TABULAR_NUMS,
  pressAnim,
  iconAnim,
  stateAnim,
  gentleFloatCurve,
  iconSpring,
  liquidIconSwapTransition,
} from '../common/AppTheme';
import { liquidDialogTransition, liquidBackdropTransition } from '../common/LiquidMotion';
import { pad2 } from '../common/DateUtils';

const FOCUS_PRESETS: number[] = [15, 25, 45];

@Component
export struct FocusTimerSheet {
  @Prop taskId: string = '';
  @Prop taskTitle: string = '自由专注';
  onClose: () => void = () => {
  };
  onCompleteTask: (id: string) => void = (id: string) => {
  };
  onBoostProgress: (id: string) => void = (id: string) => {
  };

  @State private totalSeconds: number = 25 * 60;
  @State private remainingSeconds: number = 25 * 60;
  @State private running: boolean = false;
  @State private playBtnPressed: boolean = false;
  @State private resetBtnPressed: boolean = false;
  @State private closePressed: boolean = false;
  @State private pressedPreset: number = -1;
  @State private boostPressed: boolean = false;
  @State private donePressed: boolean = false;
  @State private finished: boolean = false;
  @State private resetSpinAngle: number = 0;
  @State private clockPulseScale: number = 1.0;
  @State private auraBreath: boolean = false;
  private timerId: number = -1;

  aboutToDisappear(): void {
    this.stopTick();
  }

  private triggerClockPop(): void {
    this.clockPulseScale = 1.05;
    this.getUIContext().animateTo({ curve: iconSpring() }, () => {
      this.clockPulseScale = 1.0;
    });
  }

  private stopTick(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private selectMinutes(minutes: number): void {
    this.stopTick();
    this.running = false;
    this.finished = false;
    this.auraBreath = false;
    this.totalSeconds = minutes * 60;
    this.remainingSeconds = minutes * 60;
    this.triggerClockPop();
  }

  private toggleRunning(): void {
    if (this.finished) {
      this.remainingSeconds = this.totalSeconds;
      this.finished = false;
    }
    if (this.running) {
      this.stopTick();
      this.running = false;
      this.auraBreath = false;
      this.triggerClockPop();
      return;
    }
    this.running = true;
    this.triggerClockPop();
    this.auraBreath = false;
    this.getUIContext().animateTo(
      { duration: 1800, curve: gentleFloatCurve(), iterations: -1, playMode: PlayMode.Alternate },
      () => {
        this.auraBreath = true;
      }
    );
    this.stopTick();
    this.timerId = setInterval(() => {
      if (this.remainingSeconds <= 1) {
        this.remainingSeconds = 0;
        this.running = false;
        this.auraBreath = false;
        this.finished = true;
        this.triggerClockPop();
        this.stopTick();
      } else {
        this.remainingSeconds -= 1;
      }
    }, 1000);
  }

  private resetTimer(): void {
    this.stopTick();
    this.running = false;
    this.auraBreath = false;
    this.finished = false;
    this.remainingSeconds = this.totalSeconds;
    this.getUIContext().animateTo({ duration: 360, curve: iconSpring() }, () => {
      this.resetSpinAngle -= 360;
    });
    this.triggerClockPop();
  }

  private formattedClock(): string {
    const mins: number = Math.floor(this.remainingSeconds / 60);
    const secs: number = this.remainingSeconds % 60;
    return `${pad2(mins)}:${pad2(secs)}`;
  }

  private progressPercent(): number {
    if (this.totalSeconds <= 0) {
      return 0;
    }
    return Math.round(((this.totalSeconds - this.remainingSeconds) / this.totalSeconds) * 100);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: 20 }) {
        Row() {
          Column({ space: 3 }) {
            Text('专注计时')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textPrimary)
              .letterSpacing(-0.3)
            Text(this.taskTitle)
              .fontSize(13)
              .fontColor(Palette.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row() {
            Image($r('app.media.ic_close'))
              .width(15)
              .height(15)
              .fillColor(Palette.textSecondary)
              .rotate({ angle: this.closePressed ? 90 : 0 })
              .animation(iconAnim())
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(Palette.tonalSurface)
          .border({ width: 0.8, color: Palette.cardHairline })
          .justifyContent(FlexAlign.Center)
          .scale({ x: this.closePressed ? PressScale.icon : 1.0, y: this.closePressed ? PressScale.icon : 1.0 })
          .animation(pressAnim())
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.closePressed = true;
            } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
              this.closePressed = false;
            }
          })
          .onClick(() => {
            this.stopTick();
            this.onClose();
          })
        }
        .width('100%')

        // Preset duration segmented pills (zero-truncation custom Row/Text pills!)
        Row({ space: 8 }) {
          ForEach(FOCUS_PRESETS, (mins: number) => {
            Row() {
              Text(`${mins} 分钟`)
                .fontSize(13)
                .fontWeight(this.totalSeconds === mins * 60 ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.totalSeconds === mins * 60 ? Palette.inkBtnFg : Palette.textSecondary)
                .fontFeature(TABULAR_NUMS)
                .maxLines(1)
            }
            .height(38)
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(this.totalSeconds === mins * 60 ? Palette.inkBtnBg : Palette.tonalSurface)
            .border({ width: 0.8, color: this.totalSeconds === mins * 60 ? Palette.inkBtnBg : Palette.cardHairline })
            .borderRadius(Radius.pill)
            .scale({ x: this.pressedPreset === mins ? PressScale.button : 1.0, y: this.pressedPreset === mins ? PressScale.button : 1.0 })
            .animation(stateAnim())
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.pressedPreset = mins;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.pressedPreset = -1;
              }
            })
            .onClick(() => {
              this.selectMinutes(mins);
            })
          }, (mins: number) => `focus-${mins}`)
        }
        .width('100%')

        // Sleek Minimalist Circular Progress Ring with Ambient Breathing Aura
        Stack({ alignContent: Alignment.Center }) {
          if (this.running) {
            Row()
              .width(204)
              .height(204)
              .borderRadius(102)
              .border({ width: 2, color: Palette.inkBtnBg })
              .scale({ x: this.auraBreath ? 1.07 : 0.96, y: this.auraBreath ? 1.07 : 0.96 })
              .opacity(this.auraBreath ? 0.05 : 0.24)
          }

          Progress({ value: this.progressPercent(), total: 100, type: ProgressType.Ring })
            .width(196)
            .height(196)
            .color(this.finished ? Palette.teal : Palette.inkBtnBg)
            .backgroundColor(Palette.tonalSurface)
            .style({ strokeWidth: 7.5, enableSmoothEffect: true })

          Column({ space: 6 }) {
            if (this.finished) {
              Row() {
                Image($r('app.media.ic_check'))
                  .width(16)
                  .height(16)
                  .fillColor(Palette.teal)
              }
              .width(30)
              .height(30)
              .borderRadius(15)
              .backgroundColor(Palette.tealSoft)
              .justifyContent(FlexAlign.Center)
              .transition(liquidIconSwapTransition())
            }
            Text(this.formattedClock())
              .fontSize(40)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textPrimary)
              .fontFeature(TABULAR_NUMS)
              .letterSpacing(-0.4)
              .scale({ x: this.clockPulseScale, y: this.clockPulseScale })
            Row({ space: 6 }) {
              if (this.running) {
                Row()
                  .width(6.5)
                  .height(6.5)
                  .borderRadius(3.5)
                  .backgroundColor(Palette.orange)
                  .scale({ x: this.auraBreath ? 1.28 : 0.85, y: this.auraBreath ? 1.28 : 0.85 })
                  .opacity(this.auraBreath ? 1.0 : 0.45)
              }
              Text(this.finished ? '本轮专注完成' : (this.running ? '专注进行中' : '准备就绪'))
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.finished ? Palette.teal : (this.running ? Palette.textPrimary : Palette.textMuted))
            }
          }
        }
        .padding({ top: 6, bottom: 6 })

        // Main timer controls
        Row({ space: 10 }) {
          Row({ space: 5 }) {
            Image($r('app.media.ic_undo'))
              .width(14)
              .height(14)
              .fillColor(Palette.textSecondary)
              .rotate({ angle: this.resetSpinAngle })
            Text('重置')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.textSecondary)
          }
          .height(48)
          .borderRadius(Radius.pill)
          .backgroundColor(Palette.tonalSurface)
          .border({ width: 0.8, color: Palette.cardHairline })
          .justifyContent(FlexAlign.Center)
          .layoutWeight(1)
          .scale({ x: this.resetBtnPressed ? PressScale.button : 1.0, y: this.resetBtnPressed ? PressScale.button : 1.0 })
          .animation(pressAnim())
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.resetBtnPressed = true;
            } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
              this.resetBtnPressed = false;
            }
          })
          .onClick(() => {
            this.resetTimer();
          })

          Button(this.running ? '暂停' : (this.finished ? '再来一轮' : '开始专注'))
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.textOnAccent)
            .backgroundColor(this.running ? Palette.orange : Palette.accent)
            .height(48)
            .borderRadius(Radius.pill)
            .layoutWeight(2)
            .scale({ x: this.playBtnPressed ? PressScale.button : 1.0, y: this.playBtnPressed ? PressScale.button : 1.0 })
            .animation(pressAnim())
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.playBtnPressed = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.playBtnPressed = false;
              }
            })
            .onClick(() => {
              this.toggleRunning();
            })
        }
        .width('100%')

        // Optional task completion / progress actions when bound to a task
        if (this.taskId.length > 0) {
          Row({ space: 10 }) {
            Button('进度 +25%')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.accentOnContainer)
              .backgroundColor(Palette.accentContainer)
              .height(40)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .scale({ x: this.boostPressed ? PressScale.button : 1.0, y: this.boostPressed ? PressScale.button : 1.0 })
              .animation(pressAnim())
              .onTouch((event: TouchEvent) => {
                if (event.type === TouchType.Down) {
                  this.boostPressed = true;
                } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                  this.boostPressed = false;
                }
              })
              .onClick(() => {
                this.onBoostProgress(this.taskId);
              })

            Button('标记已完成')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textOnAccent)
              .backgroundColor(Palette.teal)
              .height(40)
              .borderRadius(Radius.pill)
              .layoutWeight(1)
              .scale({ x: this.donePressed ? PressScale.button : 1.0, y: this.donePressed ? PressScale.button : 1.0 })
              .animation(pressAnim())
              .onTouch((event: TouchEvent) => {
                if (event.type === TouchType.Down) {
                  this.donePressed = true;
                } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                  this.donePressed = false;
                }
              })
              .onClick(() => {
                this.stopTick();
                this.onCompleteTask(this.taskId);
              })
          }
          .width('100%')
        }
      }
      .width('90%')
      .constraintSize({ maxWidth: 440 })
      .padding(24)
      .borderRadius(Radius.sheet)
      .clip(true)
      .backgroundEffect(GlassMaterial.dialog())
      .border({ width: 1.0, color: Palette.glassBorderStrong })
      .shadow(Elevation.dialog())
      .transition(liquidDialogTransition())
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.overlay)
    .transition(liquidBackdropTransition())
    .onClick(() => {
      if (!this.running) {
        this.onClose();
      }
    })
  }
}
