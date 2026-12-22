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
import { liquidSheetTransition, liquidBackdropTransition } from '../common/LiquidMotion';

@Component
export struct QuickAddSheet {
  @Prop isConnected: boolean = false;
  @Prop chaoxingBusy: boolean = false;

  onClose: () => void = () => {
  };
  onCreateType: (taskType: string) => void = (taskType: string) => {
  };
  onSyncChaoxing: () => void = () => {
  };
  onOpenSettings: () => void = () => {
  };

  @State private pressedRow: number = -1;
  @State private closePressed: boolean = false;
  @State private sheetDragY: number = 0;
  @State private isSheetDragging: boolean = false;
  @State private syncSpinAngle: number = 0;
  private prevDragY: number = 0;
  private prevDragMs: number = 0;
  private instantVy: number = 0;

  @Builder
  templateRow(
    index: number,
    title: string,
    subtitle: string,
    icon: Resource,
    gradStart: string,
    gradEnd: string,
    spin: boolean,
    onTap: () => void
  ) {
    Row({ space: 14 }) {
      Row() {
        Image(icon)
          .width(20)
          .height(20)
          .fillColor('#16181D')
          .rotate({ angle: spin ? this.syncSpinAngle : (this.pressedRow === index ? -8 : 0) })
          .animation(spin ? { duration: 0 } : iconAnim())
          .onAppear(() => {
            if (spin) {
              this.syncSpinAngle = 0;
              this.getUIContext().animateTo(
                { duration: 760, curve: Curve.Linear, iterations: -1 },
                () => {
                  this.syncSpinAngle = 360;
                }
              );
            }
          })
      }
      .width(44)
      .height(44)
      .borderRadius(22)
      .linearGradient({
        angle: 135,
        colors: [[gradStart, 0.0], [gradEnd, 1.0]]
      })
      .border({ width: 0.8, color: Palette.cardHairline })
      .justifyContent(FlexAlign.Center)
      .scale({ x: this.pressedRow === index ? 1.07 : 1.0, y: this.pressedRow === index ? 1.07 : 1.0 })
      .animation(iconAnim())

      Column({ space: 3 }) {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.textPrimary)
        Text(subtitle)
          .fontSize(12)
          .fontColor(Palette.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Image($r('app.media.ic_chevron_right'))
        .width(16)
        .height(16)
        .fillColor(this.pressedRow === index ? Palette.textPrimary : Palette.textMuted)
        .translate({ x: this.pressedRow === index ? 4 : 0 })
        .animation(iconAnim())
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .backgroundColor(Palette.glassSurface)
    .borderRadius(Radius.lg)
    .border({ width: 0.8, color: Palette.glassBorder })
    .shadow(Elevation.pill())
    .scale({ x: this.pressedRow === index ? PressScale.row : 1.0, y: this.pressedRow === index ? PressScale.row : 1.0 })
    .animation(pressAnim())
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressedRow = index;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressedRow = -1;
      }
    })
    .onClick(() => {
      onTap();
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column({ space: 10 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(Palette.borderStrong)
          .margin({ top: 10, bottom: 4 })

        Row() {
          Column({ space: 2 }) {
            Text('添加新卡片')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.textPrimary)
              .letterSpacing(-0.3)
            Text('创建学习任务卡片或同步学习通课程')
              .fontSize(12.5)
              .fontColor(Palette.textMuted)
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
            this.onClose();
          })
        }
        .width('100%')
        .padding({ bottom: 4 })

        this.templateRow(0, '新建作业卡', '记录课后作业、实验报告与截止倒计时', $r('app.media.ic_edit'), '#EFF1F7', '#94C9F8', false, () => {
          this.onCreateType('作业');
        })

        this.templateRow(1, '新建考试卡', '记录考试时间、考场备注，支持写入系统日历', $r('app.media.ic_calendar'), '#F3F0FC', '#B7A6F8', false, () => {
          this.onCreateType('考试');
        })

        this.templateRow(2, '新建章节卡', '记录网课章节进度与阶段里程碑', $r('app.media.ic_notebook'), '#E5F7EC', '#9BE2B6', false, () => {
          this.onCreateType('章节学习');
        })

        this.templateRow(
          3,
          this.isConnected ? (this.chaoxingBusy ? '正在同步学习通…' : '立即同步学习通') : '连接学习通账号',
          this.isConnected ? '从当前登录账号拉取最新作业、考试与章节任务' : '直连学习通官方 HTTPS，自动导入全部课程任务',
          $r('app.media.ic_sync'),
          '#EEF0F6',
          '#F4BA6E',
          this.chaoxingBusy,
          () => {
            this.onClose();
            if (this.isConnected) {
              this.onSyncChaoxing();
            } else {
              this.onOpenSettings();
            }
          }
        )
      }
      .width('100%')
      .constraintSize({ maxWidth: 540 })
      .padding({ left: 20, right: 20, bottom: 28 })
      .borderRadius({ topLeft: Radius.sheet, topRight: Radius.sheet })
      .clip(true)
      .backgroundEffect(GlassMaterial.sheet())
      .border({ width: { top: 1.0, left: 0.8, right: 0.8 }, color: Palette.glassBorderStrong })
      .shadow(Elevation.sheet())
      .translate({ y: this.sheetDragY })
      .animation(this.isSheetDragging ? { duration: 0 } : { curve: liquidSnapSpring() })
      .transition(liquidSheetTransition())
      .gesture(
        PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 8 })
          .onActionStart(() => {
            this.isSheetDragging = true;
            this.prevDragMs = Date.now();
            this.prevDragY = 0;
            this.instantVy = 0;
            this.sheetDragY = 0;
          })
          .onActionUpdate((event: GestureEvent) => {
            const now: number = Date.now();
            const dt: number = Math.max(4, now - this.prevDragMs);
            const sampleVy: number = (event.offsetY - this.prevDragY) / dt;
            this.instantVy = this.instantVy * 0.4 + sampleVy * 0.6;
            this.prevDragY = event.offsetY;
            this.prevDragMs = now;
            if (event.offsetY < 0) {
              this.sheetDragY = rubberband(event.offsetY, 120, 0.30);
            } else {
              this.sheetDragY = event.offsetY;
            }
          })
          .onActionEnd(() => {
            const shouldClose: boolean = this.sheetDragY >= 72 || (this.sheetDragY > 28 && this.instantVy > 0.42);
            this.isSheetDragging = false;
            if (shouldClose) {
              this.onClose();
            } else {
              this.sheetDragY = 0;
            }
          })
          .onActionCancel(() => {
            this.isSheetDragging = false;
            this.sheetDragY = 0;
          })
      )
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.overlay)
    .transition(liquidBackdropTransition())
    .onClick(() => {
      this.onClose();
    })
  }
}
